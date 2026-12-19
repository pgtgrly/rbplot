# frozen_string_literal: true

require "time"
require "date"

module Rbplot
  module Agent
    # Bridges the Ruby plotting API and Chart Spec v1 so they are two spellings of
    # the same calls.
    #
    # Every Axes plotting method is recorded on the artist it creates. A recorded
    # call exports as a spec series whose keys are the method's own parameter names
    # (positional arguments get stable names such as `x`, `y`, `values`, `z`), and a
    # spec series written that way replays through the same method. So
    # `Rbplot.from_spec(fig.to_spec)` rebuilds the figure exactly, whether it was
    # made with the object API, pyplot, the grammar, or by hand-written JSON.
    module Calls
      # Axes methods that create artists, mapped to their spec `type`.
      TYPES = {
        plot: "line", step: "step", fill: "fill", fill_between: "fill_between", area: "area", scatter: "scatter",
        bar: "bar", barh: "barh", stacked_bar: "stacked_bar", stacked_bar_z: "stacked_bar_z",
        grouped_bar: "grouped_bar", hist: "hist", boxplot: "boxplot", violinplot: "violin",
        kde: "kde", rug: "rug", ecdf: "ecdf", candlestick: "candlestick", errorbar: "errorbar",
        heatmap: "heatmap", imshow: "imshow", pie: "pie", contour: "contour", contourf: "contourf", hexbin: "hexbin",
        quiver: "quiver", streamplot: "streamplot", ridgeline: "ridgeline", stem: "stem",
        regplot: "regplot", broken_barh: "broken_barh", waterfall: "waterfall",
        calendar_heatmap: "calendar_heatmap", funnel: "funnel", sankey: "sankey", treemap: "treemap",
        cohort_heatmap: "cohort_heatmap", datashade: "datashade", smooth: "smooth", residplot: "residplot",
        choropleth: "choropleth", geo_scatter: "geo_scatter", geo_hexbin: "geo_hexbin", dot_density: "dot_density", cartogram: "cartogram", tiles: "tiles", network: "network", bullet: "bullet", fan_chart: "fan_chart",
        confusion_matrix: "confusion_matrix", roc_curve: "roc_curve", pr_curve: "pr_curve",
        plot3d: "plot3d", scatter3d: "scatter3d", plot_surface: "surface3d",
        plot_wireframe: "wireframe3d", axhline: "axhline", axvline: "axvline",
        axhspan: "axhspan", axvspan: "axvspan", text: "text", annotate: "annotate",
        coefplot: "coefplot", forestplot: "forestplot", kaplan_meier: "kaplan_meier", qqplot: "qqplot",
        bland_altman: "bland_altman", forecast: "forecast", anomalies: "anomalies",
        vintage: "vintage", delta: "delta", rank_probabilities: "rank_probabilities", evidence_bar: "evidence_bar",
        driver_bridge: "driver_bridge", lens_bar: "lens_bar", agent_trace: "agent_trace"
      }.freeze

      METHODS = TYPES.invert.freeze

      # Spec names for positional parameters (by Ruby parameter name).
      RENAME = {
        x_or_y: :x, y_vals: :y, x_vals: :x, x_or_hash: :x, y1: :y, x_or_values: :x,
        values_or_hash: :values, data: :values, datasets: :values, groups: :values,
        date_counts: :values, cohorts: :values, matrix: :z, x_or_z: :x, z_vals: :z,
        u_vals: :u, v_vals: :v, open_vals: :open, high_vals: :high, low_vals: :low,
        close_vals: :close, y_val: :y, x_val: :x, str: :text
      }.freeze

      # Where the Ruby parameter name would mislead (values are the bar heights).
      POSITIONAL_OVERRIDES = { bar: %i[x y], barh: %i[y x] }.freeze

      # Methods whose single positional argument means "y values against 0..n-1".
      Y_ONLY = %i[plot step fill scatter stem].freeze

      # Keyword values that the Ruby API expects as Symbols. JSON carries them as strings.
      SYMBOL_KWARGS = %i[
        marker marker_type linestyle cmap step where orientation loc downsample bw
        hue x y size point_labels label_col rasterize interpolation norm kind period_prefix
      ].freeze

      module_function

      def recorded_methods
        TYPES.keys
      end

      # The plotting method itself (not the recorder's *args wrapper).
      def dsl_method(name)
        mods = [Axes::PlottingDSL, Axes::ModelPlots, Axes::NovelPlots]
        # Map types are always known; their signatures come from rbplot-maps.
        mods << Axes::MapPlots if Extensions.map_method?(name) && Extensions.require!(:maps, name)
        mods.each do |mod|
          return mod.instance_method(name) if mod.method_defined?(name) || mod.private_method_defined?(name)
        end
        Axes.instance_method(name)
      end

      def positional_names(method)
        return POSITIONAL_OVERRIDES[method] if POSITIONAL_OVERRIDES.key?(method)

        dsl_method(method).parameters
                          .select { |kind, _| kind == :req || kind == :opt }
                          .map { |_, name| RENAME.fetch(name, name) }
      end

      def keyword_names(method)
        dsl_method(method).parameters.select { |kind, _| kind == :key || kind == :keyreq }.map(&:last)
      end

      def accepts_any_keyword?(method)
        dsl_method(method).parameters.any? { |kind, _| kind == :keyrest }
      end

      # Every key a spec series of this type may carry.
      def allowed_keys(type)
        method = METHODS[type.to_s]
        return [] unless method

        [:type, :data] + positional_names(method) + keyword_names(method)
      end

      # --- Export: recorded call -> spec series -----------------------------

      def to_series(call)
        method = call[:method]
        names = positional_names(method)
        args = call[:args]
        series = { type: TYPES.fetch(method) }

        if tidy_call?(method, call[:kwargs])
          # plot(rows, x: :day, y: :rev): the rows are `data`; x / y name columns.
          series[:data] = json_value(args[0])
          args[1..].to_a.each_with_index { |value, i| series[names[i + 1] || :"arg#{i + 1}"] = json_value(value) }
        elsif Y_ONLY.include?(method) && (args.length == 1 || (args.length == 2 && args[1].is_a?(String)))
          series[:y] = json_value(args[0])
          series[:fmt] = args[1] if args.length == 2
        else
          args.each_with_index { |value, i| series[names[i] || :"arg#{i}"] = json_value(value) }
        end
        call[:kwargs].each { |key, value| series[key] = json_value(value) }
        series
      end

      # True when keyword column names (x:, y:) would collide with positional names.
      def tidy_call?(method, kwargs)
        names = positional_names(method)
        kwargs.keys.any? { |k| names.include?(k) } && !keyword_names(method).include?(:data)
      end

      def json_value(value)
        case value
        when Symbol then value.to_s
        when ::Time then iso_time(value.utc)
        when ::DateTime then iso_time(value.to_time.utc)
        when ::Date then value.iso8601
        when Float then value.finite? ? value : nil
        when Hash then value.each_with_object({}) { |(k, v), h| h[json_key(k)] = json_value(v) }
        when Array then value.map { |v| json_value(v) }
        when Range then [json_value(value.begin), json_value(value.end)]
        when Numeric, String, true, false, nil then value
        else
          # DataFrames, ActiveRecord relations and query results export as row objects;
          # Numo::NArray, Polars::Series and other array-likes as plain arrays.
          return json_value(Data.to_rows(value)) if Data.tabular?(value)
          return json_value(value.to_a) if value.respond_to?(:to_a)

          raise SpecError, "Cannot serialize #{value.class} (#{value.inspect[0, 40]}) into a Chart Spec"
        end
      end

      def iso_time(t)
        t.usec.zero? ? t.iso8601 : t.iso8601(6)
      end

      def json_key(key)
        case key
        when ::Time, ::Date, ::DateTime then json_value(key)
        else key.to_s
        end
      end

      # --- Import: spec series -> replayed call ------------------------------

      # Returns [method, args, kwargs] when every key of `series` belongs to the target
      # method's signature, otherwise nil (the caller falls back to legacy handling).
      def replay_plan(series)
        method = METHODS[series[:type].to_s]
        return nil unless method

        names = positional_names(method)
        kw = keyword_names(method)
        keys = series.keys - %i[type fmt]
        tidy = series.key?(:data) && !names.include?(:data) && !kw.include?(:data)
        if tidy
          # Tidy form: `data` is the first positional; x / y / hue are column keywords.
          return nil unless (keys - [:data]).all? { |k| kw.include?(k) || accepts_any_keyword?(method) }

          kwargs = (keys - [:data]).to_h do |k|
            v = series[k]
            [k, SYMBOL_KWARGS.include?(k) && v.is_a?(String) ? v.to_sym : restore(v)]
          end
          rows = restore(series[:data])
          return [method, [rows], kwargs]
        end
        return nil unless keys.all? { |k| names.include?(k) || kw.include?(k) || accepts_any_keyword?(method) }

        args = if Y_ONLY.include?(method) && !series.key?(:x) && series.key?(:y)
                 [restore(series[:y])] + (series[:fmt] ? [series[:fmt]] : [])
               else
                 values = names.map { |n| series.key?(n) ? restore(series[n]) : :__absent__ }
                 values.pop while values.last == :__absent__
                 return nil if values.include?(:__absent__) && values.index(:__absent__) < required_count(method)

                 values.map { |v| v == :__absent__ ? nil : v }
               end

        kwargs = {}
        (keys - names).each do |k|
          v = series[k]
          kwargs[k] = SYMBOL_KWARGS.include?(k) && v.is_a?(String) ? v.to_sym : restore(v)
        end
        [method, args, kwargs]
      end

      def required_count(method)
        dsl_method(method).parameters.count { |kind, _| kind == :req }
      end

      # Turns ISO-8601 strings back into Time / Date, recursively.
      def restore(value)
        case value
        when String then Spec.coerce_scalar(value)
        when Array then value.map { |v| restore(v) }
        when Hash
          value.each_with_object({}) do |(k, v), h|
            key = k.is_a?(Symbol) ? k.to_s : k
            h[Spec.coerce_scalar(key)] = restore(v)
          end
        else value
        end
      end
    end
  end

  class Axes
    # Records each top-level plotting call on the artists it creates, for
    # lossless export to Chart Spec (see Agent::Calls).
    module CallRecorder
      Agent::Calls.recorded_methods.each do |name|
        define_method(name) do |*args, **kwargs, &block|
          series_before = @series.length
          notes_before = @annotations.length
          @recording_depth = (@recording_depth || 0) + 1
          begin
            result = super(*args, **kwargs, &block)
          ensure
            @recording_depth -= 1
          end
          if @recording_depth.zero?
            created = @series[series_before..].to_a + @annotations[notes_before..].to_a
            call = { method: name, args: args, kwargs: kwargs }
            created.each_with_index do |artist, i|
              next unless artist.respond_to?(:source_call=)

              artist.source_call = i.zero? ? call : :replayed
              artist.tooltip_template = kwargs[:tooltip] if kwargs[:tooltip]
              artist.href = kwargs[:href] if kwargs[:href]
            end
          end
          result
        end
      end
    end

    prepend CallRecorder
  end
end
