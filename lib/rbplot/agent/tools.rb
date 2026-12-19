# frozen_string_literal: true

require "json"
require_relative "../color"
require_relative "../theme"
require_relative "spec"
require_relative "auto"
require_relative "critique"
require_relative "describe"
require_relative "patch"
require_relative "snapshot"
require_relative "critic"
require_relative "verify"
require_relative "recommend"

module Rbplot
  module Agent
    # Universal AI Agent Tool Definitions & Stateful Execution Dispatcher.
    # Powers both the built-in stateful MCP server (`rbplot mcp`) and native Ruby/Rails AI frameworks
    # via `Rbplot.tool_definitions(format: :mcp | :openai | :anthropic | :gemini)`.
    module Tools
      DEFINITIONS = [
        {
          name: "rbplot_render",
          description: "Render a publication-grade chart from a declarative Rbplot Chart Spec v1 into SVG, PNG (base64 image, supports HiDPI scale: 2), PDF, interactive HTML, or terminal Braille, returning a stateful `figure_id` for 50-token iterative edits via `rbplot_refine`, plus visual audit & statistical summary.",
          input_schema: {
            "type" => "object",
            "properties" => {
              "spec" => { "type" => "object", "description" => "Rbplot Chart Spec v1 object (call rbplot_spec_schema for full schema). Provide this or vega_lite." },
              "vega_lite" => { "type" => "object", "description" => "Alternatively, a Vega-Lite v5 spec with inline data.values." },
              "format" => { "type" => "string", "enum" => %w[svg png html pdf terminal scene_graph], "default" => "svg" },
              "scale" => { "type" => "number", "minimum" => 1, "maximum" => 4, "default" => 1, "description" => "HiDPI scale factor for PNG output (e.g. 2 for Retina)." },
              "output_path" => { "type" => "string", "description" => "Optional file path to save the rendered artifact to disk." },
              "auto_fix" => { "type" => "boolean", "default" => true, "description" => "Automatically repair visual collisions, baseline truncation, or density issues." },
              "annotate_insights" => { "type" => "boolean", "default" => false, "description" => "Automatically add editorial callouts on peaks, anomalies, and CUSUM changepoints." },
              "include_audit" => { "type" => "boolean", "default" => true },
              "include_description" => { "type" => "boolean", "default" => true }
            }
          }
        },
        {
          name: "rbplot_refine",
          description: "Surgically refine an existing session chart (`figure_id`) in ~50 tokens without re-sending data or the full spec. `ops` may be RFC 6902 JSON Patch operations on the chart's Chart Spec (e.g. [{op: 'replace', path: '/title', value: 'Revenue'}, {op: 'add', path: '/series/-', value: {type: 'line', y: [1,2]}}]), or named operations: `set_theme`, `set_title`, `set_subtitle`, `set_caption`, `set_labels`, `set_limits`, `set_formatters`, `set_direct_labels`, `resize`, `add_hline`, `add_vline`, `add_annotation`, `add_series`, `remove_series`, `highlight_series`, `annotate_insights`, and `auto_fix`.",
          input_schema: {
            "type" => "object",
            "required" => %w[figure_id ops],
            "properties" => {
              "figure_id" => { "type" => "string", "description" => "Session figure_id returned by rbplot_render or rbplot_auto_plot." },
              "ops" => {
                "type" => "array",
                "description" => "Ordered list of surgical patch operations (e.g. [{ op: 'set_theme', theme: 'dark' }, { op: 'highlight_series', label: 'Enterprise', color: '#2dd4bf' }]).",
                "items" => { "type" => "object" }
              },
              "format" => { "type" => "string", "enum" => %w[svg png html pdf terminal scene_graph], "default" => "png" },
              "scale" => { "type" => "number", "minimum" => 1, "maximum" => 4, "default" => 1 },
              "output_path" => { "type" => "string" },
              "auto_fix" => { "type" => "boolean", "default" => true }
            }
          }
        },
        {
          name: "rbplot_auto_plot",
          description: "Automatically profile raw JSON data (rows, columns, key-value map, 1D distribution, or 2D matrix), choose the statistically optimal chart type and WCAG AA Impeccable formatting, auto-fix visual issues, and render (returns stateful `figure_id`).",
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
              "scale" => { "type" => "number", "minimum" => 1, "maximum" => 4, "default" => 1 },
              "output_path" => { "type" => "string" },
              "polish" => { "type" => "boolean", "default" => true },
              "annotate_insights" => { "type" => "boolean", "default" => false }
            }
          }
        },
        {
          name: "rbplot_critique",
          description: "Run a zero-vision-token deterministic visual craft audit on a Chart Spec or session `figure_id` (checks 15 craft rules: text collisions, canvas overflow, WCAG 2.1 AA contrast, colorblind OKLab separability, truncated bar baselines, pie micro-slivers, dual-axis ambiguity, and overplotting).",
          input_schema: {
            "type" => "object",
            "properties" => {
              "spec" => { "type" => "object", "description" => "Rbplot Chart Spec v1 object." },
              "figure_id" => { "type" => "string", "description" => "Optional existing session figure_id instead of spec." },
              "auto_fix" => { "type" => "boolean", "default" => false, "description" => "If true, applies deterministic fixes and returns the updated spec alongside before/after scores." }
            }
          }
        },
        {
          name: "rbplot_describe",
          description: "Extract deterministic statistical insights (peaks, troughs, trends, percentage changes, correlations, outliers) and WCAG screen-reader alt-text from a Chart Spec or session `figure_id`.",
          input_schema: {
            "type" => "object",
            "properties" => {
              "spec" => { "type" => "object" },
              "figure_id" => { "type" => "string" }
            }
          }
        },
        {
          name: "rbplot_ask",
          description: "Answer a question about a chart from its data (peaks, lows, totals, averages, trends, a value at a point, change between points, comparisons). Returns text plus the evidence used, or says it cannot answer.",
          input_schema: {
            "type" => "object",
            "properties" => {
              "question" => { "type" => "string" },
              "spec" => { "type" => "object" },
              "figure_id" => { "type" => "string" }
            },
            "required" => ["question"]
          }
        },
        {
          name: "rbplot_app_charts",
          description: "List the named charts this application offers (registered with Rbplot.register_chart), with their parameters.",
          input_schema: { "type" => "object", "properties" => {} }
        },
        {
          name: "rbplot_app_chart",
          description: "Render one of the application's named charts with live data. Returns the SVG, its Chart Spec and a description.",
          input_schema: {
            "type" => "object",
            "properties" => {
              "name" => { "type" => "string" },
              "params" => { "type" => "object" }
            },
            "required" => ["name"]
          }
        },
        {
          name: "rbplot_diff",
          description: "Deterministically compare two session figures (`figure_a`, `figure_b`) or Chart Specs structurally via SceneGraph and optionally pixel-by-pixel via RGBA buffers.",
          input_schema: {
            "type" => "object",
            "properties" => {
              "figure_a" => { "type" => "string", "description" => "First session figure_id." },
              "figure_b" => { "type" => "string", "description" => "Second session figure_id." },
              "spec_a" => { "type" => "object", "description" => "First Chart Spec (if not using figure_a)." },
              "spec_b" => { "type" => "object", "description" => "Second Chart Spec (if not using figure_b)." },
              "pixel" => { "type" => "boolean", "default" => false }
            }
          }
        },
        {
          name: "rbplot_profile_data",
          description: "Profile a dataset before charting: each column's type (quantitative, temporal, nominal), cardinality, missing values and range, which columns look like the measure, dimension and time, and the intent they suggest.",
          input_schema: {
            "type" => "object",
            "required" => ["data"],
            "properties" => {
              "data" => { "description" => "Rows (array of objects), columns (object of arrays), a key => value object, or an array of numbers." }
            }
          }
        },
        {
          name: "rbplot_recommend_chart",
          description: "Rank chart types for the data and an analytical intent, with the reasons for each and why the others were rejected. Deterministic (no model call). Renders the best candidate and returns its figure_id.",
          input_schema: {
            "type" => "object",
            "required" => ["data"],
            "properties" => {
              "data" => { "description" => "Rows, columns, key => value object, or numbers." },
              "intent" => { "type" => "string", "enum" => Recommend::INTENTS.map(&:to_s), "default" => "auto" },
              "measure" => { "type" => "string" }, "dimension" => { "type" => "string" },
              "time" => { "type" => "string" }, "x" => { "type" => "string" },
              "format" => { "type" => "string", "enum" => %w[svg png none], "default" => "svg" }
            }
          }
        },
        {
          name: "rbplot_inspect_scene",
          description: "Read the exact geometry of a rendered chart instead of looking at a screenshot: plot areas with their data limits, and every drawn element and text with its bounding box in pixels, its series and whether it is clipped. Filter by kind, series_id, text substring or a pixel region.",
          input_schema: {
            "type" => "object",
            "properties" => {
              "figure_id" => { "type" => "string" }, "spec" => { "type" => "object" },
              "kind" => { "type" => "string", "description" => "Element kind, e.g. rect, polyline, marker, text." },
              "series_id" => { "type" => "string" }, "text" => { "type" => "string" },
              "region" => { "type" => "object", "description" => "{x, y, width, height} in pixels; returns what intersects it." },
              "limit" => { "type" => "integer", "default" => 200, "maximum" => 2000 }
            }
          }
        },
        {
          name: "rbplot_verify",
          description: "Verification manifest for a chart: data accounting (every value drawn, missing or outside the limits), scale monotonicity, bar lengths proportional to values from zero, stack totals, downsampling keeps extrema, geometry inside the canvas. Each property says whether it was checked exhaustively or is a heuristic.",
          input_schema: {
            "type" => "object",
            "properties" => { "figure_id" => { "type" => "string" }, "spec" => { "type" => "object" } }
          }
        },
        {
          name: "rbplot_lint",
          description: "Lint any chart, including Vega-Lite specs from other tools: perceptual, accessibility, layout, data-integrity, temporal, statistical, semantic (mixed units) and privacy (personal data in labels) checks, with suggested fixes and a corrected spec (stored as a new figure_id).",
          input_schema: {
            "type" => "object",
            "properties" => {
              "figure_id" => { "type" => "string" }, "spec" => { "type" => "object" },
              "vega_lite" => { "type" => "object" },
              "fix" => { "type" => "boolean", "default" => true }
            }
          }
        },
        {
          name: "rbplot_compare",
          description: "Compare alternative charts of the same data: lint score, verification result and data accounting for each, plus the JSON Patch from the first to each other one. Use it to choose between candidates.",
          input_schema: {
            "type" => "object",
            "properties" => {
              "figure_ids" => { "type" => "array", "items" => { "type" => "string" } },
              "specs" => { "type" => "array", "items" => { "type" => "object" } }
            }
          }
        },
        {
          name: "rbplot_history",
          description: "Version a session chart: commit (with message), log, undo, redo, checkout a revision, or diff against one (JSON Patch). Lets an agent roll back an edit instead of regenerating the chart.",
          input_schema: {
            "type" => "object",
            "required" => %w[figure_id action],
            "properties" => {
              "figure_id" => { "type" => "string" },
              "action" => { "type" => "string", "enum" => %w[commit log undo redo checkout diff] },
              "message" => { "type" => "string" },
              "ref" => { "type" => "string", "description" => "Revision id, index or HEAD~n (checkout, diff)." }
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
          description: "List all built-in Rbplot themes (including `:adaptive` dark/light CSS-variable theme) with verified WCAG 2.1 AA contrast ratios and colorblind-safety status.",
          input_schema: {
            "type" => "object",
            "properties" => {}
          }
        }
      ].freeze

      # In-memory session registry mapping `figure_id` ("fig_1", "fig_2", ...) -> `Rbplot::Figure`.
      class SessionStore
        def initialize(max_entries: 64)
          @figures = {}
          @counter = 0
          @max_entries = max_entries
        end

        def store(fig)
          @counter += 1
          id = "fig_#{@counter}"
          @figures.delete(@figures.keys.first) if @figures.size >= @max_entries
          @figures[id] = fig
          id
        end

        def fetch(id)
          @figures[id.to_s]
        end

        def replace(id, fig)
          @figures[id.to_s] = fig
        end

        def ids
          @figures.keys
        end
      end

      module_function

      UI_TOOLS = %w[rbplot_render rbplot_auto_plot rbplot_refine].freeze
      UI_RESOURCE_URI = "ui://rbplot/viewer"

      # Exports tool schemas in `:mcp`, `:openai`, `:anthropic`, or `:gemini` wire formats.
      def definitions(format: :mcp)
        case format.to_sym
        when :mcp
          DEFINITIONS.map do |d|
            entry = { "name" => d[:name], "description" => d[:description], "inputSchema" => d[:input_schema] }
            if UI_TOOLS.include?(d[:name])
              entry["_meta"] = {
                "ui" => {
                  "resourceUri" => UI_RESOURCE_URI,
                  "visibility" => %w[model app]
                },
                "ui/resourceUri" => UI_RESOURCE_URI
              }
            end
            entry
          end
        when :openai
          DEFINITIONS.map do |d|
            { "type" => "function", "function" => { "name" => d[:name], "description" => d[:description], "parameters" => d[:input_schema] } }
          end
        when :anthropic
          DEFINITIONS.map { |d| { "name" => d[:name], "description" => d[:description], "input_schema" => d[:input_schema] } }
        when :gemini
          DEFINITIONS.map { |d| { "name" => d[:name], "description" => d[:description], "parameters" => d[:input_schema] } }
        else
          raise InvalidStyleError, "Unknown tool format #{format.inspect}. Use :mcp, :openai, :anthropic, or :gemini."
        end
      end

      # Executes a named agent tool and returns a structured result Hash (`ok`, `data`, optional `image_base64`).
      def execute(name, raw_args = {}, session: nil)
        args = stringify_top(raw_args || {})
        store = session || default_session
        case name.to_s
        when "rbplot_render"
          run_render(args, store)
        when "rbplot_refine"
          run_refine(args, store)
        when "rbplot_auto_plot"
          run_auto_plot(args, store)
        when "rbplot_critique"
          run_critique(args, store)
        when "rbplot_describe"
          run_describe(args, store)
        when "rbplot_diff"
          run_diff(args, store)
        when "rbplot_ask"
          fig = resolve_target_figure(args, store)
          { ok: true, data: Ask.ask(fig, args["question"].to_s).to_h }
        when "rbplot_app_charts"
          { ok: true, data: { charts: Catalog.entries.map(&:to_h) } }
        when "rbplot_app_chart"
          fig = Catalog.render(args["name"].to_s, args["params"] || {})
          id = store.respond_to?(:store) ? store.store(fig) : nil
          { ok: true, data: { figure_id: id, svg: fig.to_svg, spec: fig.to_spec, description: Describe.summarize(fig).alt_text }.compact }
        when "rbplot_profile_data" then run_profile(args)
        when "rbplot_recommend_chart" then run_recommend(args, store)
        when "rbplot_inspect_scene" then run_inspect(args, store)
        when "rbplot_verify"
          { ok: true, data: Verify.check(resolve_target_figure(args, store)).to_h }
        when "rbplot_lint" then run_lint(args, store)
        when "rbplot_compare" then run_compare(args, store)
        when "rbplot_history" then run_history(args, store)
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
          themes = Theme::BUILTINS.each_with_object({}) do |(k, cfg), h|
            t = Theme.new(name: k, **cfg)
            h[k.to_s] = {
              figure_facecolor: t.figure_facecolor,
              axes_facecolor: t.axes_facecolor,
              title_color: t.title_color,
              text_color: t.text_color,
              adaptive_css_vars: t.adaptive?,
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

      def default_session
        @default_session ||= SessionStore.new
      end

      def run_render(args, store)
        fig = if args["vega_lite"]
                VegaLite.to_figure(args["vega_lite"])
              elsif args["spec"]
                Spec.from_spec(args["spec"])
              else
                return { ok: false, error: "Provide `spec` (Chart Spec v1) or `vega_lite`." }
              end
        Patch.annotate_insights!(fig) if args["annotate_insights"]
        fixes = args.fetch("auto_fix", true) ? Critique.auto_fix!(fig)[:applied_fixes] : []
        fid = store.store(fig)
        package_figure_output(
          fig,
          format: (args["format"] || "svg").to_s,
          scale: (args["scale"] || 1).to_f,
          output_path: args["output_path"],
          include_audit: args.fetch("include_audit", true),
          include_description: args.fetch("include_description", true),
          extra: { figure_id: fid, applied_fixes: fixes }
        )
      end

      def run_refine(args, store)
        fid = args["figure_id"].to_s
        fig = store.fetch(fid)
        unless fig
          return { ok: false, error: "Unknown figure_id #{fid.inspect}. Active figures: #{store.ids.join(', ')}" }
        end

        before_sg = Snapshot.capture_scene_graph(fig)
        ops = args["ops"] || []
        if JsonPatch.rfc6902?(ops)
          fig = Rbplot.patch(fig, ops)
          store.replace(fid, fig)
          patch_res = { applied: ops.map { |o| "#{o['op'] || o[:op]} #{o['path'] || o[:path]}" } }
        else
          patch_res = Patch.apply(fig, ops)
        end
        fixes = args.fetch("auto_fix", true) ? Critique.auto_fix!(fig)[:applied_fixes] : []
        after_sg = Snapshot.capture_scene_graph(fig)
        diff = Snapshot.diff(before_sg, after_sg)

        package_figure_output(
          fig,
          format: (args["format"] || "png").to_s,
          scale: (args["scale"] || 1).to_f,
          output_path: args["output_path"],
          include_audit: true,
          include_description: true,
          extra: {
            figure_id: fid,
            applied_ops: patch_res[:applied],
            applied_fixes: fixes,
            structural_changes: diff.changes
          }
        )
      end

      def run_auto_plot(args, store)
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
        Patch.annotate_insights!(fig) if args["annotate_insights"]
        fid = store.store(fig)
        package_figure_output(
          fig,
          format: (args["format"] || "svg").to_s,
          scale: (args["scale"] || 1).to_f,
          output_path: args["output_path"],
          include_audit: true,
          include_description: true,
          extra: { figure_id: fid, rationale: fig.auto_rationale }
        )
      end

      def run_critique(args, store)
        fig = resolve_target_figure(args, store)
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

      def run_describe(args, store)
        fig = resolve_target_figure(args, store)
        { ok: true, data: Describe.summarize(fig).to_h }
      end

      def run_diff(args, store)
        fig_a = args["figure_a"] ? store.fetch(args["figure_a"]) : Spec.from_spec(args["spec_a"])
        fig_b = args["figure_b"] ? store.fetch(args["figure_b"]) : Spec.from_spec(args["spec_b"])
        raise InvalidDataError, "Provide valid figure_a/figure_b or spec_a/spec_b" unless fig_a && fig_b

        res = Snapshot.diff(fig_a, fig_b, pixel: !!args["pixel"])
        { ok: true, data: res.to_h }
      end

      def run_profile(args)
        rows = Recommend.normalize_rows(args["data"])
        fields = Recommend.profile(rows)
        roles = Recommend.assign_roles(fields, measure: nil, dimension: nil, time: nil, x: nil)
        { ok: true, data: { rows: rows.length, fields: fields.map(&:to_h), roles: roles,
                            suggested_intent: Recommend.infer_intent(roles, fields) } }
      end

      def run_recommend(args, store)
        opts = { intent: args["intent"] || :auto }
        %w[measure dimension time x].each { |k| opts[k.to_sym] = args[k] if args[k] }
        rec = Recommend.recommend(args["data"], **opts)
        data = rec.to_h
        fig = rec.figure
        data[:figure_id] = store.store(fig) if store.respond_to?(:store)
        data[:spec] = fig.to_spec
        data[:svg] = fig.to_svg if (args["format"] || "svg") == "svg"
        result = { ok: true, data: data }
        result[:image_base64] = [fig.to_png].pack("m0") if args["format"] == "png"
        result
      end

      def run_inspect(args, store)
        fig = resolve_target_figure(args, store)
        sg = Backends::SceneGraphBackend.new(fig)
        fig.render_to(sg)
        items = sg.elements.map { |e| e.merge(kind: e[:kind].to_s) } +
                sg.texts.map { |t| t.merge(kind: "text") }
        items.select! { |e| e[:kind] == args["kind"] } if args["kind"]
        items.select! { |e| e[:series_id] == args["series_id"] } if args["series_id"]
        items.select! { |e| e[:text].to_s.include?(args["text"]) } if args["text"]
        if (r = args["region"])
          rx, ry, rw, rh = %w[x y width height].map { |k| r[k].to_f }
          items.select! do |e|
            b = e[:bbox]
            b && b[:x] < rx + rw && b[:x] + b[:width] > rx && b[:y] < ry + rh && b[:y] + b[:height] > ry
          end
        end
        limit = (args["limit"] || 200).to_i.clamp(1, 2000)
        { ok: true, data: { canvas: sg.canvas, plot_areas: sg.plot_areas, total: items.length,
                            truncated: items.length > limit, elements: items.first(limit) } }
      end

      def run_lint(args, store)
        input = if args["vega_lite"] then args["vega_lite"]
                elsif args["figure_id"] then resolve_target_figure(args, store)
                else args["spec"] || raise(InvalidDataError, "Provide figure_id, spec or vega_lite")
                end
        report = Critic.analyze(input, fix: args.fetch("fix", true))
        data = report.to_h
        if report.corrected_figure
          data[:corrected_spec] = report.corrected_spec
          data[:corrected_figure_id] = store.store(report.corrected_figure) if store.respond_to?(:store)
          data[:corrected_vega_lite] = report.corrected_vega_lite if report.source_format == :vega_lite
        end
        { ok: true, data: data }
      end

      def run_compare(args, store)
        figs = Array(args["figure_ids"]).map { |id| store.fetch(id) || raise(InvalidDataError, "Unknown figure_id #{id.inspect}") } +
               Array(args["specs"]).map { |sp| Spec.from_spec(sp) }
        raise InvalidDataError, "Provide at least two figure_ids or specs" if figs.length < 2

        base = Spec.export(figs.first)
        rows = figs.each_with_index.map do |fig, i|
          lint = Critic.analyze(fig, fix: false)
          manifest = Verify.check(fig)
          { index: i, score: lint.score, passed: lint.passed?, issues: lint.diagnostics.map(&:code),
            verification_passed: manifest.passed?, verification_failures: manifest.failures,
            data_accounting: manifest[:data_accounting].to_h,
            patch_from_first: i.zero? ? [] : History.diff_specs(base, Spec.export(fig)) }
        end
        best = rows.max_by { |r| [r[:verification_passed] ? 1 : 0, r[:score]] }
        { ok: true, data: { charts: rows, best_index: best[:index] } }
      end

      def run_history(args, store)
        fig = store.fetch(args["figure_id"]) || raise(InvalidDataError, "Unknown figure_id #{args["figure_id"].inspect}")
        data = case args["action"]
               when "commit" then { id: fig.commit(args["message"]) }
               when "log" then { log: fig.log }
               when "undo" then fig.undo && { spec: fig.to_spec, log: fig.log }
               when "redo" then fig.redo && { spec: fig.to_spec, log: fig.log }
               when "checkout" then fig.checkout(args["ref"]) && { spec: fig.to_spec, log: fig.log }
               when "diff" then { patch: fig.spec_diff(args["ref"] || "HEAD") }
               else raise InvalidDataError, "action must be commit, log, undo, redo, checkout or diff"
               end
        { ok: true, data: data }
      end

      def resolve_target_figure(args, store)
        if args["figure_id"]
          fig = store.fetch(args["figure_id"])
          raise InvalidDataError, "Unknown figure_id #{args['figure_id'].inspect}" unless fig

          fig
        else
          Spec.from_spec(args["spec"])
        end
      end

      # Files written for a tool call stay inside the working directory (or RBPLOT_MCP_OUTPUT_DIR):
      # tool arguments come from a model, which may be following instructions planted in data.
      def safe_output_path(path)
        return nil if path.nil? || path.to_s.empty?

        root = File.realpath(ENV.fetch("RBPLOT_MCP_OUTPUT_DIR", Dir.pwd))
        full = File.expand_path(path.to_s, root)
        parent = File.realpath(File.dirname(full)) rescue nil # rubocop:disable Style/RescueModifier
        unless parent && (parent == root || parent.start_with?("#{root}#{File::SEPARATOR}")) && !File.symlink?(full)
          raise InvalidDataError, "output_path must be inside #{root} (set RBPLOT_MCP_OUTPUT_DIR to choose another folder)"
        end

        full
      end

      def package_figure_output(fig, format:, output_path:, include_audit:, include_description:, scale: 1.0, extra: {})
        output_path = safe_output_path(output_path)
        payload = { format: format, width: fig.width, height: fig.height }.merge(extra)
        image_base64 = nil
        app_svg = nil

        case format
        when "svg"
          svg = fig.to_svg
          app_svg = svg
          File.write(output_path, svg) if output_path
          payload[:svg] = output_path ? nil : svg
          payload[:bytes] = svg.bytesize
        when "png"
          png = fig.to_png(scale: scale)
          app_svg = fig.to_svg
          File.binwrite(output_path, png) if output_path
          image_base64 = [png].pack("m0")
          payload[:png_bytes] = png.bytesize
          payload[:scale] = scale
          payload[:mime_type] = "image/png"
        when "pdf"
          pdf = fig.to_pdf
          app_svg = fig.to_svg
          File.binwrite(output_path, pdf) if output_path
          payload[:pdf_base64] = output_path ? nil : [pdf].pack("m0")
          payload[:bytes] = pdf.bytesize
        when "html"
          html = fig.to_interactive_html.to_s
          app_svg = fig.to_svg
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
        payload[:resolved_spec] = Spec.resolved_spec(fig)
        payload[:audit] = Critique.audit(fig).to_h if include_audit
        payload[:description] = Describe.summarize(fig).to_h if include_description

        { ok: true, data: payload.compact, image_base64: image_base64, app_svg: app_svg }
      end

      def stringify_top(hash)
        hash.each_with_object({}) { |(k, v), h| h[k.to_s] = v }
      end
    end
  end
end
