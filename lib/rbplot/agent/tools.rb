# frozen_string_literal: true

require "base64"
require "json"
require_relative "../color"
require_relative "../theme"
require_relative "spec"
require_relative "auto"
require_relative "critique"
require_relative "describe"

module Rbplot
  module Agent
    # Universal AI Agent Tool Definitions & Execution Dispatcher.
    # Powers both the built-in MCP server (`rbplot mcp`) and native Ruby/Rails AI frameworks
    # via `Rbplot.tool_definitions(format: :mcp | :openai | :anthropic | :gemini)`.
    module Tools
      DEFINITIONS = [
        {
          name: "rbplot_render",
          description: "Render a publication-grade chart from a declarative Rbplot Chart Spec v1 into SVG, PNG (base64 image), PDF, interactive HTML, or terminal Braille, with built-in zero-vision-token visual audit and statistical summary.",
          input_schema: {
            "type" => "object",
            "required" => ["spec"],
            "properties" => {
              "spec" => { "type" => "object", "description" => "Rbplot Chart Spec v1 object (call rbplot_spec_schema for full schema)." },
              "format" => { "type" => "string", "enum" => %w[svg png html pdf terminal scene_graph], "default" => "svg" },
              "output_path" => { "type" => "string", "description" => "Optional file path to save the rendered artifact to disk." },
              "auto_fix" => { "type" => "boolean", "default" => true, "description" => "Automatically repair visual collisions, baseline truncation, or density issues." },
              "include_audit" => { "type" => "boolean", "default" => true },
              "include_description" => { "type" => "boolean", "default" => true }
            }
          }
        },
        {
          name: "rbplot_auto_plot",
          description: "Automatically profile raw JSON data (rows, columns, key-value map, 1D distribution, or 2D matrix), choose the statistically optimal chart type and WCAG AA Impeccable formatting, auto-fix visual issues, and render.",
          input_schema: {
            "type" => "object",
            "required" => ["data"],
            "properties" => {
              "data" => { "description" => "Raw data: array of row objects, {category: value} map, {col: [...]} columnar object, numeric array, or 2D numeric matrix." },
              "x" => { "type" => "string", "description" => "Optional x column name." },
              "y" => { "type" => "string", "description" => "Optional y column name." },
              "hue" => { "type" => "string", "description" => "Optional grouping column name." },
              "intent" => { "type" => "string", "enum" => %w[auto trend comparison distribution relationship composition waterfall funnel calendar cumulative], "default" => "auto" },
              "title" => { "type" => "string" },
              "subtitle" => { "type" => "string" },
              "caption" => { "type" => "string" },
              "theme" => { "type" => "string", "enum" => Spec::VALID_THEMES, "default" => "impeccable" },
              "format" => { "type" => "string", "enum" => %w[svg png html pdf terminal], "default" => "svg" },
              "output_path" => { "type" => "string" },
              "polish" => { "type" => "boolean", "default" => true }
            }
          }
        },
        {
          name: "rbplot_critique",
          description: "Run a zero-vision-token deterministic visual craft audit on a Chart Spec (checks text collisions, canvas overflow, WCAG 2.1 AA contrast, colorblind OKLab separability, truncated bar baselines, and overplotting).",
          input_schema: {
            "type" => "object",
            "required" => ["spec"],
            "properties" => {
              "spec" => { "type" => "object", "description" => "Rbplot Chart Spec v1 object." },
              "auto_fix" => { "type" => "boolean", "default" => false, "description" => "If true, applies deterministic fixes and returns the updated spec alongside before/after scores." }
            }
          }
        },
        {
          name: "rbplot_describe",
          description: "Extract deterministic statistical insights (peaks, troughs, trends, percentage changes, correlations, outliers) and WCAG screen-reader alt-text from a Chart Spec.",
          input_schema: {
            "type" => "object",
            "required" => ["spec"],
            "properties" => {
              "spec" => { "type" => "object", "description" => "Rbplot Chart Spec v1 object." }
            }
          }
        },
        {
          name: "rbplot_spec_schema",
          description: "Return the full JSON Schema (Draft 2020-12) for Rbplot Chart Spec v1, plus supported plot types, themes, and colormaps.",
          input_schema: {
            "type" => "object",
            "properties" => {}
          }
        },
        {
          name: "rbplot_list_themes",
          description: "List all built-in Rbplot themes with surface/ink colors, verified WCAG 2.1 AA contrast ratios, and colorblind-safety status.",
          input_schema: {
            "type" => "object",
            "properties" => {}
          }
        }
      ].freeze

      module_function

      # Exports tool schemas in `:mcp`, `:openai`, `:anthropic`, or `:gemini` wire formats.
      def definitions(format: :mcp)
        case format.to_sym
        when :mcp
          DEFINITIONS.map do |d|
            { "name" => d[:name], "description" => d[:description], "inputSchema" => d[:input_schema] }
          end
        when :openai
          DEFINITIONS.map do |d|
            {
              "type" => "function",
              "function" => {
                "name" => d[:name],
                "description" => d[:description],
                "parameters" => d[:input_schema]
              }
            }
          end
        when :anthropic
          DEFINITIONS.map do |d|
            { "name" => d[:name], "description" => d[:description], "input_schema" => d[:input_schema] }
          end
        when :gemini
          DEFINITIONS.map do |d|
            { "name" => d[:name], "description" => d[:description], "parameters" => d[:input_schema] }
          end
        else
          raise InvalidStyleError, "Unknown tool format #{format.inspect}. Use :mcp, :openai, :anthropic, or :gemini."
        end
      end

      # Executes a named agent tool and returns a structured result Hash (`ok`, `data`, optional `image_base64`).
      def execute(name, raw_args = {})
        args = stringify_top(raw_args || {})
        case name.to_s
        when "rbplot_render"
          run_render(args)
        when "rbplot_auto_plot"
          run_auto_plot(args)
        when "rbplot_critique"
          run_critique(args)
        when "rbplot_describe"
          run_describe(args)
        when "rbplot_spec_schema"
          {
            ok: true,
            data: {
              schema: Spec.schema,
              plot_types: Spec::PLOT_TYPES,
              themes: Spec::VALID_THEMES,
              colormaps: Spec::VALID_COLORMAPS
            }
          }
        when "rbplot_list_themes"
          themes = Theme::BUILT_IN.each_with_object({}) do |(k, t), h|
            h[k.to_s] = {
              figure_facecolor: t.figure_facecolor,
              axes_facecolor: t.axes_facecolor,
              title_color: t.title_color,
              text_color: t.text_color,
              title_contrast_ratio: Color.contrast_ratio(t.title_color, t.figure_facecolor).round(2),
              text_contrast_ratio: Color.contrast_ratio(t.text_color, t.figure_facecolor).round(2),
              wcag_aa: Color.wcag_aa?(t.text_color, t.figure_facecolor),
              palette: t.palette,
              cvd_safe_top4: Color.cvd_safe_palette?(t.palette.first(4), min_delta_e: 0.045)
            }
          end
          { ok: true, data: { themes: themes, colormaps: Spec::VALID_COLORMAPS } }
        else
          { ok: false, error: "Unknown tool #{name.inspect}. Available: #{DEFINITIONS.map { |d| d[:name] }.join(', ')}" }
        end
      rescue SpecError => e
        { ok: false, error: e.message, diagnostics: e.diagnostics }
      rescue Error, StandardError => e
        { ok: false, error: "#{e.class}: #{e.message}" }
      end

      def run_render(args)
        fig = Spec.from_spec(args["spec"])
        fixes = args.fetch("auto_fix", true) ? Critique.auto_fix!(fig)[:applied_fixes] : []
        package_figure_output(
          fig,
          format: (args["format"] || "svg").to_s,
          output_path: args["output_path"],
          include_audit: args.fetch("include_audit", true),
          include_description: args.fetch("include_description", true),
          extra: { applied_fixes: fixes }
        )
      end

      def run_auto_plot(args)
        fig = Auto.build(
          args["data"],
          x: args["x"],
          y: args["y"],
          hue: args["hue"],
          intent: (args["intent"] || "auto").to_sym,
          title: args["title"],
          subtitle: args["subtitle"],
          caption: args["caption"],
          theme: args["theme"]&.to_sym,
          polish: args.fetch("polish", true)
        )
        package_figure_output(
          fig,
          format: (args["format"] || "svg").to_s,
          output_path: args["output_path"],
          include_audit: true,
          include_description: true,
          extra: { rationale: fig.auto_rationale }
        )
      end

      def run_critique(args)
        fig = Spec.from_spec(args["spec"])
        if args["auto_fix"]
          res = Critique.auto_fix!(fig)
          {
            ok: true,
            data: {
              before: res[:before].to_h,
              after: res[:after].to_h,
              improved: res[:improved],
              applied_fixes: res[:applied_fixes],
              fixed_spec: Spec.export(fig)
            }
          }
        else
          report = Critique.audit(fig)
          { ok: true, data: report.to_h }
        end
      end

      def run_describe(args)
        fig = Spec.from_spec(args["spec"])
        { ok: true, data: Describe.summarize(fig).to_h }
      end

      def package_figure_output(fig, format:, output_path:, include_audit:, include_description:, extra: {})
        payload = { format: format, width: fig.width, height: fig.height }.merge(extra)
        image_base64 = nil

        case format
        when "svg"
          svg = fig.to_svg
          File.write(output_path, svg) if output_path
          payload[:svg] = output_path ? nil : svg
          payload[:bytes] = svg.bytesize
        when "png"
          png = fig.to_png
          File.binwrite(output_path, png) if output_path
          image_base64 = Base64.strict_encode64(png)
          payload[:png_bytes] = png.bytesize
          payload[:mime_type] = "image/png"
        when "pdf"
          pdf = fig.to_pdf
          File.binwrite(output_path, pdf) if output_path
          payload[:pdf_base64] = output_path ? nil : Base64.strict_encode64(pdf)
          payload[:bytes] = pdf.bytesize
        when "html"
          html = fig.to_interactive_html.to_s
          File.write(output_path, html) if output_path
          payload[:html] = output_path ? nil : html
          payload[:bytes] = html.bytesize
        when "terminal"
          txt = fig.to_terminal(color: false)
          File.write(output_path, txt) if output_path
          payload[:terminal] = txt
        when "scene_graph"
          sg = fig.scene_graph
          File.write(output_path, JSON.pretty_generate(sg)) if output_path
          payload[:scene_graph] = sg
        else
          raise InvalidStyleError, "Unsupported output format #{format.inspect}"
        end

        payload[:output_path] = output_path if output_path
        payload[:audit] = Critique.audit(fig).to_h if include_audit
        payload[:description] = Describe.summarize(fig).to_h if include_description

        { ok: true, data: payload.compact, image_base64: image_base64 }
      end

      def stringify_top(hash)
        hash.each_with_object({}) { |(k, v), h| h[k.to_s] = v }
      end
    end
  end
end
