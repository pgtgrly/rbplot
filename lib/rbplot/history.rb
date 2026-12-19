# frozen_string_literal: true

require "json"
require "digest"
require "time"

module Rbplot
  # Version history for charts, and the portable `.rbplot` file.
  #
  #   fig.commit("Initial revenue analysis")
  #   fig.gca.title = "Revenue, India"
  #   fig.commit("Focus on India")
  #   fig.log                      # => [{ id:, message:, at:, changes: }, ...]
  #   fig.diff("HEAD~1")           # structural diff against an earlier revision
  #   fig.spec_diff("HEAD~1")      # RFC 6902 JSON Patch from that revision to now
  #   fig.undo; fig.redo           # move between revisions
  #   fig.checkout(id_or_index)
  #   fig.replay { |rev, figure| ... }
  #   fig.save("revenue.rbplot")   # spec + history + fingerprint + verification
  #   fig.save("revenue.rbplot", embed_data: false)   # shareable without the numbers
  #   Rbplot.load_chart("revenue.rbplot").figure
  #
  # Revisions are Chart Spec v1 snapshots, so anything the spec can express is versioned; the
  # file stores each revision as a JSON Patch against the one before, which keeps it small and
  # readable in a git diff.
  module History
    FORMAT = "rbplot/1"

    Revision = Struct.new(:id, :message, :at, :author, :spec, :fingerprint, keyword_init: true) do
      def to_h = { id: id, message: message, at: at.iso8601, author: author, fingerprint: fingerprint }
    end

    module_function

    def spec_id(spec)
      Digest::SHA256.hexdigest(JSON.generate(spec))[0, 12]
    end

    # RFC 6902 operations that turn spec `a` into spec `b` (applies with Rbplot::Agent::JsonPatch).
    def diff_specs(a, b, path = "")
      a = stringify(a)
      b = stringify(b)
      return [] if a == b

      if a.is_a?(Hash) && b.is_a?(Hash)
        ops = []
        (a.keys - b.keys).sort.each { |k| ops << { "op" => "remove", "path" => "#{path}/#{escape(k)}" } }
        b.each_key do |k|
          p = "#{path}/#{escape(k)}"
          if a.key?(k)
            ops.concat(diff_specs(a[k], b[k], p))
          else
            ops << { "op" => "add", "path" => p, "value" => b[k] }
          end
        end
        ops
      elsif a.is_a?(Array) && b.is_a?(Array) && a.length == b.length && !a.all? { |v| v.is_a?(Numeric) || v.nil? }
        a.each_index.flat_map { |i| diff_specs(a[i], b[i], "#{path}/#{i}") }
      elsif a.is_a?(Array) && b.is_a?(Array) && (b.length - a.length).between?(1, 50) && b[0, a.length] == a &&
            a.none? { |v| v.is_a?(Numeric) }
        b[a.length..].map { |v| { "op" => "add", "path" => "#{path}/-", "value" => v } }
      else
        [{ "op" => "replace", "path" => path, "value" => b }]
      end
    end

    def escape(key) = key.to_s.gsub("~", "~0").gsub("/", "~1")

    def stringify(obj)
      case obj
      when Hash then obj.to_h { |k, v| [k.to_s, stringify(v)] }
      when Array then obj.map { |v| stringify(v) }
      when Symbol then obj.to_s
      else obj
      end
    end

    # Replaces every numeric data array in a spec with its fingerprint and length.
    def strip_data(spec)
      case spec
      when Hash then spec.to_h { |k, v| [k, strip_data(v)] }
      when Array
        if spec.length > 1 && spec.all? { |v| v.is_a?(Numeric) || v.nil? || (v.is_a?(Array) && v.all? { |e| e.is_a?(Numeric) || e.nil? }) }
          { "$data" => "sha256:#{Digest::SHA256.hexdigest(JSON.generate(spec))}", "length" => spec.length }
        else
          spec.map { |v| strip_data(v) }
        end
      else spec
      end
    end

    def data_stripped?(spec)
      case spec
      when Hash then spec.key?("$data") || spec.values.any? { |v| data_stripped?(v) }
      when Array then spec.any? { |v| data_stripped?(v) }
      else false
      end
    end

    # A loaded `.rbplot` file.
    class ChartFile
      attr_reader :spec, :revisions, :metadata, :verification

      def initialize(doc)
        @metadata = doc.reject { |k, _| %w[spec history].include?(k) }
        @spec = doc.fetch("spec")
        @verification = doc["verification"]
        @revisions = []
        prev = nil
        Array(doc["history"]).each do |h|
          spec = h["spec"] || (prev && Agent::JsonPatch.apply(prev, h["patch"] || []))
          next unless spec

          @revisions << Revision.new(id: h["id"], message: h["message"], at: Time.iso8601(h["at"]), author: h["author"],
                                     spec: spec, fingerprint: h["fingerprint"])
          prev = spec
        end
      end

      def data_embedded? = @metadata["data_embedded"] != false

      # Rebuilds the chart. Files saved with `embed_data: false` need their data back first.
      def figure
        unless data_embedded?
          raise Rbplot::Error, "this .rbplot file was saved without its data (embed_data: false); only the spec, " \
                               "history and verification are available"
        end

        fig = Agent::Spec.from_spec(@spec, allow_files: false)
        fig.instance_variable_set(:@history, @revisions.dup)
        fig.instance_variable_set(:@history_pos, @revisions.length - 1)
        fig
      end
    end

    # Figure methods (mixed into Rbplot::Figure).
    module FigureMethods
      def history
        @history ||= []
      end

      # Records the chart's current state. Returns the new revision's id.
      def commit(message = nil, author: nil)
        spec = Agent::Spec.export(self)
        rev = Revision.new(id: History.spec_id(spec), message: message.to_s, at: Time.now.utc, author: author,
                           spec: spec, fingerprint: Verify.fingerprint(self))
        @history_pos ||= history.length - 1
        history.slice!((@history_pos + 1)..) if @history_pos < history.length - 1
        history << rev
        @history_pos = history.length - 1
        rev.id
      end

      # One line per revision, oldest first, with what changed.
      def log
        history.each_with_index.map do |rev, i|
          changes = i.zero? ? [] : History.diff_specs(history[i - 1].spec, rev.spec).map { |op| "#{op["op"]} #{op["path"]}" }
          rev.to_h.merge(current: i == @history_pos, changes: changes)
        end
      end

      def uncommitted_changes?
        return true if history.empty?

        History.stringify(Agent::Spec.export(self)) != History.stringify(history[@history_pos || -1].spec)
      end

      # Goes back one revision (discarding uncommitted edits). Returns self.
      def undo
        raise Rbplot::Error, "nothing to undo" if history.empty?

        target = uncommitted_changes? ? @history_pos : @history_pos - 1
        raise Rbplot::Error, "already at the first revision" if target.negative?

        restore!(target)
      end

      def redo
        raise Rbplot::Error, "nothing to redo" if history.empty? || @history_pos >= history.length - 1

        restore!(@history_pos + 1)
      end

      # `ref` is a revision id (or prefix), an index, "HEAD", or "HEAD~n".
      def checkout(ref)
        restore!(revision_index(ref))
      end

      def revision(ref) = history.fetch(revision_index(ref))

      # Yields each revision and the Figure built from it, oldest first.
      def replay
        return enum_for(:replay) unless block_given?

        history.each { |rev| yield rev, Agent::Spec.from_spec(rev.spec, allow_files: false) }
        self
      end

      # JSON Patch from an earlier revision (or another figure) to the current state.
      def spec_diff(ref = "HEAD")
        from = ref.is_a?(Figure) ? Agent::Spec.export(ref) : revision(ref).spec
        History.diff_specs(from, Agent::Spec.export(self))
      end

      # The `.rbplot` document as a Hash.
      def to_rbplot(embed_data: true, include_history: true)
        spec = History.stringify(Agent::Spec.export(self))
        hist = []
        if include_history
          prev = nil
          history.each do |rev|
            s = History.stringify(rev.spec)
            entry = rev.to_h.transform_keys(&:to_s)
            if prev.nil? then entry["spec"] = embed_data ? s : History.strip_data(s)
            else entry["patch"] = History.diff_specs(prev, s)
            end
            entry["patch"] = History.strip_data(entry["patch"]) if entry["patch"] && !embed_data
            hist << entry
            prev = s
          end
        end
        manifest = Verify.check(self)
        critique = Agent::Critique.audit(self)
        {
          "format" => FORMAT,
          "rbplot" => Rbplot::VERSION,
          "generator" => "rbplot #{Rbplot::VERSION} (ruby #{RUBY_VERSION})",
          "saved_at" => Time.now.utc.iso8601,
          "data_embedded" => embed_data,
          "data_fingerprint" => manifest.fingerprint,
          "spec" => embed_data ? spec : History.strip_data(spec),
          "history" => hist,
          "verification" => History.stringify(manifest.to_h),
          "critique" => { "score" => critique.score, "issues" => critique.issues.map { |i| i.code.to_s } }
        }
      end

      private

      def revision_index(ref)
        raise Rbplot::Error, "no revisions yet; call commit first" if history.empty?

        case ref
        when Integer then ref.negative? ? history.length + ref : ref
        when "HEAD" then @history_pos
        when /\AHEAD~(\d+)\z/ then @history_pos - $1.to_i
        when String
          idx = history.index { |r| r.id.start_with?(ref) }
          idx || raise(Rbplot::Error, "no revision #{ref.inspect}")
        else raise ArgumentError, "revision ref must be an id, index or HEAD~n"
        end.tap { |i| raise Rbplot::Error, "no revision #{ref.inspect}" unless i&.between?(0, history.length - 1) }
      end

      def restore!(index)
        built = Agent::Spec.from_spec(history[index].spec, validate: false, allow_files: true)
        keep = { :@history => history, :@history_pos => index }
        (instance_variables - keep.keys).each { |iv| remove_instance_variable(iv) }
        built.instance_variables.each { |iv| instance_variable_set(iv, built.instance_variable_get(iv)) }
        keep.each { |iv, v| instance_variable_set(iv, v) }
        @axes&.each { |ax| ax.instance_variable_set(:@figure, self) if ax.instance_variable_defined?(:@figure) }
        self
      end
    end
  end

  # Loads a `.rbplot` file (path or JSON string).
  def self.load_chart(path_or_json)
    text = path_or_json.lstrip.start_with?("{") ? path_or_json : File.read(path_or_json)
    doc = JSON.parse(text)
    raise Rbplot::Error, "not an .rbplot file (format #{doc["format"].inspect})" unless doc["format"].to_s.start_with?("rbplot/")

    History::ChartFile.new(doc)
  end
end
