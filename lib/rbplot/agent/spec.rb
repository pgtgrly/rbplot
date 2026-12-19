# frozen_string_literal: true

require "json"
require "date"
require "time"
require_relative "../color"
require_relative "../errors"
require_relative "../grammar"
require_relative "../theme"
require_relative "critique"
require_relative "calls"

module Rbplot
  module Agent
    # Declarative Chart Spec v1 compiler, validator, JSON Schema generator, and round-trip exporter.
    # Supports both classic series/axes specs and explicit Channel-Based Grammar specs (`data` + `mark` + `encode`),
    # strict unknown-key rejection with "Did you mean...?" diagnostics, and `resolved_spec` default readback
    # (solving the 3 primary LLM DSL failure modes documented in arXiv:2610.01873).
    module Spec
      SPEC_VERSION = "rbplot.spec.v1"

      PLOT_TYPES = %w[
        line area step scatter bar barh grouped_bar stacked_bar
        hist boxplot violin kde ecdf candlestick errorbar
        heatmap contour contourf hexbin quiver streamplot ridgeline
        stem regplot pie waterfall calendar_heatmap funnel
        sankey treemap cohort_heatmap bullet fan_chart confusion_matrix roc_curve pr_curve
        plot3d scatter3d surface3d wireframe3d
      ].freeze

      VALID_THEMES = (%w[impeccable rails dark matplotlib publication minimal adaptive] + Theme::DESIGN_STYLES.keys.map(&:to_s)).freeze
      VALID_SCALES = %w[linear log symlog datetime].freeze
      VALID_FORMATTERS = NumberFormat::STYLES.map(&:to_s).freeze
      VALID_PROJECTIONS = %w[rectilinear polar 3d].freeze
      VALID_COLORMAPS = Color::COLORMAPS.keys.map(&:to_s).freeze
      VALID_MARKS = Grammar::SUPPORTED_MARKS.map(&:to_s).freeze
      VALID_AGGS = Grammar::SUPPORTED_AGGS.map(&:to_s).freeze
      VALID_SORTS = %w[calendar natural ascending descending none].freeze

      ALLOWED_AXES_KEYS = %i[
        row col rowspan colspan projection title subtitle caption
        xlabel ylabel zlabel xscale yscale xformatter yformatter
        xlim ylim zlim xtick_rotation direct_labels minor_ticks grid
        aspect view_init legend colorbar series hlines vlines hspans vspans annotations
        twinx twiny xticks yticks insets bounds fiscal_year_start fiscal_year_label
      ].freeze

      ALLOWED_TOP_KEYS = (ALLOWED_AXES_KEYS + %i[
        schema width height figsize theme facecolor responsive suptitle
        nrows ncols wspace hspace sharex sharey auto_fix axes
        data mark mark_opts encode
      ]).uniq.freeze

      ALLOWED_SERIES_KEYS = %i[
        type x y y2 z values data x_field y_field hue_field
        label labels categories color cmap linewidth linestyle marker alpha
        smooth step where downsample gradient s size c point_labels repel label_size
        width bottom height left show_values bins density cumulative fill rug complementary
        open high low close yerr xerr xticklabels yticklabels annotate colorbar
        levels gridsize u v overlap order ci show_r2 donut total_label show_conversion
        flows period_prefix metrics target_color p50 p10 p25 p75 p90 p99 bands
        matrix normalize y_true y_score
      ].freeze

      ALLOWED_ENCODE_KEYS = %i[
        x y color hue size label facet col_wrap sort aggregate xformatter yformatter direct_labels
      ].freeze

      ISO_DATE_RE = /\A\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?\z/.freeze

      module_function

      # Compiles a JSON string or Ruby Hash into a full `Rbplot::Figure`.
      def from_spec(input, validate: true, allow_files: false)
        raw = parse_input(input)
        spec = deep_symbolize(raw)
        if (map_type = Extensions.map_type_in(spec))
          Extensions.require!(:maps, map_type)
        end
        if validate
          diags = validate_spec(spec)
          unless diags.empty?
            summary = diags.map { |d| "#{d[:path]}: #{d[:message]}#{d[:suggestion] ? " (#{d[:suggestion]})" : ''}" }.join("; ")
            raise SpecError.new("Invalid Rbplot spec: #{summary}", diagnostics: diags)
          end
        end

        allow_files ? build_figure(spec) : Extensions.restrict_map_sources { build_figure(spec) }
      rescue *MALFORMED => e
        raise SpecError.new("Invalid Rbplot spec: could not build the chart (#{e.class}: #{e.message.to_s[0, 160]})",
                            diagnostics: [{ path: "$", message: e.message.to_s[0, 160], suggestion: "Check value types against the schema" }])
      end

      # Series fields that hold one value per point (matrices such as z live elsewhere).
      SCALAR_ARRAY_KEYS = %i[x y y2 yerr xerr s size c open high low close labels categories].freeze

      # Counts and sizes a spec may ask for: generous for real charts, but a model (or an
      # attacker) asking for 1e308 forecast steps or bins gets a diagnostic, not a hung process.
      SERIES_LIMITS = {
        bins: 1..10_000, gridsize: 1..2_000, levels: 1..500, iterations: 0..20_000, n_boot: 0..20_000,
        horizon: 1..10_000, season: 1..10_000, window: 1..1_000_000, order: 0..10, overlap: 0..20,
        density: 0..20, width: 0..1_000_000, linewidth: 0..200, s: 0..10_000, size: 0..10_000, markersize: 0..500,
        capsize: 0..200, node_width: 0..2_000, node_pad: 0..2_000, gap: 0..2_000, spread: 0..50, per: 1e-300..1e300
      }.freeze

      # Bounds that keep layout arithmetic finite (a spec could otherwise ask for a 1e308 gap).
      NUMERIC_LIMITS = { width: 100..8192, height: 80..8192, wspace: 0..2, hspace: 0..2, nrows: 1..24, ncols: 1..24 }.freeze

      # Errors that mean the input was malformed rather than that rbplot failed: a spec that
      # validates but carries, say, a string where numbers belong surfaces as a SpecError.
      MALFORMED = [NoMethodError, TypeError, ArgumentError, EncodingError, FloatDomainError, ZeroDivisionError,
                   RangeError, KeyError, IndexError, Math::DomainError].freeze

      # Validates a spec Hash/JSON and returns an Array of structured diagnostic hashes (`[]` when valid).
      def validate(input)
        raw = parse_input(input)
        validate_spec(deep_symbolize(raw))
      rescue SpecError => e
        e.diagnostics
      end

      # Exports any `Rbplot::Figure` (declarative or imperative) into a serializable Spec v1 Hash.
      def export(figure)
        spec = {
          schema: SPEC_VERSION,
          width: figure.width,
          height: figure.height,
          theme: figure.theme.name.to_s
        }
        spec[:title] = figure.suptitle if figure.suptitle && !figure.suptitle.empty?
        spec[:subtitle] = figure.fig_subtitle if figure.fig_subtitle && !figure.fig_subtitle.empty?
        spec[:caption] = figure.caption if figure.caption && !figure.caption.empty?

        axes_list = figure.subplots_list
        axes_specs = axes_list.map { |ax| export_axes(ax) }
        figure_text = %i[title subtitle caption].any? { |k| spec.key?(k) }
        if axes_specs.length == 1 && !figure_text
          spec.merge!(axes_specs.first)
        else
          gridspec = axes_list.first&.subplot_spec&.gridspec
          if gridspec
            spec[:nrows] = gridspec.nrows
            spec[:ncols] = gridspec.ncols
            spec[:wspace] = gridspec.wspace
            spec[:hspace] = gridspec.hspace
            axes_list.each_with_index do |ax, i|
              ss = ax.subplot_spec
              axes_specs[i] = { row: ss.row_range.begin, col: ss.col_range.begin }
                              .merge(ss.row_range.size > 1 ? { rowspan: ss.row_range.size } : {})
                              .merge(ss.col_range.size > 1 ? { colspan: ss.col_range.size } : {})
                              .merge(axes_specs[i])
            end
          end
          if (share = figure.share_config)
            spec[:sharex] = Calls.json_value(share[:sharex]) if share[:sharex]
            spec[:sharey] = Calls.json_value(share[:sharey]) if share[:sharey]
          end
          spec[:axes] = axes_specs
        end
        spec
      end

      # Returns the complete resolved configuration (all implicit defaults materialized: theme, computed
      # xlim/ylim, scales, formatters, direct_labels, and resolved series colors/types) so agents never
      # suffer from silent renderer defaults (arXiv:2610.01873).
      def resolved_spec(figure)
        axes_resolved = figure.subplots_list.map do |ax|
          xlim = ax.xlim || ax.compute_limits(:x)
          ylim = ax.ylim || ax.compute_limits(:y)
          {
            title: ax.title,
            subtitle: ax.subtitle,
            xlabel: ax.xlabel,
            ylabel: ax.ylabel,
            projection: ax.projection.to_s,
            xlim: xlim&.map { |v| v.to_f.round(4) },
            ylim: ylim&.map { |v| v.to_f.round(4) },
            xscale: ax.xscale.class.name.split("::").last.downcase,
            yscale: ax.yscale.class.name.split("::").last.downcase,
            xformatter: ax.xformatter&.to_s || "auto",
            yformatter: ax.yformatter&.to_s || "auto",
            direct_labels: !!ax.direct_labels,
            xtick_rotation: ax.xtick_rotation.to_f.round(1),
            grid: ax.grid_enabled?,
            series: ax.series.map do |s|
              {
                type: s.class.name.split("::").last.downcase.sub(/series\z/, ""),
                label: s.label,
                color: s.respond_to?(:color) ? s.color : nil,
                points: s.respond_to?(:y) && s.y.respond_to?(:length) ? s.y.length : (s.respond_to?(:values) && s.values.respond_to?(:length) ? s.values.length : nil)
              }.compact
            end
          }.compact
        end

        {
          schema: SPEC_VERSION,
          theme: figure.theme.name.to_s,
          adaptive_css_vars: figure.theme.adaptive?,
          width: figure.width,
          height: figure.height,
          suptitle: figure.suptitle,
          axes: axes_resolved
        }.compact
      end

      # JSON Schema (Draft 2020-12) for Chart Spec v1 — ready for MCP, OpenAI, Anthropic, and Gemini tool schemas.
      def schema
        {
          "$schema" => "https://json-schema.org/draft/2020-12/schema",
          "$id" => "https://pranavgarg.in/rbplot/schemas/spec.v1.json",
          "title" => "Rbplot Chart Specification v1",
          "description" => "Declarative chart specification for Rbplot (supports classic series/axes specs AND explicit channel-based Grammar specs with data/mark/encode, 43+ plot types, WCAG AA themes, and strict unknown-key diagnostics).",
          "type" => "object",
          "additionalProperties" => false,
          "properties" => {
            "schema" => { "type" => "string", "const" => SPEC_VERSION },
            "width" => { "type" => "integer", "minimum" => 120, "maximum" => 4096, "default" => 720 },
            "height" => { "type" => "integer", "minimum" => 80, "maximum" => 4096, "default" => 450 },
            "theme" => { "type" => "string", "enum" => VALID_THEMES, "default" => "impeccable" },
            "title" => { "type" => "string", "description" => "Main chart or figure takeaway title." },
            "subtitle" => { "type" => "string", "description" => "Supporting context or metric summary." },
            "caption" => { "type" => "string", "description" => "Source attribution or methodology note." },
            "projection" => { "type" => "string", "enum" => VALID_PROJECTIONS, "default" => "rectilinear" },
            "nrows" => { "type" => "integer", "minimum" => 1, "maximum" => 8, "default" => 1 },
            "ncols" => { "type" => "integer", "minimum" => 1, "maximum" => 8, "default" => 1 },
            "sharex" => { "type" => "boolean", "default" => false },
            "sharey" => { "type" => "boolean", "default" => false },
            "auto_fix" => { "type" => "boolean", "default" => false, "description" => "Run deterministic visual critique and calibrated auto-fix before returning." },
            "data" => { "type" => %w[array object], "description" => "Tidy tabular dataset for Channel-Based Grammar mode (use with `mark` and `encode`)." },
            "mark" => { "type" => "string", "enum" => VALID_MARKS, "description" => "Visual mark for Channel-Based Grammar mode." },
            "mark_opts" => { "type" => "object", "description" => "Optional mark styling kwargs for Grammar mode (e.g. smooth, show_values, donut)." },
            "encode" => {
              "type" => "object",
              "description" => "Channel mappings for Grammar mode (x, y, color, size, label, facet, sort, aggregate, formatters).",
              "additionalProperties" => false,
              "properties" => {
                "x" => { "type" => "string" },
                "y" => { "type" => "string" },
                "color" => { "type" => "string" },
                "hue" => { "type" => "string" },
                "size" => { "type" => "string" },
                "label" => { "type" => "string", "description" => "Column for scatter point labels (auto-placed via ggrepel 2D force repulsion)." },
                "facet" => { "type" => "string" },
                "col_wrap" => { "type" => "integer", "minimum" => 1, "maximum" => 6 },
                "sort" => { "type" => "string", "enum" => VALID_SORTS, "default" => "calendar" },
                "aggregate" => { "type" => "string", "enum" => VALID_AGGS },
                "xformatter" => { "type" => "string", "enum" => VALID_FORMATTERS },
                "yformatter" => { "type" => "string", "enum" => VALID_FORMATTERS },
                "direct_labels" => { "type" => "boolean" }
              }
            },
            "xlabel" => { "type" => "string" },
            "ylabel" => { "type" => "string" },
            "zlabel" => { "type" => "string" },
            "xscale" => { "type" => "string", "enum" => VALID_SCALES },
            "yscale" => { "type" => "string", "enum" => VALID_SCALES },
            "xformatter" => { "type" => "string", "enum" => VALID_FORMATTERS },
            "yformatter" => { "type" => "string", "enum" => VALID_FORMATTERS },
            "xlim" => { "type" => "array", "items" => { "type" => "number" }, "minItems" => 2, "maxItems" => 2 },
            "ylim" => { "type" => "array", "items" => { "type" => "number" }, "minItems" => 2, "maxItems" => 2 },
            "xtick_rotation" => { "type" => "number", "minimum" => -90, "maximum" => 90 },
            "direct_labels" => { "type" => "boolean" },
            "grid" => { "type" => "boolean" },
            "legend" => { "type" => %w[boolean string object] },
            "aspect" => { "type" => %w[string number], "description" => "\"equal\" for maps and geometry, or a y/x ratio." },
            "xticks" => { "type" => "object", "description" => "Explicit tick positions and optional labels.", "properties" => { "values" => { "type" => "array" }, "labels" => { "type" => "array", "items" => { "type" => "string" } } }, "required" => ["values"] },
            "yticks" => { "type" => "object", "description" => "Explicit tick positions and optional labels.", "properties" => { "values" => { "type" => "array" }, "labels" => { "type" => "array", "items" => { "type" => "string" } } }, "required" => ["values"] },
            "fiscal_year_start" => { "type" => "integer", "minimum" => 1, "maximum" => 12, "description" => "First month of the fiscal year for date axes (4 = April)." },
            "fiscal_year_label" => { "type" => "string", "enum" => %w[end start], "description" => "Name fiscal years by the calendar year they end (FY26) or start in." },
            "insets" => {
              "type" => "array",
              "description" => "Inset axes: bounds [x, y, width, height] as fractions of the parent, plus any axes keys.",
              "items" => { "type" => "object", "properties" => { "bounds" => { "type" => "array", "items" => { "type" => "number" }, "minItems" => 4, "maxItems" => 4 } }, "required" => ["bounds"] }
            },
            "series" => {
              "type" => "array",
              "description" => "Series list for single-panel figures.",
              "items" => series_item_schema
            },
            "axes" => {
              "type" => "array",
              "description" => "Panel specifications for multi-subplot GridSpec layouts.",
              "items" => {
                "type" => "object",
                "properties" => {
                  "row" => { "type" => "integer", "minimum" => 0 },
                  "col" => { "type" => "integer", "minimum" => 0 },
                  "rowspan" => { "type" => "integer", "minimum" => 1 },
                  "colspan" => { "type" => "integer", "minimum" => 1 },
                  "projection" => { "type" => "string", "enum" => VALID_PROJECTIONS },
                  "title" => { "type" => "string" },
                  "subtitle" => { "type" => "string" },
                  "xlabel" => { "type" => "string" },
                  "ylabel" => { "type" => "string" },
                  "xscale" => { "type" => "string", "enum" => VALID_SCALES },
                  "yscale" => { "type" => "string", "enum" => VALID_SCALES },
                  "xformatter" => { "type" => "string", "enum" => VALID_FORMATTERS },
                  "yformatter" => { "type" => "string", "enum" => VALID_FORMATTERS },
                  "direct_labels" => { "type" => "boolean" },
                  "series" => { "type" => "array", "items" => series_item_schema }
                },
                "required" => ["series"]
              }
            },
            "hlines" => { "type" => "array", "items" => { "type" => "object" } },
            "vlines" => { "type" => "array", "items" => { "type" => "object" } },
            "annotations" => { "type" => "array", "items" => { "type" => "object" } }
          }
        }
      end

      def series_item_schema
        {
          "type" => "object",
          "required" => ["type"],
          "properties" => {
            "type" => {
              "type" => "string", "enum" => all_types,
              "description" => "Plot type. Every type also accepts the keyword options of the matching Ruby " \
                               "Axes method (e.g. `line` -> Axes#plot), so any Ruby chart round-trips via fig.to_spec."
            },
            "x" => { "type" => "array", "description" => "X values (numbers, category labels, or ISO-8601 date strings)." },
            "y" => { "type" => "array", "description" => "Y numeric values." },
            "z" => { "type" => "array", "description" => "Z values or 2D matrix for heatmap/contour/surface3d." },
            "values" => { "type" => %w[array object], "description" => "1D array or {category: value} mapping for bar/pie/hist/kde/waterfall/funnel/calendar_heatmap." },
            "data" => { "type" => %w[array object], "description" => "Tidy array of row objects or columnar hash (use with x_field/y_field/hue_field)." },
            "x_field" => { "type" => "string" },
            "y_field" => { "type" => "string" },
            "hue_field" => { "type" => "string" },
            "label" => { "type" => "string" },
            "color" => { "type" => "string" },
            "cmap" => { "type" => "string", "enum" => VALID_COLORMAPS },
            "linewidth" => { "type" => "number" },
            "linestyle" => { "type" => "string" },
            "marker" => { "type" => "string" },
            "alpha" => { "type" => "number", "minimum" => 0.0, "maximum" => 1.0 },
            "smooth" => { "type" => "boolean" },
            "show_values" => { "type" => "boolean" },
            "annotate" => { "type" => "boolean" },
            "point_labels" => { "type" => "array", "items" => { "type" => "string" }, "description" => "Point text labels for scatter (auto-repelled via 2D ggrepel physics)." },
            "repel" => { "type" => "boolean", "default" => true },
            "donut" => { "type" => "number", "minimum" => 0.0, "maximum" => 0.9 }
          }
        }
      end

      # --- Validation with Strict Unknown-Key Rejection & DidYouMean Suggestions ---

      def validate_spec(spec)
        diags = []
        unless spec.is_a?(Hash)
          return [{ path: "$", message: "Spec must be a JSON object / Hash", suggestion: nil }]
        end

        check_unknown_keys(spec, ALLOWED_TOP_KEYS, "$", diags)

        if spec[:theme] && !VALID_THEMES.include?(spec[:theme].to_s)
          diags << enum_diag("$.theme", spec[:theme], VALID_THEMES)
        end

        if spec[:projection] && !VALID_PROJECTIONS.include?(spec[:projection].to_s)
          diags << enum_diag("$.projection", spec[:projection], VALID_PROJECTIONS)
        end

        if spec[:width] && (!spec[:width].is_a?(Numeric) || spec[:width] < 100)
          diags << { path: "$.width", message: "width must be a number >= 100", suggestion: "Use e.g. 720" }
        end

        if spec[:height] && (!spec[:height].is_a?(Numeric) || spec[:height] < 80)
          diags << { path: "$.height", message: "height must be a number >= 80", suggestion: "Use e.g. 450" }
        end

        NUMERIC_LIMITS.each do |key, range|
          next unless spec.key?(key) && !spec[key].nil?

          v = spec[key]
          next if v.is_a?(Numeric) && v.finite? && range.cover?(v)

          diags << { path: "$.#{key}", message: "#{key} must be a number from #{range.min} to #{range.max}", suggestion: nil }
        end
        if spec.key?(:figsize) && !(spec[:figsize].is_a?(Array) && spec[:figsize].length == 2 &&
                                     spec[:figsize].all? { |v| v.is_a?(Numeric) && v.finite? && v.between?(1, 80) })
          diags << { path: "$.figsize", message: "figsize must be [width, height] in inches, each 1 to 80", suggestion: "Use e.g. [8, 5]" }
        end

        if spec[:data] && (spec[:mark] || spec[:encode])
          validate_grammar_spec(spec, diags)
        elsif spec[:axes].is_a?(Array)
          diags << { path: "$.axes", message: "axes array cannot be empty", suggestion: "Provide at least one panel" } if spec[:axes].empty?
          spec[:axes].each_with_index { |ax_spec, i| validate_axes_spec(ax_spec, "$.axes[#{i}]", diags) }
        elsif spec[:series].is_a?(Array)
          validate_axes_spec(spec, "$", diags)
        else
          diags << {
            path: "$",
            message: "Spec must define `series` (single panel), `axes` (multi-panel), or `data` + `mark` + `encode` (Channel Grammar).",
            suggestion: "Add `series: [{ type: 'line', x: [...], y: [...] }]` or `data: [...], mark: 'bar', encode: { x: 'day', y: 'sales' }`"
          }
        end

        diags
      end

      def validate_grammar_spec(spec, diags)
        mark = spec[:mark]&.to_s
        if mark.nil? || mark.empty?
          diags << { path: "$.mark", message: "Missing required `mark` for Grammar spec", suggestion: "Choose one of: #{VALID_MARKS.join(', ')}" }
        elsif !VALID_MARKS.include?(mark)
          diags << enum_diag("$.mark", mark, VALID_MARKS)
        end

        enc = spec[:encode]
        unless enc.is_a?(Hash) && !enc.empty?
          diags << { path: "$.encode", message: "Grammar spec requires a non-empty `encode` channel map", suggestion: "Use e.g. { x: 'day', y: 'revenue' }" }
          return
        end

        check_unknown_keys(enc, ALLOWED_ENCODE_KEYS, "$.encode", diags)
        diags << enum_diag("$.encode.sort", enc[:sort], VALID_SORTS) if enc[:sort] && !VALID_SORTS.include?(enc[:sort].to_s)
        diags << enum_diag("$.encode.aggregate", enc[:aggregate], VALID_AGGS) if enc[:aggregate] && !VALID_AGGS.include?(enc[:aggregate].to_s)
        %i[xformatter yformatter].each do |k|
          diags << enum_diag("$.encode.#{k}", enc[k], VALID_FORMATTERS) if enc[k] && !VALID_FORMATTERS.include?(enc[k].to_s)
        end
      end

      def validate_axes_spec(ax, path, diags)
        unless ax.is_a?(Hash)
          diags << { path: path, message: "Axes spec must be an object", suggestion: nil }
          return
        end

        check_unknown_keys(ax, ALLOWED_AXES_KEYS, path, diags) unless path == "$"
        %i[title subtitle caption xlabel ylabel zlabel].each do |k|
          next unless ax.key?(k) && !ax[k].nil? && !ax[k].is_a?(String)

          diags << { path: "#{path}.#{k}", message: "#{k} must be a string", suggestion: nil }
        end
        if ax.key?(:aspect) && !(ax[:aspect].is_a?(Numeric) || %w[equal auto].include?(ax[:aspect].to_s))
          diags << { path: "#{path}.aspect", message: "aspect must be \"equal\", \"auto\" or a number", suggestion: "Use \"equal\" for maps" }
        end

        %i[xscale yscale].each do |k|
          diags << enum_diag("#{path}.#{k}", ax[k], VALID_SCALES) if ax[k] && !VALID_SCALES.include?(ax[k].to_s)
        end
        %i[xformatter yformatter].each do |k|
          diags << enum_diag("#{path}.#{k}", ax[k], VALID_FORMATTERS) if ax[k] && !VALID_FORMATTERS.include?(ax[k].to_s)
        end
        if ax[:projection] && !VALID_PROJECTIONS.include?(ax[:projection].to_s)
          diags << enum_diag("#{path}.projection", ax[:projection], VALID_PROJECTIONS)
        end

        %i[twinx twiny].each { |k| validate_axes_spec(ax[k], "#{path}.#{k}", diags) if ax[k].is_a?(Hash) }
        Array(ax[:insets]).each_with_index do |ins, i|
          validate_axes_spec(ins, "#{path}.insets[#{i}]", diags) if ins.is_a?(Hash)
        end

        series = ax[:series]
        unless series.is_a?(Array) && !series.empty?
          diags << { path: "#{path}.series", message: "series must be a non-empty array", suggestion: "Add at least one series object" }
          return
        end

        series.each_with_index do |s, idx|
          sp = "#{path}.series[#{idx}]"
          if s.is_a?(Hash)
            SERIES_LIMITS.each do |k, range|
              v = s[k]
              next unless v.is_a?(Numeric) && !(v.finite? && range.cover?(v))

              diags << { path: "#{sp}.#{k}", message: "#{k} must be between #{range.min} and #{range.max}", suggestion: nil }
            end
            if s.key?(:where) && !%w[pre post mid].include?(s[:where].to_s)
              diags << enum_diag("#{sp}.where", s[:where], %w[pre post mid])
            end
            SCALAR_ARRAY_KEYS.each do |k|
              v = s[k]
              next unless v.is_a?(Array) && !v.all? { |e| e.nil? || e.is_a?(Numeric) || e.is_a?(String) || e == true || e == false }

              diags << { path: "#{sp}.#{k}", message: "#{k} must be a list of numbers, strings or nulls", suggestion: nil }
            end
          end
          unless s.is_a?(Hash)
            diags << { path: sp, message: "Series item must be an object", suggestion: nil }
            next
          end

          t = s[:type]&.to_s
          if Extensions.map_method?(t) && !Extensions.available?(:maps)
            diags << { path: "#{sp}.type", message: MissingExtensionError.new(t, Extensions::GEMS[:maps][:gem]).message,
                       suggestion: "Install rbplot-maps, or choose a chart type that is not a map" }
            next
          end
          check_unknown_keys(s, (ALLOWED_SERIES_KEYS + Calls.allowed_keys(t) + [:fmt]).uniq, sp, diags)

          if t.nil? || t.empty?
            diags << { path: "#{sp}.type", message: "Missing required `type`", suggestion: "Choose one of: #{PLOT_TYPES.first(10).join(', ')}, ..." }
          elsif !all_types.include?(t)
            diags << enum_diag("#{sp}.type", t, all_types)
          end

          if s[:cmap] && !VALID_COLORMAPS.include?(s[:cmap].to_s)
            diags << enum_diag("#{sp}.cmap", s[:cmap], VALID_COLORMAPS)
          end

          # A colour, or one per point/bar (bar, barh and scatter take lists).
          if s[:color] && !(s[:color].is_a?(Array) ? s[:color].all? { |c| Color.valid?(c) } : Color.valid?(s[:color]))
            diags << { path: "#{sp}.color", message: "Invalid color #{s[:color].inspect}", suggestion: "Use hex like '#0f766e' or a named color" }
          end
        end
      end

      # Legacy spec types plus every type the Ruby plotting API can record.
      def all_types
        (PLOT_TYPES + Calls::METHODS.keys).uniq
      end

      def check_unknown_keys(hash, allowed, path, diags)
        allowed_strs = allowed.map(&:to_s)
        hash.each_key do |k|
          next if allowed.include?(k.to_sym)

          best = closest_match(k.to_s, allowed_strs)
          sugg = best ? "Did you mean #{best.inspect}?" : "Remove unknown key #{k.to_s.inspect}"
          diags << { path: "#{path}.#{k}", message: "Unknown property #{k.to_s.inspect}", suggestion: sugg }
        end
      end

      # --- Compilation into Rbplot::Figure ---

      def build_figure(spec)
        if spec[:data] && spec[:mark] && spec[:encode]
          g = Grammar.new(
            normalize_tidy_rows(spec[:data]),
            title: spec[:title] || spec[:suptitle],
            subtitle: spec[:subtitle],
            caption: spec[:caption],
            theme: spec[:theme]&.to_sym,
            width: spec[:width] || 760,
            height: spec[:height] || 440
          )
          mark_opts = spec[:mark_opts].is_a?(Hash) ? spec[:mark_opts] : {}
          g.mark(spec[:mark].to_sym, **mark_opts)
          enc = spec[:encode].transform_values { |v| v.is_a?(String) ? v : v }
          enc[:sort] = enc[:sort].to_sym if enc[:sort]
          enc[:aggregate] = enc[:aggregate].to_sym if enc[:aggregate]
          enc[:xformatter] = enc[:xformatter].to_sym if enc[:xformatter]
          enc[:yformatter] = enc[:yformatter].to_sym if enc[:yformatter]
          g.encode(**enc)
          fig = g.to_figure
          ax = fig.axes.first
          if ax
            ax.xlabel = spec[:xlabel] if spec[:xlabel]
            ax.ylabel = spec[:ylabel] if spec[:ylabel]
            ax.xformatter = spec[:xformatter].to_sym if spec[:xformatter]
            ax.yformatter = spec[:yformatter].to_sym if spec[:yformatter]
            ax.direct_labels = true if spec[:direct_labels]
          end
          Critique.auto_fix!(fig) if spec[:auto_fix]
          return fig
        end

        fig_opts = {
          width: spec[:width],
          height: spec[:height],
          figsize: spec[:figsize],
          theme: spec[:theme]&.to_sym,
          facecolor: spec[:facecolor],
          responsive: spec.key?(:responsive) ? spec[:responsive] : true
        }

        if spec[:axes].is_a?(Array)
          fig_opts[:title] = spec[:title] || spec[:suptitle]
          fig_opts[:subtitle] = spec[:subtitle]
          fig_opts[:caption] = spec[:caption]
          fig = Figure.new(**fig_opts)

          nrows = spec[:nrows] || ((spec[:axes].filter_map { |a| a[:row] }.max || 0) + 1)
          ncols = spec[:ncols] || ((spec[:axes].filter_map { |a| a[:col] }.max || 0) + 1)
          if nrows == 1 && ncols == 1 && spec[:axes].length > 1
            ncols = [spec[:axes].length, 2].min
            nrows = (spec[:axes].length.to_f / ncols).ceil
          end

          gs = fig.add_gridspec(nrows, ncols, **compact_opts(wspace: spec[:wspace], hspace: spec[:hspace]))
          grid = Array.new(nrows) { Array.new(ncols) }

          spec[:axes].each_with_index do |ax_spec, idx|
            r = ax_spec[:row] || (idx / ncols)
            c = ax_spec[:col] || (idx % ncols)
            rs = ax_spec[:rowspan] || 1
            cs = ax_spec[:colspan] || 1
            row_sel = rs > 1 ? (r...(r + rs)) : r
            col_sel = cs > 1 ? (c...(c + cs)) : c
            proj = (ax_spec[:projection] || spec[:projection] || :rectilinear).to_sym
            ax = fig.add_subplot(gs[row_sel, col_sel], projection: proj)
            grid[r][c] = ax if r < nrows && c < ncols
            populate_axes(ax, ax_spec)
          end

          if (spec[:sharex] || spec[:sharey]) && grid.flatten.none?(&:nil?)
            fig.configure_shared_axes!(grid, sharex: spec[:sharex], sharey: spec[:sharey])
          end
        else
          proj = (spec[:projection] || :rectilinear).to_sym
          fig, ax = Figure.subplots(1, 1, projection: proj, **fig_opts)
          ax.title = spec[:title] if spec[:title]
          ax.subtitle = spec[:subtitle] if spec[:subtitle]
          ax.caption = spec[:caption] if spec[:caption]
          fig.suptitle(spec[:suptitle]) if spec[:suptitle]
          populate_axes(ax, spec)
        end

        Critique.auto_fix!(fig) if spec[:auto_fix]
        fig
      end

      def populate_axes(ax, spec)
        ax.title = spec[:title] if spec[:title] && ax.title.nil?
        ax.subtitle = spec[:subtitle] if spec[:subtitle] && ax.subtitle.nil?
        ax.caption = spec[:caption] if spec[:caption] && ax.caption.nil?
        ax.xlabel = spec[:xlabel] if spec[:xlabel]
        ax.ylabel = spec[:ylabel] if spec[:ylabel]
        ax.zlabel = spec[:zlabel] if spec[:zlabel]
        ax.set_xscale(spec[:xscale].to_sym) if spec[:xscale]
        ax.set_yscale(spec[:yscale].to_sym) if spec[:yscale]
        ax.xformatter = spec[:xformatter].to_sym if spec[:xformatter]
        ax.yformatter = spec[:yformatter].to_sym if spec[:yformatter]
        ax.set_xlim(spec[:xlim]) if spec[:xlim]
        ax.set_ylim(spec[:ylim]) if spec[:ylim]
        ax.set_zlim(spec[:zlim]) if spec[:zlim]
        ax.xtick_rotation = spec[:xtick_rotation].to_f if spec[:xtick_rotation]
        ax.direct_labels = true if spec[:direct_labels]
        ax.minorticks_on if spec[:minor_ticks]
        ax.grid(spec[:grid]) if spec.key?(:grid)
        ax.set_aspect(spec[:aspect].is_a?(String) ? spec[:aspect].to_sym : spec[:aspect]) if spec[:aspect]

        if spec[:view_init].is_a?(Hash)
          ax.view_init(elev: spec[:view_init][:elev], azim: spec[:view_init][:azim])
        end

        if spec.key?(:legend)
          case spec[:legend]
          when true, false then ax.legend(spec[:legend])
          when String, Symbol then ax.legend(true, loc: spec[:legend].to_sym)
          when Hash
            ax.legend(
              spec[:legend].fetch(:visible, true),
              loc: (spec[:legend][:loc] || :auto).to_sym,
              title: spec[:legend][:title],
              frame: spec[:legend][:frame]
            )
          end
        end

        if spec[:colorbar]
          cb = spec[:colorbar].is_a?(Hash) ? spec[:colorbar] : {}
          ax.colorbar(true, label: cb[:label], cmap: cb[:cmap]&.to_sym)
        end

        (spec[:series] || []).each { |s| add_series(ax, s) }
        ax.fiscal_year_start = spec[:fiscal_year_start].to_i if spec[:fiscal_year_start]
        ax.fiscal_year_label = spec[:fiscal_year_label].to_sym if spec[:fiscal_year_label]
        if spec[:xticks].is_a?(Hash)
          ax.set_xticks(Array(spec[:xticks][:values]).map { |v| coerce_scalar(v) }, spec[:xticks][:labels])
        end
        ax.set_yticks(Array(spec[:yticks][:values]), spec[:yticks][:labels]) if spec[:yticks].is_a?(Hash)
        Array(spec[:insets]).each do |ins|
          next unless ins.is_a?(Hash) && ins[:bounds].is_a?(Array)

          populate_axes(ax.inset_axes(ins[:bounds].map(&:to_f), projection: (ins[:projection] || :rectilinear).to_sym), ins)
        end
        populate_axes(ax.twinx, spec[:twinx]) if spec[:twinx].is_a?(Hash)
        populate_axes(ax.twiny, spec[:twiny]) if spec[:twiny].is_a?(Hash)

        Array(spec[:hlines]).each do |h|
          ax.axhline(h[:y], color: h[:color], linestyle: h[:linestyle] || :dashed, label: h[:label])
        end
        Array(spec[:vlines]).each do |v|
          ax.axvline(coerce_scalar(v[:x]), color: v[:color], linestyle: v[:linestyle] || :dashed, label: v[:label])
        end
        Array(spec[:hspans]).each do |s|
          ax.axhspan(s[:y0], s[:y1], color: s[:color], alpha: s[:alpha] || 0.14, label: s[:label])
        end
        Array(spec[:vspans]).each do |s|
          ax.axvspan(coerce_scalar(s[:x0]), coerce_scalar(s[:x1]), color: s[:color], alpha: s[:alpha] || 0.14, label: s[:label])
        end
        Array(spec[:annotations]).each do |ann|
          ax.annotate(
            ann[:text].to_s,
            xy: [coerce_scalar(ann[:xy][0]), ann[:xy][1].to_f],
            xytext: ann[:xytext] ? [coerce_scalar(ann[:xytext][0]), ann[:xytext][1].to_f] : nil,
            color: ann[:color],
            arrow: ann.fetch(:arrow, true)
          )
        end
      end

      def add_series(ax, s)
        if (plan = Calls.replay_plan(s))
          method, args, kwargs = plan
          return ax.public_send(method, *args, **kwargs)
        end

        type = s[:type].to_s
        common = compact_opts(
          label: s[:label],
          color: s[:color],
          alpha: s[:alpha],
          linewidth: s[:linewidth],
          linestyle: s[:linestyle],
          marker: s[:marker]
        )

        # Support tidy DataFrame/rows directly in spec (`data`, `x_field`, `y_field`, `hue_field`)
        if s[:data] && s[:x_field] && s[:y_field]
          tidy_opts = common.merge(compact_opts(
            x: s[:x_field].to_sym,
            y: s[:y_field].to_sym,
            hue: s[:hue_field]&.to_sym,
            smooth: s[:smooth]
          ))
          rows = normalize_tidy_rows(s[:data])
          case type
          when "line" then return ax.plot(rows, **tidy_opts)
          when "scatter" then return ax.scatter(rows, **tidy_opts)
          when "area" then return ax.area(rows, **tidy_opts)
          end
        end

        x = coerce_array(s[:x])
        y = coerce_array(s[:y])

        case type
        when "line"
          opts = common.merge(compact_opts(smooth: s[:smooth], step: s[:step]&.to_sym, downsample: s[:downsample]))
          x ? ax.plot(x, y, **opts) : ax.plot(y || s[:values], **opts)
        when "step"
          opts = common.merge(compact_opts(where: (s[:where] || :post).to_sym))
          x ? ax.step(x, y, **opts) : ax.step(y || s[:values], **opts)
        when "area"
          opts = common.merge(compact_opts(smooth: s[:smooth], gradient: s.key?(:gradient) ? s[:gradient] : :auto))
          ax.area(x || (0...(y || s[:values]).length).to_a, y || s[:values], s[:y2] || 0.0, **opts)
        when "scatter"
          opts = common.merge(compact_opts(
            s: s[:s] || s[:size],
            c: s[:c],
            cmap: s[:cmap]&.to_sym,
            point_labels: s[:point_labels],
            repel: s.key?(:repel) ? s[:repel] : nil,
            label_size: s[:label_size]
          ))
          ax.scatter(x, y, **opts)
        when "bar"
          opts = common.merge(compact_opts(width: s[:width], bottom: s[:bottom], show_values: s[:show_values]))
          if s[:values].is_a?(Hash)
            ax.bar(stringify_keys(s[:values]), **opts)
          else
            ax.bar(x || (0...(y || s[:values]).length).to_a, y || s[:values], **opts)
          end
        when "barh"
          opts = common.merge(compact_opts(height: s[:height], left: s[:left], show_values: s[:show_values]))
          if s[:values].is_a?(Hash)
            ax.barh(stringify_keys(s[:values]), **opts)
          else
            ax.barh(y || x, s[:values] || y, **opts)
          end
        when "grouped_bar"
          ax.grouped_bar(stringify_keys(s[:values]), categories: s[:categories], show_values: !!s[:show_values])
        when "stacked_bar"
          ax.stacked_bar(stringify_keys(s[:values]), categories: s[:categories])
        when "hist"
          ax.hist(s[:values] || x || y, **common.merge(compact_opts(bins: s[:bins], density: s[:density], cumulative: s[:cumulative])))
        when "boxplot"
          ax.boxplot(s[:values].is_a?(Hash) ? stringify_keys(s[:values]) : (s[:values] || y), labels: s[:labels])
        when "violin"
          ax.violinplot(s[:values].is_a?(Hash) ? stringify_keys(s[:values]) : (s[:values] || y), labels: s[:labels])
        when "kde"
          ax.kde(s[:values] || x || y, **common.merge(compact_opts(fill: s[:fill], rug: s[:rug])))
        when "ecdf"
          ax.ecdf(s[:values] || x || y, **common.merge(compact_opts(complementary: s[:complementary])))
        when "candlestick"
          ax.candlestick(s[:open], s[:high], s[:low], s[:close], x: x)
        when "errorbar"
          ax.errorbar(x, y, yerr: s[:yerr], xerr: s[:xerr], **common)
        when "heatmap"
          ax.heatmap(s[:z] || s[:values], cmap: (s[:cmap] || :viridis).to_sym,
                                          xticklabels: s[:xticklabels], yticklabels: s[:yticklabels],
                                          annotate: !!s[:annotate], colorbar: s.fetch(:colorbar, true))
        when "contour"
          ax.contour(x, y, s[:z], levels: s[:levels] || 10, cmap: (s[:cmap] || :viridis).to_sym)
        when "contourf"
          ax.contourf(x, y, s[:z], levels: s[:levels] || 10, cmap: (s[:cmap] || :viridis).to_sym, colorbar: s.fetch(:colorbar, true))
        when "hexbin"
          ax.hexbin(x, y, c: s[:c], gridsize: s[:gridsize] || 14, cmap: (s[:cmap] || :viridis).to_sym, colorbar: s.fetch(:colorbar, true))
        when "quiver"
          ax.quiver(x, y, s[:u], s[:v], **compact_opts(color: s[:color], cmap: s[:cmap]&.to_sym))
        when "streamplot"
          ax.streamplot(x, y, s[:u], s[:v], **compact_opts(color: s[:color], cmap: s[:cmap]&.to_sym, density: s[:density]))
        when "ridgeline"
          ax.ridgeline(stringify_keys(s[:values]), overlap: s[:overlap] || 0.55, cmap: (s[:cmap] || :viridis).to_sym)
        when "stem"
          ax.stem(x || (0...(y || s[:values]).length).to_a, y || s[:values], **common)
        when "regplot"
          ax.regplot(x, y, order: s[:order] || 1, ci: s.fetch(:ci, true), show_r2: s.fetch(:show_r2, true), **common)
        when "pie"
          ax.pie(s[:values].is_a?(Hash) ? stringify_keys(s[:values]) : s[:values], labels: s[:labels], donut: (s[:donut] || 0.0).to_f)
        when "waterfall"
          ax.waterfall(stringify_keys(s[:values]), total_label: s[:total_label] || "Total")
        when "calendar_heatmap"
          date_map = s[:values].each_with_object({}) { |(k, v), h| h[Date.parse(k.to_s)] = v.to_f }
          ax.calendar_heatmap(date_map, cmap: (s[:cmap] || :greens).to_sym)
        when "funnel"
          ax.funnel(stringify_keys(s[:values]), show_conversion: s.fetch(:show_conversion, true))
        when "sankey"
          ax.sankey(s[:flows] || s[:values], show_values: s.fetch(:show_values, true))
        when "treemap"
          val = s[:values].is_a?(Hash) ? stringify_keys(s[:values]) : s[:values]
          ax.treemap(val, cmap: s[:cmap]&.to_sym, show_values: s.fetch(:show_values, true))
        when "cohort_heatmap"
          ax.cohort_heatmap(stringify_keys(s[:values]), period_prefix: s[:period_prefix] || "M", cmap: (s[:cmap] || :blues).to_sym)
        when "bullet"
          ax.bullet(s[:metrics] || s[:values], color: s[:color], target_color: s[:target_color])
        when "fan_chart"
          ax.fan_chart(x || (0...s[:p50].length).to_a,
                       p50: s[:p50], p10: s[:p10], p25: s[:p25], p75: s[:p75], p90: s[:p90], p99: s[:p99],
                       bands: s[:bands], color: s[:color] || :default,
                       smooth: s.fetch(:smooth, true), label: s[:label] || "p50 Median")
        when "confusion_matrix"
          ax.confusion_matrix(s[:z] || s[:matrix] || s[:values], labels: s[:labels],
                                                                 normalize: !!s[:normalize],
                                                                 cmap: (s[:cmap] || :blues).to_sym)
        when "roc_curve"
          ax.roc_curve(s[:y_true], s[:y_score], label: s[:label], color: s[:color] || :default, fill: s.fetch(:fill, true))
        when "pr_curve"
          ax.pr_curve(s[:y_true], s[:y_score], label: s[:label], color: s[:color] || :default, fill: s.fetch(:fill, true))
        when "plot3d"
          ax.plot3d(x, y, s[:z], **common)
        when "scatter3d"
          ax.scatter3d(x, y, s[:z], **common.merge(compact_opts(c: s[:c], cmap: s[:cmap]&.to_sym)))
        when "surface3d"
          ax.plot_surface(x, y, s[:z], cmap: (s[:cmap] || :viridis).to_sym)
        when "wireframe3d"
          ax.plot_wireframe(x, y, s[:z], **compact_opts(color: s[:color]))
        end
      end

      def export_axes(ax)
        h = {}
        h[:title] = ax.title if ax.title
        h[:subtitle] = ax.subtitle if ax.subtitle
        h[:caption] = ax.caption if ax.caption
        h[:xlabel] = ax.xlabel if ax.xlabel
        h[:ylabel] = ax.ylabel if ax.ylabel
        h[:zlabel] = ax.zlabel if ax.zlabel
        h[:projection] = ax.projection.to_s unless ax.projection == :rectilinear
        h[:xlim] = ax.xlim if ax.xlim
        h[:ylim] = ax.ylim if ax.ylim
        h[:direct_labels] = true if ax.direct_labels
        h[:xtick_rotation] = ax.xtick_rotation if ax.xtick_rotation.abs > 0.1
        %i[xscale yscale].each do |k|
          name = ax.public_send(k).class.name.split("::").last.downcase
          h[k] = name unless name == "linear"
        end
        h[:xformatter] = ax.xformatter.to_s if ax.xformatter.is_a?(Symbol)
        h[:yformatter] = ax.yformatter.to_s if ax.yformatter.is_a?(Symbol)
        h[:minor_ticks] = true if ax.minorticks?
        legend = ax.instance_variable_get(:@legend_config)
        if legend
          h[:legend] = { visible: legend[:visible], loc: legend[:loc].to_s, title: legend[:title], frame: legend[:frame] }.compact
        end
        grid = ax.instance_variable_get(:@grid_override)
        h[:grid] = !!grid[:visible] if grid
        h[:aspect] = Calls.json_value(ax.aspect) if ax.aspect
        h[:fiscal_year_start] = ax.fiscal_year_start if ax.fiscal_year_start
        h[:fiscal_year_label] = ax.fiscal_year_label.to_s if ax.fiscal_year_label
        h[:twinx] = export_axes(ax.twin_axes) if ax.twin_axes
        h[:twiny] = export_axes(ax.twin_x_axes) if ax.twin_x_axes
        recorded_notes = ax.annotations.select { |a| a.respond_to?(:source_call) && a.source_call }
        h[:series] = (ax.series + recorded_notes).filter_map { |s| export_series(s) }
        %i[x y].each do |axis|
          ticks = ax.explicit_ticks[axis]
          next unless ticks

          h[:"#{axis}ticks"] = { values: Calls.json_value(ticks[:values]), labels: ticks[:labels] }.compact
        end
        # Insets a plotting call made itself (lens_bar's magnifier) come back when the call replays.
        own_insets = ax.insets.reject { |child| child.instance_variable_get(:@generated_by) }
        unless own_insets.empty?
          h[:insets] = own_insets.map do |child|
            { bounds: child.inset_bounds }.merge(export_axes(child))
                                         .merge(child.projection == :rectilinear ? {} : { projection: child.projection.to_s })
          end
        end
        h
      end

      def export_series(s)
        return nil if s.respond_to?(:source_call) && s.source_call == :replayed
        return Calls.to_series(s.source_call) if s.respond_to?(:source_call) && s.source_call.is_a?(Hash)
        return s.to_spec if s.respond_to?(:to_spec)

        case s
        when Artist::Line2D
          compact_opts(type: "line", x: s.x, y: s.y, label: s.label, color: s.color, linewidth: s.linewidth, smooth: s.smooth || nil)
        when Artist::ScatterSeries
          compact_opts(type: "scatter", x: s.x, y: s.y, label: s.label, color: s.color, alpha: s.alpha)
        when Artist::AreaSeries
          compact_opts(type: "area", x: s.x, y: s.y1, label: s.label, color: s.color)
        when Artist::BarSeries
          t = s.orientation == :horizontal ? "barh" : "bar"
          compact_opts(type: t, x: s.positions, y: s.values, label: s.label, show_values: s.show_values || nil)
        when Artist::HistogramSeries
          compact_opts(type: "hist", values: s.counts, label: s.label, color: s.color)
        when Artist::PieSeries
          compact_opts(type: "pie", values: s.values, labels: s.labels, donut: s.donut)
        when Artist::WaterfallSeries
          compact_opts(type: "waterfall", values: s.labels.zip(s.values).to_h)
        when Artist::FunnelSeries
          compact_opts(type: "funnel", values: s.stages.zip(s.values).to_h)
        when Artist::HeatmapSeries
          compact_opts(type: "heatmap", z: s.matrix, cmap: s.cmap.to_s, xticklabels: s.xticklabels, yticklabels: s.yticklabels, annotate: s.annotate)
        when Artist::FanChartSeries
          compact_opts(type: "fan_chart", x: s.x, p50: s.p50, bands: s.bands, p99: s.p99, color: s.color, label: s.label)
        else
          compact_opts(type: s.class.name.split("::").last.downcase.sub(/series\z/, ""), label: s.label)
        end
      end

      # --- Internal Utilities ---

      def parse_input(input)
        case input
        when String
          unless input.dup.force_encoding(Encoding::UTF_8).valid_encoding?
            raise SpecError.new("Spec JSON must be valid UTF-8", diagnostics: [{ path: "$", message: "invalid UTF-8", suggestion: "Send UTF-8 text" }])
          end

          begin
            JSON.parse(input.dup.force_encoding(Encoding::UTF_8))
          rescue JSON::ParserError => e
            raise SpecError.new("Invalid JSON: #{e.message}", diagnostics: [{ path: "$", message: e.message, suggestion: "Provide valid JSON" }])
          end
        when Hash
          input
        else
          raise SpecError.new("Expected Hash or JSON String, got #{input.class}", diagnostics: [{ path: "$", message: "Unsupported input type", suggestion: nil }])
        end
      end

      def deep_symbolize(obj)
        case obj
        when Hash
          obj.each_with_object({}) { |(k, v), h| h[scrub(k.to_s).to_sym] = deep_symbolize(v) }
        when Array
          obj.map { |v| deep_symbolize(v) }
        when String
          scrub(obj)
        else
          obj
        end
      end

      # Strings from outside may carry invalid UTF-8; replace bad bytes instead of failing later.
      def scrub(str)
        str.valid_encoding? ? str : str.scrub("\uFFFD")
      end

      def stringify_keys(hash)
        hash.each_with_object({}) { |(k, v), h| h[k.to_s] = v }
      end

      def normalize_tidy_rows(data)
        return data unless data.is_a?(Array)

        data.map do |row|
          next row unless row.is_a?(Hash)

          row.each_with_object({}) { |(k, v), h| h[k.to_sym] = coerce_scalar(v) }
        end
      end

      def coerce_array(arr)
        return nil if arr.nil?

        arr.map { |v| coerce_scalar(v) }
      end

      def coerce_scalar(val)
        return val unless val.is_a?(String)
        return val unless ISO_DATE_RE.match?(val)

        val.include?(":") ? Time.parse(val) : Date.parse(val)
      rescue ArgumentError
        val
      end

      def compact_opts(hash)
        hash.reject { |_, v| v.nil? }
      end

      def enum_diag(path, given, valid_list)
        best = closest_match(given.to_s, valid_list)
        sugg = best ? "Did you mean #{best.inspect}? Valid options: #{valid_list.join(', ')}" : "Valid options: #{valid_list.join(', ')}"
        { path: path, message: "Invalid value #{given.inspect}", suggestion: sugg }
      end

      def closest_match(str, candidates)
        target = str.downcase
        best = candidates.min_by { |c| levenshtein(target, c.downcase) }
        return nil unless best

        dist = levenshtein(target, best.downcase)
        dist <= [target.length, best.length].max / 2 + 1 ? best : nil
      end

      def levenshtein(a, b)
        m = a.length
        n = b.length
        return n if m.zero?
        return m if n.zero?

        prev = (0..n).to_a
        curr = Array.new(n + 1, 0)
        (1..m).each do |i|
          curr[0] = i
          (1..n).each do |j|
            cost = a[i - 1] == b[j - 1] ? 0 : 1
            curr[j] = [prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost].min
          end
          prev, curr = curr, prev
        end
        prev[n]
      end
    end
  end
end
