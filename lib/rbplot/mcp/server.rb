# frozen_string_literal: true

require "json"
require_relative "../version"
require_relative "../agent/tools"
require_relative "../agent/spec"

module Rbplot
  module MCP
    # Zero-dependency Model Context Protocol (MCP) JSON-RPC 2.0 server over stdio (`rbplot mcp`).
    # Supports both standard newline-delimited JSON-RPC (MCP stdio spec) and LSP-style
    # Content-Length framing so it works seamlessly with Claude Code, Claude Desktop, Cursor,
    # Windsurf, Antigravity, and custom agent harnesses.
    class Server
      PROTOCOL_VERSION = "2024-11-05"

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
          response = handle_message(msg)
          write_message(response) if response
        end
      end

      # Dispatches a single parsed JSON-RPC 2.0 message Hash and returns a response Hash (or nil for notifications).
      def handle_message(msg)
        return nil unless msg.is_a?(Hash)

        id = msg["id"]
        method = msg["method"].to_s
        params = msg["params"] || {}

        case method
        when "initialize"
          client_ver = params["protocolVersion"] || PROTOCOL_VERSION
          ok_response(id, {
            "protocolVersion" => client_ver,
            "capabilities" => {
              "tools" => {},
              "resources" => {}
            },
            "serverInfo" => {
              "name" => "rbplot",
              "version" => Rbplot::VERSION
            }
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
                "description" => "Draft 2020-12 JSON Schema for zero-hallucination chart specs",
                "mimeType" => "application/schema+json"
              }
            ]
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
          ok_response(id, { "content" => content, "isError" => false })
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
          text = File.exist?(path) ? File.read(path) : "# Rbplot v#{Rbplot::VERSION}\n"
          ok_response(id, {
            "contents" => [{ "uri" => uri, "mimeType" => "text/markdown", "text" => text }]
          })
        when "rbplot://schema.json"
          ok_response(id, {
            "contents" => [{ "uri" => uri, "mimeType" => "application/schema+json", "text" => JSON.pretty_generate(Agent::Spec.schema) }]
          })
        else
          error_response(id, -32_602, "Unknown resource URI: #{uri}")
        end
      end

      def ok_response(id, result)
        { "jsonrpc" => "2.0", "id" => id, "result" => result }
      end

      def error_response(id, code, message)
        { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
      end

      def read_message
        loop do
          line = @input.gets
          return nil if line.nil?

          stripped = line.strip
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

            return JSON.parse(body)
          else
            @framing = :jsonl
            return JSON.parse(stripped)
          end
        end
      rescue JSON::ParserError => e
        @err.puts("[rbplot mcp] Invalid JSON input: #{e.message}") if @err
        nil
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
