# frozen_string_literal: true

require "json"
require "date"

module Rbplot
  # A chart linter. `Rbplot::Critic.analyze(input)` takes an rbplot Figure, a Chart Spec v1
  # (Hash or JSON), or a Vega-Lite v5 spec with inline data, and returns a Report with:
  #
  #   report.diagnostics      # every finding, tagged with the layer it belongs to
  #   report.suggested_fixes  # what to change, in plain words
  #   report.corrected_spec   # a Chart Spec v1 with the automatic repairs applied
  #   report.corrected_figure # the repaired Figure, ready to render
  #   report.verification     # the Rbplot::Verify manifest for the original chart
  #
  # Layers: :perceptual, :accessibility, :layout, :editorial (from Agent::Critique) plus
  # :data_integrity, :temporal, :statistical, :semantic and :privacy (below). Every check is
  # deterministic: no model calls, no network.
  module Critic
    LAYERS = %i[perceptual accessibility layout editorial data_integrity temporal statistical semantic privacy].freeze

    # Which layer each existing Agent::Critique code belongs to.
    CRITIQUE_LAYERS = {
      empty_figure: :data_integrity,
      text_overflow: :layout, text_collision: :layout, tiny_text: :accessibility,
      wcag_text_contrast: :accessibility, colorblind_separability: :accessibility,
      bar_truncated_baseline: :perceptual, area_truncated_baseline: :perceptual,
      log_scale_bars: :perceptual, dual_axis_ambiguity: :perceptual, pie_micro_slivers: :perceptual,
      excessive_series_palette: :perceptual, overplotting_scatter: :perceptual,
      unthinned_dense_line: :perceptual, unsorted_line_x: :data_integrity,
      cropped_time_range: :temporal, pie_shares_do_not_sum: :data_integrity,
      missing_title: :editorial, missing_axis_labels: :editorial, unlabeled_multi_series: :editorial
    }.freeze

    Diagnostic = Struct.new(:code, :layer, :severity, :message, :suggestion, :fixable, :details, keyword_init: true) do
      def to_h
        { code: code, layer: layer, severity: severity, message: message, suggestion: suggestion,
          fixable: !!fixable, details: details || {} }
      end
    end

    class Report
      attr_reader :source_format, :diagnostics, :score, :verification, :corrected_figure, :applied_fixes

      def initialize(source_format:, diagnostics:, score:, verification:, corrected_figure:, applied_fixes:)
        @source_format = source_format
        @diagnostics = diagnostics
        @score = score
        @verification = verification
        @corrected_figure = corrected_figure
        @applied_fixes = applied_fixes
      end

      def errors = @diagnostics.select { |d| d.severity == :error }
      def warnings = @diagnostics.select { |d| d.severity == :warning }
      def passed? = errors.empty?

      def by_layer
        LAYERS.to_h { |l| [l, @diagnostics.select { |d| d.layer == l }] }.reject { |_, v| v.empty? }
      end

      def suggested_fixes
        @diagnostics.map { |d| { code: d.code, fix: d.suggestion, automatic: !!d.fixable } }
      end

      def corrected_spec
        @corrected_figure&.to_spec
      end

      # The repaired chart as Vega-Lite, for inputs that came in as Vega-Lite.
      def corrected_vega_lite
        @corrected_figure && Agent::VegaLite.from_figure(@corrected_figure)
      end

      def to_h
        {
          source_format: @source_format, score: @score, passed: passed?,
          diagnostics: @diagnostics.map(&:to_h),
          suggested_fixes: suggested_fixes, applied_fixes: @applied_fixes,
          verification: @verification&.to_h
        }
      end

      def to_json(*args) = JSON.generate(to_h, *args)

      def to_markdown
        out = ["# Chart review: #{@score}/100 (#{passed? ? "passes" : "fails"})", ""]
        if @diagnostics.empty?
          out << "No problems found."
        else
          by_layer.each do |layer, ds|
            out << "## #{layer.to_s.tr("_", " ").capitalize}"
            ds.each { |d| out << "- **#{d.severity}** `#{d.code}`: #{d.message} #{d.suggestion}" }
            out << ""
          end
        end
        out << "" << "Automatic repairs: #{@applied_fixes.empty? ? "none" : @applied_fixes.join("; ")}"
        out.join("\n")
      end
    end

    module_function

    # Lints a chart. `input` is a Figure, a Chart Spec v1, or a Vega-Lite spec (Hash or JSON).
    # Specs never read local files here (`allow_files: false`).
    def analyze(input, fix: true)
      fig, format = to_figure(input)
      diags = critique_diagnostics(fig)
      diags.concat(data_integrity(fig))
      diags.concat(temporal(fig))
      diags.concat(statistical(fig))
      diags.concat(semantic(fig))
      diags.concat(privacy(fig))
      diags = diags.uniq { |d| [d.code, d.details&.dig(:axes_index), d.details&.dig(:series_index), d.details&.dig(:text)] }

      verification = Verify.check(fig)
      corrected, applied = fix ? repair(fig, diags) : [nil, []]
      Report.new(source_format: format, diagnostics: diags, score: score(diags), verification: verification,
                 corrected_figure: corrected, applied_fixes: applied)
    end

    def to_figure(input)
      return [input, :figure] if input.is_a?(Figure)

      hash = input.is_a?(String) ? JSON.parse(input) : input
      raise ArgumentError, "Critic.analyze expects a Figure, a Chart Spec, or a Vega-Lite spec" unless hash.is_a?(Hash)

      keys = hash.keys.map(&:to_s)
      vega = keys.include?("mark") || keys.include?("encoding") || hash.to_a.flatten.first(2).any? { |v| v.to_s.include?("vega-lite") } ||
             (hash["$schema"] || hash[:$schema]).to_s.include?("vega")
      vega ? [Agent::VegaLite.to_figure(hash), :vega_lite] : [Agent::Spec.from_spec(hash, allow_files: false), :spec]
    end

    def critique_diagnostics(fig)
      Agent::Critique.audit(fig).issues.map do |i|
        Diagnostic.new(code: i.code, layer: CRITIQUE_LAYERS.fetch(i.code, :perceptual), severity: i.severity,
                       message: i.message, suggestion: i.suggestion, fixable: i.fixable, details: i.details)
      end
    end

    # --- data integrity: values that never reach the page -------------------------------

    def data_integrity(fig)
      out = []
      each_series(fig) do |ax, idx, s, sidx|
        ys = series_values(s)
        next unless ys && !ys.empty?

        missing = ys.count { |v| !finite?(v) }
        if missing.positive?
          share = missing.fdiv(ys.length)
          line = s.is_a?(Artist::Line2D)
          out << Diagnostic.new(
            code: :missing_values_hidden, layer: :data_integrity, severity: share > 0.1 ? :warning : :info,
            message: "Axes ##{idx + 1} series #{name(s, sidx)} has #{missing} missing or non-numeric value#{"s" if missing > 1} " \
                     "(#{(share * 100).round(1)}%) that #{line ? "show as gaps" : "are not drawn"}, and the chart doesn't say so.",
            suggestion: "Mention the missing values in the caption, or fill them explicitly before plotting.",
            fixable: false, details: { axes_index: idx, series_index: sidx, missing: missing, total: ys.length }
          )
        end
      end

      fig.axes.each_with_index do |ax, idx|
        clipped = clipped_points(ax)
        next unless clipped.positive?

        out << Diagnostic.new(code: :points_outside_limits, layer: :data_integrity, severity: :warning,
                              message: "Axes ##{idx + 1} sets limits that hide #{clipped} data point#{"s" if clipped > 1}.",
                              suggestion: "Widen the axis limits, or say in the caption that outliers are off-chart.",
                              fixable: false, details: { axes_index: idx, hidden: clipped })
      end
      out
    end

    # --- temporal: time axes that misrepresent time -----------------------------------------

    def temporal(fig)
      out = []
      fig.axes.each_with_index do |ax, idx|
        next unless ax.xscale.is_a?(Scale::DateTime)

        ax.series.each_with_index do |s, sidx|
          next unless s.respond_to?(:x) && s.x.is_a?(Array) && s.x.length >= 6

          xs = s.x.select { |v| finite?(v) }.sort
          steps = xs.each_cons(2).map { |a, b| b - a }.select(&:positive?)
          next if steps.length < 4

          median = steps.sort[steps.length / 2]
          gaps = steps.count { |d| d > 2.5 * median }
          if gaps.positive? && s.is_a?(Artist::Line2D) && s.y.none? { |v| !finite?(v) }
            out << Diagnostic.new(
              code: :irregular_time_gaps, layer: :temporal, severity: :warning,
              message: "Axes ##{idx + 1} series #{name(s, sidx)} skips #{gaps} stretch#{"es" if gaps > 1} of time, " \
                       "but the line runs straight across them as if values were known.",
              suggestion: "Insert nil for the missing periods so the line breaks, or use markers.",
              fixable: false, details: { axes_index: idx, series_index: sidx, gaps: gaps }
            )
          end

          partial = partial_last_period(xs, s, median)
          out << partial.tap { |d| d.details.merge!(axes_index: idx, series_index: sidx) } if partial
        end
      end
      out
    end

    # The last bucket of a daily/weekly/monthly series that is still in progress usually shows
    # a misleading drop.
    def partial_last_period(xs, s, median)
      ys = series_values(s)
      return nil unless ys && ys.length == s.x.length && ys.length >= 4

      last_t = xs.last
      now = Time.now.to_f
      return nil unless now >= last_t && now - last_t < median

      last = ys.last.to_f
      prev = ys[-4..-2].select { |v| finite?(v) }
      return nil if prev.empty?

      avg = prev.sum / prev.length
      return nil unless avg.positive? && last < 0.75 * avg

      Diagnostic.new(code: :incomplete_last_period, layer: :temporal, severity: :warning,
                     message: "The last period in #{name(s, 0)} looks incomplete: it ends #{((now - last_t) / 86_400).round(1)} days ago " \
                              "and is #{((1 - last / avg) * 100).round}% below the previous periods.",
                     suggestion: "Drop or mark the current, unfinished period (e.g. a dashed segment and a 'so far' label).",
                     fixable: false, details: {})
    end

    # --- statistical: summaries shown without their uncertainty -------------------------------

    SUMMARY_WORDS = /\b(mean|average|avg|median|estimate|predicted|forecast|rate per)\b/i

    def statistical(fig)
      out = []
      fig.axes.each_with_index do |ax, idx|
        labels = [ax.ylabel, ax.title, *ax.series.map(&:label)].compact.join(" ")
        next unless labels.match?(SUMMARY_WORDS)

        has_error = ax.series.any? do |s|
          s.is_a?(Artist::ErrorBarSeries) || s.is_a?(Artist::BoxPlotSeries) ||
            %w[BandSeries FanChartSeries ConfidenceBand ViolinSeries].include?(s.class.name.split("::").last) ||
            (s.is_a?(Artist::AreaSeries) && s.y2.is_a?(Array))
        end
        next if has_error

        word = labels[SUMMARY_WORDS]
        out << Diagnostic.new(code: :missing_uncertainty, layer: :statistical, severity: :info,
                              message: "Axes ##{idx + 1} shows #{word.downcase} values without error bars or intervals.",
                              suggestion: "Add error bars or a confidence band, or state the sample size in the caption.",
                              fixable: false, details: { axes_index: idx })
      end

      fig.axes.each_with_index do |ax, idx|
        ax.series.each_with_index do |s, sidx|
          next unless s.is_a?(Artist::HistogramSeries) && s.counts.length.positive?

          n = s.counts.sum
          bins = s.counts.length
          next unless n.positive? && (bins > 2 * Math.sqrt(n) + 10 || (n > 200 && bins < 5))

          out << Diagnostic.new(code: :histogram_bins, layer: :statistical, severity: :info,
                                message: "Axes ##{idx + 1} histogram uses #{bins} bins for #{n.round} observations, which #{bins < 5 ? "hides the shape" : "mostly shows noise"}.",
                                suggestion: "Use `bins: :auto` (Freedman-Diaconis) or about #{Math.sqrt(n).round} bins.",
                                fixable: false, details: { axes_index: idx, series_index: sidx })
        end
      end
      out
    end

    # --- semantic: comparisons that mix units or kinds of number -----------------------------

    CURRENCY = /(US\$|\$|€|£|¥|₹|\b(?:USD|EUR|GBP|JPY|INR|CNY)\b)/
    UNIT = /\((?:in\s+)?([a-zA-Z%°µ\/²³ ]{1,12})\)\s*\z/

    def semantic(fig)
      out = []
      fig.axes.each_with_index do |ax, idx|
        labels = ax.series.map(&:label).compact.map(&:to_s)
        next if labels.length < 2

        currencies = labels.map { |l| l[CURRENCY] }.compact.map { |c| normalize_currency(c) }.uniq
        units = labels.map { |l| l[UNIT, 1]&.strip&.downcase }.compact.uniq
        mixed = currencies.length > 1 ? currencies : (units.length > 1 ? units : nil)
        if mixed
          out << Diagnostic.new(code: :mixed_units, layer: :semantic, severity: :warning,
                                message: "Axes ##{idx + 1} plots series in different units (#{mixed.join(", ")}) on one axis.",
                                suggestion: "Convert to one unit, or use small multiples with their own axes.",
                                fixable: false, details: { axes_index: idx, units: mixed })
        end

        ranges = ax.series.filter_map { |s| (v = series_values(s)&.select { |x| finite?(x) }) && !v.empty? ? [s, v.min, v.max] : nil }
        share = ranges.select { |_, lo, hi| lo >= 0 && hi <= 1.0 }
        big = ranges.select { |_, _, hi| hi > 10 }
        next unless share.any? && big.any?

        out << Diagnostic.new(code: :share_and_count_mixed, layer: :semantic, severity: :warning,
                              message: "Axes ##{idx + 1} mixes a ratio (0-1) with counts or amounts on the same scale, so the ratio looks flat.",
                              suggestion: "Plot the ratio on its own axes or as a percentage in a separate panel.",
                              fixable: false, details: { axes_index: idx })
      end
      out
    end

    def normalize_currency(c)
      { "$" => "USD", "US$" => "USD", "€" => "EUR", "£" => "GBP", "¥" => "JPY", "₹" => "INR" }.fetch(c, c)
    end

    # --- privacy: personal data printed in labels ---------------------------------------------

    PRIVACY_PATTERNS = {
      email: /\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b/,
      phone: /(?<![\w.])\+?\d[\d\s().-]{8,}\d\b/,
      card_number: /\b(?:\d[ -]?){13,19}\b/,
      us_ssn: /\b\d{3}-\d{2}-\d{4}\b/,
      india_pan: /\b[A-Z]{5}\d{4}[A-Z]\b/,
      india_aadhaar: /\b\d{4}\s\d{4}\s\d{4}\b/,
      ip_address: /\b(?:\d{1,3}\.){3}\d{1,3}\b/
    }.freeze

    def privacy(fig)
      found = {}
      chart_texts(fig).each do |text|
        PRIVACY_PATTERNS.each do |kind, re|
          text.scan(re).each do |m|
            m = m.is_a?(Array) ? m.first : m
            next if kind == :card_number && !luhn?(m.gsub(/\D/, ""))
            next if kind == :phone && m.gsub(/\D/, "").length < 9
            next if kind == :phone && text.match?(PRIVACY_PATTERNS[:card_number]) && luhn?(m.gsub(/\D/, ""))
            next if kind == :ip_address && m.split(".").any? { |o| o.to_i > 255 }

            (found[kind] ||= []) << m
          end
        end
      end
      found.map do |kind, matches|
        Diagnostic.new(code: :personal_data_in_labels, layer: :privacy, severity: :warning,
                       message: "The chart prints #{matches.length} #{kind.to_s.tr("_", " ")}#{"s" if matches.length > 1} in its text " \
                                "(e.g. #{redact(matches.first)}).",
                       suggestion: "Aggregate or pseudonymise before plotting; `fig.redact!` masks them in place.",
                       fixable: true, details: { kind: kind, count: matches.length, text: kind })
      end
    end

    def luhn?(digits)
      return false unless digits.length.between?(13, 19)

      sum = digits.reverse.chars.each_with_index.sum do |ch, i|
        d = ch.to_i
        d *= 2 if i.odd?
        d > 9 ? d - 9 : d
      end
      (sum % 10).zero?
    end

    def redact(str)
      s = str.to_s
      return s.sub(/\A(.).*(@.*)\z/) { "#{$1}***#{$2}" } if s.include?("@")

      s.length <= 4 ? "****" : "#{"*" * (s.length - 4)}#{s[-4..]}"
    end

    # Masks personal data in every title, label, category and annotation of `fig`.
    def redact!(fig)
      count = 0
      masker = lambda do |text|
        next text unless text.is_a?(String)

        PRIVACY_PATTERNS.each do |kind, re|
          text = text.gsub(re) do |m|
            if kind == :card_number && !luhn?(m.gsub(/\D/, "")) then m
            elsif kind == :phone && m.gsub(/\D/, "").length < 9 then m
            else
              count += 1
              redact(m)
            end
          end
        end
        text
      end
      fig.suptitle(masker.call(fig.suptitle)) if fig.suptitle
      fig.axes.each do |ax|
        %i[title xlabel ylabel subtitle caption].each do |attr|
          next unless ax.respond_to?(attr) && ax.respond_to?(:"#{attr}=")

          v = ax.public_send(attr)
          ax.public_send(:"#{attr}=", masker.call(v)) if v.is_a?(String)
        end
        ax.series.each do |s|
          s.label = masker.call(s.label) if s.label.is_a?(String)
          s.labels.map! { |l| masker.call(l) } if s.respond_to?(:labels) && s.labels.is_a?(Array) && !s.labels.frozen?
          s.instance_variable_set(:@text, masker.call(s.text)) if s.respond_to?(:text) && s.text.is_a?(String)
          %i[@positions @x @xticklabels @yticklabels].each do |iv|
            v = s.instance_variable_get(iv)
            next unless v.is_a?(Array) && v.any? { |e| e.is_a?(String) }

            s.instance_variable_set(iv, v.map { |e| e.is_a?(String) ? masker.call(e) : e })
          end
          # The Chart Spec is exported from the recorded call, so mask it there too.
          call = s.instance_variable_get(:@source_call)
          s.instance_variable_set(:@source_call, deep_map_strings(call, &masker)) if call
        end
        %i[@custom_xticklabels @custom_yticklabels].each do |iv|
          v = ax.instance_variable_get(iv)
          ax.instance_variable_set(iv, v.map { |l| masker.call(l) }) if v.is_a?(Array)
        end
      end
      count
    end

    def deep_map_strings(obj, &blk)
      case obj
      when String then blk.call(obj)
      when Array then obj.map { |v| deep_map_strings(v, &blk) }
      when Hash then obj.to_h { |k, v| [k, deep_map_strings(v, &blk)] }
      else obj
      end
    end

    # --- repair ---------------------------------------------------------------------------------

    def repair(fig, diags)
      copy = Agent::Spec.from_spec(fig.to_spec, allow_files: false)
      result = Agent::Critique.auto_fix!(copy, force: true)
      applied = Array(result.is_a?(Hash) ? (result[:applied_fixes] || result["applied_fixes"]) : nil)
      if diags.any? { |d| d.code == :personal_data_in_labels }
        n = redact!(copy)
        applied << "masked #{n} piece#{"s" if n != 1} of personal data" if n.positive?
      end
      [copy, applied]
    rescue Rbplot::Error, ArgumentError, NoMethodError
      [nil, []]
    end

    def score(diags)
      penalty = diags.sum { |d| { error: 18, warning: 7, info: 2 }.fetch(d.severity, 0) }
      [100 - penalty, 0].max
    end

    # --- helpers --------------------------------------------------------------------------------

    def each_series(fig)
      fig.axes.each_with_index do |ax, idx|
        ax.series.each_with_index { |s, sidx| yield ax, idx, s, sidx }
      end
    end

    def series_values(s)
      case s
      when Artist::Line2D, Artist::ScatterSeries, Artist::ErrorBarSeries then s.y
      when Artist::BarSeries then s.values
      when Artist::PieSeries then s.values
      when Artist::AreaSeries then s.y1
      end
    end

    def finite?(v)
      v.is_a?(Numeric) && (!v.is_a?(Float) || v.finite?)
    end

    def name(s, sidx)
      s.label ? "\"#{s.label}\"" : "##{sidx + 1}"
    end

    def clipped_points(ax)
      xl = ax.xlim
      yl = ax.ylim
      return 0 unless (xl && xl.compact.length == 2) || (yl && yl.compact.length == 2)

      ax.series.sum do |s|
        next 0 unless s.is_a?(Artist::Line2D) || s.is_a?(Artist::ScatterSeries)

        s.x.zip(s.y).count do |x, y|
          next false unless finite?(x) && finite?(y)

          out_x = xl && xl.compact.length == 2 && !x.between?(*xl.minmax)
          out_y = yl && yl.compact.length == 2 && !y.between?(*yl.minmax)
          out_x || out_y
        end
      end
    end

    def chart_texts(fig)
      texts = [fig.suptitle]
      fig.axes.each do |ax|
        texts.concat(%i[title xlabel ylabel subtitle caption].map { |a| ax.respond_to?(a) ? ax.public_send(a) : nil })
        texts.concat(Array(ax.instance_variable_get(:@custom_xticklabels)))
        texts.concat(Array(ax.instance_variable_get(:@custom_yticklabels)))
        ax.series.each do |s|
          texts << s.label
          texts.concat(Array(s.labels)) if s.respond_to?(:labels)
          texts << s.text if s.respond_to?(:text)
          %i[@positions @x @xticklabels @yticklabels].each do |iv|
            v = s.instance_variable_get(iv)
            texts.concat(v.grep(String)) if v.is_a?(Array)
          end
        end
      end
      texts.compact.map(&:to_s).reject(&:empty?)
    end
  end

  def self.critic
    Critic
  end
end
