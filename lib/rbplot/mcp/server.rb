# frozen_string_literal: true

require "json"
require_relative "../version"
require_relative "../agent/tools"
require_relative "../agent/spec"
require_relative "app_view"

module Rbplot
  module MCP
    # Zero-dependency Model Context Protocol (MCP) JSON-RPC 2.0 server over stdio (`rbplot mcp`).
    # Supports:
    # - MCP 2026-07-28 `server/discover` stateless capability discovery
    # - Official MCP Apps Extension (SEP-1865, 2026-01-26) serving `ui://rbplot/viewer`
    #   (`text/html;profile=mcp-app`) + `structuredContent` for live interactive charts in Claude,
    #   ChatGPT, VS Code Copilot, Cursor, and Goose
    # - Standard newline-delimited JSON-RPC AND LSP Content-Length framing
    class Server
      PROTOCOL_VERSION = "2026-07-28"
      SUPPORTED_PROTOCOLS = %w[2026-07-28 2025-11-25 2025-06-18 2025-03-26 2024-11-05].freeze
      PARSE_ERROR = Object.new.freeze
      MCP_APPS_EXTENSION = "io.modelcontextprotocol/ui"
      MCP_APPS_VERSION = "2026-01-26"

      def initialize(input: $stdin, output: $stdout, err: $stderr)
        @input = input
        @output = output
        @err = err
        @framing = :jsonl
        @session = Agent::Tools::SessionStore.new
      end

      # Main blocking stdio loop until EOF.
      def run
        @output.sync = true if @output.respond_to?(:sync=)
        while (msg = read_message)
          # JSON-RPC 2.0: a line that isn't JSON gets a -32700 reply and the session goes on.
          response = if msg.equal?(PARSE_ERROR) then error_response(nil, -32_700, "Parse error")
                     elsif msg.is_a?(Array) then batch(msg)
                     else handle_message(msg)
                     end
          write_message(response) if response
        end
      end

      # Dispatches a single parsed JSON-RPC 2.0 message Hash and returns a response Hash (or nil for notifications).
      def handle_message(msg)
        return error_response(nil, -32_600, "Invalid Request") unless msg.is_a?(Hash)

        id = msg["id"]
        method = msg["method"].to_s
        params = msg["params"] || {}

        case method
        when "server/discover"
          ok_response(id, {
            "protocolVersions" => SUPPORTED_PROTOCOLS,
            "serverInfo" => server_info,
            "capabilities" => server_capabilities,
            "instructions" => "Use rbplot_auto_plot for raw JSON data, rbplot_render for Chart Spec v1 (classic or Channel Grammar data/mark/encode), and rbplot_refine to edit a session figure_id with small patches instead of resending the chart."
          })
        when "initialize"
          # Echo the client's version only when we speak it; otherwise offer our latest and
          # let the client decide whether to continue.
          asked = params["protocolVersion"]
          ok_response(id, {
            "protocolVersion" => SUPPORTED_PROTOCOLS.include?(asked) ? asked : PROTOCOL_VERSION,
            "capabilities" => server_capabilities,
            "serverInfo" => server_info
          })
        when "notifications/initialized", "notifications/cancelled"
          nil
        when "ping"
          ok_response(id, {})
        when "tools/list"
          ok_response(id, { "tools" => Agent::Tools.definitions(format: :mcp) })
        when "tools/call"
          handle_tool_call(id, params)
        when "resources/list"
          ok_response(id, {
            "resources" => [
              {
                "uri" => "rbplot://llms.txt",
                "name" => "Rbplot LLM Quick Reference",
                "description" => "Concise API & workflow reference for AI coding agents",
                "mimeType" => "text/markdown"
              },
              {
                "uri" => "rbplot://schema.json",
                "name" => "Rbplot Chart Spec v1 JSON Schema",
                "description" => "Draft 2020-12 JSON Schema for Chart Spec v1",
                "mimeType" => "application/schema+json"
              },
              {
                "uri" => AppView::RESOURCE_URI,
                "name" => "Rbplot Interactive Chart Viewer (MCP App)",
                "description" => "Bidirectional interactive SVG chart viewer with theme toggle, auto-insights, and visual audit badge (SEP-1865)",
                "mimeType" => AppView::MIME_TYPE,
                "_meta" => { "ui" => { "prefersBorder" => true } }
              }
            ] + Catalog.entries.map do |e|
              { "uri" => "rbplot://charts/#{e.name}", "name" => e.name.to_s, "description" => e.description,
                "mimeType" => "image/svg+xml" }
            end
          })
        when "resources/read"
          handle_resource_read(id, params)
        else
          return nil if id.nil?

          error_response(id, -32_601, "Method not found: #{method}")
        end
      rescue StandardError => e
        return nil if id.nil?

        error_response(id, -32_603, "Internal server error: #{e.message}")
      end

      private

      def server_info
        { "name" => "rbplot", "version" => Rbplot::VERSION }
      end

      def server_capabilities
        {
          "tools" => {},
          "resources" => {},
          "extensions" => {
            MCP_APPS_EXTENSION => { "version" => MCP_APPS_VERSION }
          }
        }
      end

      def handle_tool_call(id, params)
        tool_name = params["name"]
        args = params["arguments"] || {}
        res = Agent::Tools.execute(tool_name, args, session: @session)

        if res[:ok]
          content = []
          if res[:image_base64]
            content << {
              "type" => "image",
              "data" => res[:image_base64],
              "mimeType" => "image/png"
            }
          end
          content << {
            "type" => "text",
            "text" => JSON.pretty_generate(res[:data])
          }
          payload = { "content" => content, "isError" => false }
          if Agent::Tools::UI_TOOLS.include?(tool_name.to_s)
            structured = {
              "figure_id" => res[:data][:figure_id],
              "width" => res[:data][:width],
              "height" => res[:data][:height],
              "svg" => res[:app_svg] || res[:data][:svg],
              "audit" => res[:data][:audit],
              "description" => res[:data][:description],
              "resolved_spec" => res[:data][:resolved_spec]
            }.compact
            payload["structuredContent"] = structured
          end
          ok_response(id, payload)
        else
          err_payload = { error: res[:error], diagnostics: res[:diagnostics] }.compact
          ok_response(id, {
            "content" => [{ "type" => "text", "text" => JSON.pretty_generate(err_payload) }],
            "isError" => true
          })
        end
      end

      def handle_resource_read(id, params)
        uri = params["uri"].to_s
        case uri
        when "rbplot://llms.txt"
          path = File.expand_path("../../../llms.txt", __dir__)
          text = File.exist?(path) ? File.read(path, encoding: "UTF-8") : "# Rbplot v#{Rbplot::VERSION}\n"
          ok_response(id, {
            "contents" => [{ "uri" => uri, "mimeType" => "text/markdown", "text" => text }]
          })
        when "rbplot://schema.json"
          ok_response(id, {
            "contents" => [{ "uri" => uri, "mimeType" => "application/schema+json", "text" => JSON.pretty_generate(Agent::Spec.schema) }]
          })
        when %r{\Arbplot://charts/([\w.-]+)\z}
          fig = Catalog.render(Regexp.last_match(1))
          ok_response(id, {
            "contents" => [
              { "uri" => uri, "mimeType" => "image/svg+xml", "text" => fig.to_svg },
              { "uri" => "#{uri}#spec", "mimeType" => "application/json", "text" => JSON.generate(fig.to_spec) }
            ]
          })
        when AppView::RESOURCE_URI
          ok_response(id, {
            "contents" => [{
              "uri" => uri,
              "mimeType" => AppView::MIME_TYPE,
              "text" => AppView.html,
              "_meta" => { "ui" => { "prefersBorder" => true } }
            }]
          })
        else
          error_response(id, -32_602, "Unknown resource URI: #{uri}")
        end
      end

      def ok_response(id, result)
        { "jsonrpc" => "2.0", "id" => id, "result" => result }
      end

      def utf8(str)
        str.encoding == Encoding::UTF_8 ? str : str.dup.force_encoding(Encoding::UTF_8)
      end

      def error_response(id, code, message)
        { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
      end

      def read_message
        loop do
          line = @input.gets
          return nil if line.nil?

          # MCP clients often spawn servers without a UTF-8 locale; JSON-RPC is always UTF-8.
          stripped = utf8(line).strip
          next if stripped.empty?

          if stripped.start_with?("Content-Length:")
            @framing = :content_length
            len = stripped.split(":", 2).last.strip.to_i
            # Drain remaining headers until blank line
            while (hdr = @input.gets)
              break if hdr.strip.empty?
            end
            body = @input.read(len)
            return nil if body.nil? || body.empty?

            return JSON.parse(utf8(body))
          else
            @framing = :jsonl
            return JSON.parse(stripped)
          end
        end
      rescue JSON::ParserError => e
        @err.puts("[rbplot mcp] Invalid JSON input: #{e.message}") if @err
        PARSE_ERROR
      end

      # A JSON-RPC batch: the responses to its requests, in an array (nothing for notifications only).
      def batch(messages)
        return error_response(nil, -32_600, "Invalid Request") if messages.empty?

        out = messages.filter_map { |m| handle_message(m) }
        out.empty? ? nil : out
      end

      def write_message(payload)
        json = JSON.generate(payload)
        if @framing == :content_length
          @output.write("Content-Length: #{json.bytesize}\r\n\r\n#{json}")
        else
          @output.puts(json)
        end
        @output.flush if @output.respond_to?(:flush)
      end
    end
  end
end
