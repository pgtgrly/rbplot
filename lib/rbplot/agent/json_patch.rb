# frozen_string_literal: true

require "json"

module Rbplot
  module Agent
    # RFC 6902 JSON Patch (with RFC 6901 JSON Pointer) over Chart Spec documents.
    # Lets agents edit a chart with a few small operations instead of regenerating it:
    #
    #   Rbplot.patch(fig, [
    #     { "op" => "replace", "path" => "/title", "value" => "Revenue (USD)" },
    #     { "op" => "add", "path" => "/series/-", "value" => { "type" => "line", "y" => [1, 2, 3] } },
    #     { "op" => "remove", "path" => "/series/0/show_values" }
    #   ])
    module JsonPatch
      OPS = %w[add remove replace move copy test].freeze

      class Error < SpecError; end

      module_function

      def rfc6902?(ops)
        list = ops.is_a?(Array) ? ops : [ops]
        !list.empty? && list.all? { |o| o.is_a?(Hash) && OPS.include?((o["op"] || o[:op]).to_s) && (o.key?("path") || o.key?(:path)) }
      end

      # Applies `ops` to a deep copy of `doc` (a JSON-compatible Hash) and returns it.
      # Raises JsonPatch::Error (with the failing op index) and leaves `doc` untouched.
      def apply(doc, ops)
        result = JSON.parse(JSON.generate(doc))
        Array(ops).each_with_index do |raw, i|
          op = raw.to_h { |k, v| [k.to_s, v] }
          begin
            result = apply_one(result, op)
          rescue Error => e
            raise Error.new("JSON Patch op ##{i} (#{op['op']} #{op['path']}): #{e.message}",
                            diagnostics: [{ path: "$.ops[#{i}]", message: e.message, suggestion: nil }])
          end
        end
        result
      end

      def apply_one(doc, op)
        path = parse_pointer(op["path"])
        case op["op"]
        when "add" then add(doc, path, deep_copy(op.fetch("value") { raise Error, "missing value" }))
        when "remove" then remove(doc, path).first
        when "replace"
          remove(doc, path)
          add(doc, path, deep_copy(op.fetch("value") { raise Error, "missing value" }))
        when "move"
          from = parse_pointer(op.fetch("from") { raise Error, "missing from" })
          raise Error, "cannot move a value into itself" if path[0, from.length] == from && path.length > from.length

          doc, value = remove(doc, from)
          add(doc, path, value)
        when "copy"
          value = get(doc, parse_pointer(op.fetch("from") { raise Error, "missing from" }))
          add(doc, path, deep_copy(value))
        when "test"
          raise Error, "test failed: #{get(doc, path).inspect} != #{op['value'].inspect}" unless get(doc, path) == op["value"]

          doc
        else raise Error, "unknown op #{op['op'].inspect}"
        end
      end

      def parse_pointer(pointer)
        raise Error, "path must be a string" unless pointer.is_a?(String)
        return [] if pointer.empty?
        raise Error, "path must start with /" unless pointer.start_with?("/")

        pointer[1..].split("/", -1).map { |t| t.gsub("~1", "/").gsub("~0", "~") }
      end

      def get(doc, path)
        path.reduce(doc) do |node, token|
          case node
          when Hash
            raise Error, "no member #{token.inspect}" unless node.key?(token)

            node[token]
          when Array then node.fetch(index(node, token, allow_end: false)) { raise Error, "index #{token} out of range" }
          else raise Error, "cannot descend into #{node.class}"
          end
        end
      end

      def add(doc, path, value)
        return value if path.empty?

        parent = get(doc, path[0...-1])
        key = path.last
        case parent
        when Hash then parent[key] = value
        when Array then parent.insert(index(parent, key, allow_end: true), value)
        else raise Error, "parent is not a container"
        end
        doc
      end

      def remove(doc, path)
        raise Error, "cannot remove the whole document" if path.empty?

        parent = get(doc, path[0...-1])
        key = path.last
        value = case parent
                when Hash
                  raise Error, "no member #{key.inspect}" unless parent.key?(key)

                  parent.delete(key)
                when Array
                  i = index(parent, key, allow_end: false)
                  raise Error, "index #{key} out of range" if i >= parent.length

                  parent.delete_at(i)
                else raise Error, "parent is not a container"
                end
        [doc, value]
      end

      def index(array, token, allow_end:)
        return array.length if token == "-" && allow_end
        raise Error, "bad array index #{token.inspect}" unless token.match?(/\A(0|[1-9]\d*)\z/)

        i = token.to_i
        raise Error, "index #{i} out of range" if i > array.length || (!allow_end && i >= array.length)

        i
      end

      def deep_copy(value)
        JSON.parse(JSON.generate([value])).first
      end
    end
  end

  # Applies an RFC 6902 patch to a Figure (via its spec) or to a spec Hash.
  # Returns a new Figure for a Figure, or the patched Hash for a Hash.
  def self.patch(target, ops)
    if target.is_a?(Figure)
      Agent::Spec.from_spec(Agent::JsonPatch.apply(target.to_spec, ops))
    else
      Agent::JsonPatch.apply(target, ops)
    end
  end
end
