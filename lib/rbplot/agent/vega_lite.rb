# frozen_string_literal: true

require "json"
require "time"

module Rbplot
  module Agent
    # Vega-Lite interop. Models already write Vega-Lite well, so rbplot accepts it as
    # input, and figures can be exported to it for use in the Vega ecosystem.
    #
    # Import covers single views, `layer`, `hconcat` / `vconcat` / `concat`, `facet`
    # (via row/column/facet encodings), inline `data.values`, marks bar / line / area /
    # point / circle / square / tick / arc / boxplot / rect, encodings x / y / color /
    # size / theta / text with field, type, aggregate (sum, mean, average, median,
    # count, min, max), bin (histogram), sort and title. Unsupported features raise
    # SpecError with a path, so an agent can correct them.
    module VegaLite
      MARKS = {
        "bar" => :bar, "line" => :line, "area" => :area, "point" => :scatter, "circle" => :scatter,
        "square" => :scatter, "tick" => :scatter, "arc" => :pie, "boxplot" => :boxplot, "rect" => :heatmap
      }.freeze
      AGGREGATES = { "sum" => :sum, "mean" => :mean, "average" => :mean, "median" => :median, "count" => :count,
                     "min" => :min, "max" => :max }.freeze
      SCHEMA = "https://vega.github.io/schema/vega-lite/v5.json"

      module_function

      # --- Import -------------------------------------------------------------

      def to_figure(input)
        spec = input.is_a?(String) ? JSON.parse(input) : Spec.deep_symbolize(input)
        spec = stringify(spec)
        width = (spec["width"].is_a?(Numeric) ? spec["width"] : nil)
        height = (spec["height"].is_a?(Numeric) ? spec["height"] : nil)
        title, subtitle = title_parts(spec["title"])

        views = concat_views(spec)
        if views
          cols = spec["hconcat"] ? views.length : (spec["vconcat"] ? 1 : (spec["columns"] || views.length).to_i)
          rows = (views.length.to_f / cols).ceil
          fig, axes = Figure.subplots(rows, cols, width: (width || 380) * cols + 40, height: (height || 260) * rows + 60, title: title)
          flat = Array(axes).flatten
          views.each_with_index { |v, i| render_view(flat[i], inherit(spec, v), "$.#{concat_key(spec)}[#{i}]") }
          return fig
        end

        enc = spec["encoding"] || {}
        if %w[row column facet].any? { |k| enc[k] } || spec["facet"]
          return facet_figure(spec, title, subtitle, width, height)
        end

        fig, ax = Figure.subplots(1, 1, width: width ? width + 80 : 720, height: height ? height + 90 : 450)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        render_view(ax, spec, "$")
        fig
      rescue *Spec::MALFORMED => e
        raise SpecError.new("Invalid Vega-Lite spec: #{e.class}: #{e.message.to_s[0, 160]}",
                            diagnostics: [{ path: "$", message: e.message.to_s[0, 160], suggestion: nil }])
      end

      def render_view(ax, spec, path)
        title, subtitle = title_parts(spec["title"])
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        if spec["layer"]
          spec["layer"].each_with_index { |layer, i| render_view(ax, inherit(spec, layer).tap { |l| l.delete("title") }, "#{path}.layer[#{i}]") }
          return
        end

        rows = data_rows(spec, path)
        mark = mark_of(spec, path)
        enc = spec["encoding"] || {}
        x = enc["x"] || {}
        y = enc["y"] || {}
        color = enc["color"] || {}
        theta = enc["theta"] || {}

        rows = parse_temporal(rows, [x, y])
        ax.xlabel = x["title"] || x["field"] if x["field"] || x["title"]
        ax.ylabel = y["title"] || y["field"] if y["field"] || y["title"]
        apply_domain(ax, x, :xlim)
        apply_domain(ax, y, :ylim)

        if mark == :bar && (x["bin"] || y["bin"])
          field = x["bin"] ? x["field"] : y["field"]
          bins = (x["bin"] || y["bin"]).is_a?(Hash) ? ((x["bin"] || y["bin"])["maxbins"] || :auto) : :auto
          ax.hist(rows.map { |r| r[field].to_f }, bins: bins)
          return
        end

        if mark == :pie
          field = theta["field"]
          cat = color["field"]
          raise SpecError.new("arc needs theta.field and color.field", diagnostics: [{ path: "#{path}.encoding", message: "arc needs theta and color", suggestion: "Add encoding.theta.field and encoding.color.field" }]) unless field && cat

          grammar(rows, :pie, x: cat, y: field, aggregate: agg(theta) || :sum).send(:render_into_axes, ax, rows)
          return
        end

        if mark == :heatmap
          xs = rows.map { |r| r[x["field"]].to_s }.uniq
          ys = rows.map { |r| r[y["field"]].to_s }.uniq
          z = ys.map { |yy| xs.map { |xx| rows.find { |r| r[x["field"]].to_s == xx && r[y["field"]].to_s == yy }&.dig(color["field"]).to_f } }
          ax.heatmap(z, xticklabels: xs, yticklabels: ys)
          return
        end

        horizontal = mark == :bar && y["type"].to_s =~ /nominal|ordinal/ && x["type"].to_s == "quantitative"
        x_ch, y_ch = horizontal ? [y, x] : [x, y]
        value_ch = y_ch
        count_only = agg(value_ch) == :count && value_ch["field"].nil?
        rows = rows.map { |r| r.merge("__count" => 1) } if count_only
        channels = {
          x: x_ch["field"]&.to_sym, y: (count_only ? :__count : value_ch["field"]&.to_sym),
          color: color["field"]&.to_sym, size: enc.dig("size", "field")&.to_sym,
          label: enc.dig("text", "field")&.to_sym,
          aggregate: count_only ? :sum : agg(value_ch),
          sort: sort_mode(x_ch["sort"])
        }.compact
        g = grammar(rows, horizontal ? :barh : mark, **channels)
        g.send(:render_into_axes, ax, rows)
      end

      def grammar(rows, mark, **channels)
        g = Grammar.new(rows)
        g.mark(mark)
        g.encode(**channels)
        g
      end

      def facet_figure(spec, title, subtitle, width, height)
        enc = spec["encoding"] || {}
        field = (enc["column"] || enc["facet"] || enc["row"] || spec.dig("facet") || {})["field"]
        inner = spec["spec"] ? inherit(spec, spec["spec"]) : spec.merge("encoding" => enc.except("row", "column", "facet"))
        rows = parse_temporal(data_rows(spec, "$"), [])
        FacetGrid.build(rows, col: field, title: title, subtitle: subtitle) do |ax, subset, _key|
          render_view(ax, inner.merge("data" => { "values" => subset }).tap { |v| v.delete("title") }, "$.spec")
        end.tap { |fig| fig.resize!(width: width * 3, height: height * 2) if width && height }
      end

      def concat_key(spec)
        %w[hconcat vconcat concat].find { |k| spec[k] }
      end

      def concat_views(spec)
        key = concat_key(spec)
        key ? spec[key] : nil
      end

      # Children inherit data (and top-level encoding for layers) from parents.
      def inherit(parent, child)
        out = child.dup
        out["data"] ||= parent["data"]
        out["encoding"] = (parent["encoding"] || {}).merge(child["encoding"] || {}) if parent["layer"]
        out
      end

      def data_rows(spec, path)
        data = spec["data"]
        if data.nil? || (data.is_a?(Hash) && data["url"])
          raise SpecError.new("Only inline data (data.values) is supported", diagnostics: [{ path: "#{path}.data", message: "data.url or missing data", suggestion: "Inline the rows as data.values" }])
        end
        values = data.is_a?(Hash) ? data["values"] : data
        raise SpecError.new("data.values must be an array of objects", diagnostics: [{ path: "#{path}.data.values", message: "not an array", suggestion: nil }]) unless values.is_a?(Array)

        if spec["transform"]
          raise SpecError.new("transform is not supported", diagnostics: [{ path: "#{path}.transform", message: "unsupported", suggestion: "Pre-compute the transform and inline the result in data.values" }])
        end
        values.map { |r| r.transform_keys(&:to_s) }
      end

      def mark_of(spec, path)
        name = spec["mark"].is_a?(Hash) ? spec["mark"]["type"] : spec["mark"]
        MARKS.fetch(name.to_s) do
          raise SpecError.new("Unsupported mark #{name.inspect}", diagnostics: [{ path: "#{path}.mark", message: "unsupported mark", suggestion: "Use one of #{MARKS.keys.join(', ')}" }])
        end
      end

      def agg(channel)
        a = channel["aggregate"]
        return nil unless a

        AGGREGATES.fetch(a.to_s) { raise SpecError.new("Unsupported aggregate #{a.inspect}", diagnostics: [{ path: "$.encoding", message: "aggregate #{a}", suggestion: AGGREGATES.keys.join(", ") }]) }
      end

      def sort_mode(sort)
        case sort
        when "ascending" then :ascending
        when "descending", "-y", "-x" then :descending
        when nil then :calendar
        else :none
        end
      end

      def parse_temporal(rows, channels)
        fields = channels.select { |c| c["type"] == "temporal" }.map { |c| c["field"] }
        return rows if fields.empty?

        rows.map do |r|
          r.merge(fields.to_h { |f| [f, r[f].is_a?(String) ? Time.parse(r[f]) : r[f]] })
        end
      end

      def title_parts(title)
        case title
        when String then [title, nil]
        when Hash then [title["text"], title["subtitle"]]
        else [nil, nil]
        end
      end

      def stringify(obj)
        case obj
        when Hash then obj.to_h { |k, v| [Spec.scrub(k.to_s), stringify(v)] }
        when Array then obj.map { |v| stringify(v) }
        when Symbol then obj.to_s
        when String then Spec.scrub(obj)
        else obj
        end
      end

      # --- Export -------------------------------------------------------------

      EXPORT_MARKS = { "line" => "line", "area" => "area", "fill_between" => "area", "scatter" => "point",
                       "bar" => "bar", "barh" => "bar", "step" => "line" }.freeze

      def from_figure(fig)
        views = fig.subplots_list.map { |ax| axes_view(ax) }
        base = { "$schema" => SCHEMA }
        title = fig.suptitle || (views.length == 1 ? fig.axes.first&.title : nil)
        base["title"] = title if title
        if views.length == 1
          base.merge(views.first).merge("width" => fig.width - 90, "height" => fig.height - 110)
        else
          cols = fig.subplots_list.first.subplot_spec.gridspec.ncols
          base.merge("columns" => cols, "concat" => views)
        end
      end

      def axes_view(ax)
        layers = ax.series.filter_map { |s| series_layer(s, ax) }
        raise SpecError, "Nothing in this figure maps to Vega-Lite (supported: #{EXPORT_MARKS.keys.join(', ')}, pie, hist)" if layers.empty?

        view = layers.length == 1 ? layers.first : { "layer" => layers }
        view["title"] = ax.title if ax.title && !view.key?("title")
        view
      end

      def series_layer(series, ax)
        call = series.respond_to?(:source_call) && series.source_call.is_a?(Hash) ? Calls.to_series(series.source_call) : nil
        return nil if call.nil?

        type = call[:type].to_s
        label = series.label&.to_s
        if type == "pie"
          values = call[:values]
          pairs = values.is_a?(Hash) ? values.to_a : (call[:labels] || values.each_index.map { |i| "Slice #{i + 1}" }).zip(values)
          return { "data" => { "values" => pairs.map { |k, v| { "category" => k.to_s, "value" => v } } },
                   "mark" => "arc",
                   "encoding" => { "theta" => { "field" => "value", "type" => "quantitative" },
                                   "color" => { "field" => "category", "type" => "nominal" } } }
        end
        if type == "hist"
          return { "data" => { "values" => Array(call[:values]).map { |v| { "value" => v } } }, "mark" => "bar",
                   "encoding" => { "x" => { "field" => "value", "bin" => true, "type" => "quantitative" },
                                   "y" => { "aggregate" => "count", "type" => "quantitative" } } }
        end
        if %w[grouped_bar stacked_bar].include?(type)
          groups = call[:values]
          cats = call[:categories] || (0...groups.values.first.length).map(&:to_s)
          rows = groups.flat_map { |name, vals| vals.each_with_index.map { |v, i| { "x" => cats[i], "y" => v, "series" => name } } }
          enc = { "x" => { "field" => "x", "type" => "nominal", "sort" => nil },
                  "y" => { "field" => "y", "type" => "quantitative" },
                  "color" => { "field" => "series", "type" => "nominal" } }
          enc["xOffset"] = { "field" => "series" } if type == "grouped_bar"
          return { "data" => { "values" => rows }, "mark" => "bar", "encoding" => enc }
        end
        if %w[heatmap imshow].include?(type)
          z = call[:z]
          xl = call[:xticklabels] || (0...z.first.length).map(&:to_s)
          yl = call[:yticklabels] || (0...z.length).map(&:to_s)
          cells = z.each_with_index.flat_map { |row, r| row.each_with_index.map { |v, c| { "x" => xl[c], "y" => yl[r], "value" => v } } }
          return { "data" => { "values" => cells }, "mark" => "rect",
                   "encoding" => { "x" => { "field" => "x", "type" => "ordinal", "sort" => nil },
                                   "y" => { "field" => "y", "type" => "ordinal", "sort" => nil },
                                   "color" => { "field" => "value", "type" => "quantitative" } } }
        end
        mark = EXPORT_MARKS[type] or return nil

        hash_form = [call[:x], call[:y]].find { |v| v.is_a?(Hash) }
        if hash_form
          xs = hash_form.keys
          ys = hash_form.values
        else
          xs = call[:x] || (0...Array(call[:y]).length).to_a
          ys = call[:y]
        end
        xs, ys = ys, xs if type == "barh" && !hash_form
        return nil unless xs.is_a?(Array) && ys.is_a?(Array)

        x_type = if xs.all? { |v| v.is_a?(Numeric) } then "quantitative"
                 elsif xs.all? { |v| v.to_s.match?(Spec::ISO_DATE_RE) } then "temporal"
                 else "nominal"
                 end
        x_type = "nominal" if %w[bar barh].include?(type) && x_type == "quantitative" && ax.instance_variable_get(:@custom_xticklabels)
        rows = xs.zip(ys).map { |xv, yv| { "x" => xv, "y" => yv }.merge(label ? { "series" => label } : {}) }
        enc = { "x" => { "field" => "x", "type" => x_type, "title" => ax.xlabel }.compact,
                "y" => { "field" => "y", "type" => "quantitative", "title" => ax.ylabel }.compact }
        enc["x"]["sort"] = nil if x_type == "nominal"
        ylim = ax.ylim
        enc["y"]["scale"] = { "domain" => ylim.map(&:to_f) } if ylim.is_a?(Array) && ylim.length == 2 && ylim.all? { |v| v.is_a?(Numeric) }
        xlim = ax.xlim
        if x_type == "quantitative" && xlim.is_a?(Array) && xlim.length == 2 && xlim.all? { |v| v.is_a?(Numeric) }
          enc["x"]["scale"] = { "domain" => xlim.map(&:to_f) }
        end
        enc["color"] = { "field" => "series", "type" => "nominal" } if label
        enc["x"], enc["y"] = enc["y"], enc["x"] if type == "barh"
        { "data" => { "values" => rows }, "mark" => mark, "encoding" => enc }
      end
    end
  end

  module Agent
    module VegaLite
      module_function

      # Numeric `scale.domain` becomes explicit axis limits, so a truncated domain survives import.
      def apply_domain(ax, channel, attr)
        dom = channel.is_a?(Hash) && channel["scale"].is_a?(Hash) ? channel["scale"]["domain"] : nil
        return unless dom.is_a?(Array) && dom.length == 2 && dom.all? { |v| v.is_a?(Numeric) && v.to_f.finite? }

        ax.public_send(:"#{attr}=", dom.map(&:to_f))
      end
    end
  end

  def self.from_vega_lite(spec)
    Agent::VegaLite.to_figure(spec)
  end

  class Figure
    def to_vega_lite
      Agent::VegaLite.from_figure(self)
    end
  end
end
