# frozen_string_literal: true

require_relative "series"
require_relative "format"

module Rbplot
  module Chartkick
    # Builds an Rbplot::Figure for one Chartkick chart: the data shapes, x-axis typing,
    # min/max, stacking, legend placement, number formatting and colours follow
    # chartkick.js (Chart.js adapter); the drawing is rbplot's.
    class Builder
      TITLES = {
        line: "Line chart", area: "Area chart", column: "Column chart", bar: "Bar chart",
        pie: "Pie chart", scatter: "Scatter chart", geo: "Map", timeline: "Timeline"
      }.freeze
      # Above this many points per series, line charts drop their point markers unless
      # points: true is given (Chart.js draws them all; at that density they read as noise).
      MAX_POINTS_WITH_MARKERS = 60
      LEGEND_LOCS = {
        "top" => :top_inline, "true" => :top_inline, "bottom" => :bottom,
        "left" => :upper_left, "right" => :outside_right
      }.freeze

      # Country names Google's GeoChart accepts that rbplot's world map spells differently.
      GEO_ALIASES = {
        "united states" => "United States of America", "czech republic" => "Czechia",
        "ivory coast" => "Côte d'Ivoire", "cote d'ivoire" => "Côte d'Ivoire",
        "democratic republic of the congo" => "Dem. Rep. Congo", "dr congo" => "Dem. Rep. Congo",
        "republic of the congo" => "Congo", "macedonia" => "North Macedonia", "cape verde" => "Cabo Verde",
        "swaziland" => "Eswatini", "burma" => "Myanmar", "uae" => "United Arab Emirates",
        "uk" => "United Kingdom", "great britain" => "United Kingdom", "holland" => "Netherlands",
        "bosnia and herzegovina" => "Bosnia and Herz.", "dominican republic" => "Dominican Rep.",
        "central african republic" => "Central African Rep.", "south sudan" => "S. Sudan",
        "east timor" => "Timor-Leste", "falkland islands" => "Falkland Is."
      }.freeze

      attr_reader :type, :opts

      def initialize(type, data, opts, width:, height:)
        @type = type.to_sym
        @opts = opts
        @width = width
        @height = height
        @raw = data
        case @type
        when :pie, :geo
          entries, = Series.parse(data, label: opts[:label])
          @pairs = entries.flat_map(&:data)
        when :timeline
          @rows = Array(data.is_a?(Hash) ? data.to_a : data).map { |r| Array(r) }
        else
          @entries, @single = Series.parse(data, label: opts[:label])
        end
      end

      def empty?
        case @type
        when :pie, :geo then @pairs.empty?
        when :timeline then @rows.empty?
        else @entries.all? { |e| e.data.empty? }
        end
      end

      def figure
        fig, ax = Rbplot::Figure.subplots(1, 1, width: @width, height: @height, theme: theme)
        ax.title = opts[:title].to_s if present?(opts[:title])
        ax.xlabel = opts[:xtitle].to_s if present?(opts[:xtitle])
        ax.ylabel = opts[:ytitle].to_s if present?(opts[:ytitle])
        case @type
        when :line then build_line(ax, area: false)
        when :area then build_line(ax, area: true)
        when :column then build_bars(ax, horizontal: false)
        when :bar then build_bars(ax, horizontal: true)
        when :pie then build_pie(ax)
        when :scatter then build_scatter(ax)
        when :geo then build_geo(ax)
        when :timeline then build_timeline(ax)
        else raise ArgumentError, "Unknown chart type #{@type.inspect}"
        end
        fig.accessible_title = accessible_title
        fig
      end

      def theme
        opts[:theme] || Chartkick.theme
      end

      private

      def present?(v)
        !v.nil? && !(v.respond_to?(:empty?) && v.empty?)
      end

      def accessible_title
        return opts[:title].to_s if present?(opts[:title])

        names = (@entries || []).filter_map { |e| e.name unless e.name.to_s.empty? }
        names.empty? ? TITLES[@type] : "#{TITLES[@type]} of #{names.first(6).join(', ')}"
      end

      def palette
        colors = Array(opts[:colors]).flatten.compact.map(&:to_s)
        colors.empty? ? Theme.resolve(theme).palette : colors
      end

      def series_color(entry, index)
        entry.color&.to_s || palette[index % palette.length]
      end

      # Chartkick's per-series options fall back to the chart's (seriesOption).
      def series_option(entry, key)
        entry.options.key?(key) ? entry.options[key] : opts[key]
      end

      def xtype(no_datetime: false)
        forced = opts[:xtype]&.to_s
        return forced if %w[number datetime string].include?(forced)
        return "string" if opts[:discrete]

        Series.detect_xtype(@entries, no_datetime: no_datetime, xmin: opts[:xmin], xmax: opts[:xmax])
      end

      def legend_loc(default_visible)
        legend = opts.key?(:legend) ? opts[:legend] : default_visible
        return nil if legend.nil? || legend == false

        LEGEND_LOCS.fetch(legend.to_s.downcase, :top_inline)
      end

      def apply_legend(ax, default_visible: !@single)
        loc = legend_loc(default_visible)
        loc ? ax.legend(true, loc: loc) : ax.legend(false)
      end

      def value_formatter(byte_scale = nil)
        return nil unless Format.any?(opts)

        o = opts
        ->(v) { Format.format_value(v, o, axis: true, byte_scale: byte_scale) }
      end

      def value_label_formatter(byte_scale = nil)
        o = opts
        ->(v) { Format.format_value(v, o, axis: false, byte_scale: byte_scale) }
      end

      # min defaults to 0 when no value is negative; min: nil lets the axis decide.
      def value_limits(values, totals = values)
        finite = (values + totals).compact.select { |v| v.to_f.finite? }
        min = if opts.key?(:min) then opts[:min]
              elsif finite.none?(&:negative?) then 0
              end
        [min.nil? ? nil : min.to_f, opts[:max].nil? ? nil : opts[:max].to_f]
      end

      # Byte axes step in halves of the largest 1024 power (chartkick's stepSize), at most ~4 ticks.
      def byte_ticks(lo, hi, scale)
        lo = [lo, 0.0].min
        step = scale / 2.0
        step *= 2 while (hi - lo) / step > 4
        first = (lo / step).floor
        last = [(hi / step).ceil, first + 1].max
        (first..last).map { |i| i * step }
      end

      def apply_value_axis(ax, axis, values, totals = values)
        lo, hi = value_limits(values, totals)
        scale = opts[:bytes] ? Format.byte_scale(values + totals) : nil
        fmt = value_formatter(scale)
        if axis == :y
          ax.yformatter = fmt if fmt
        elsif fmt
          ax.xformatter = fmt
        end
        if scale
          finite = (values + totals).compact.map(&:to_f).select(&:finite?)
          ticks = byte_ticks(lo || finite.min || 0.0, hi || finite.max || 1.0, scale)
          axis == :y ? ax.set_yticks(ticks) : ax.set_xticks(ticks)
          lo ||= ticks.first
          hi ||= ticks.last
        end
        axis == :y ? ax.set_ylim(lo, hi) : ax.set_xlim(lo, hi)
      end

      def nan(v)
        v.nil? ? Float::NAN : v.to_f
      end

      # --- line / area -------------------------------------------------------

      def build_line(ax, area:)
        xt = xtype
        names = @entries.map(&:name)
        all_values = []
        totals = []
        stacked = opts[:stacked] && opts[:stacked] != false

        if xt == "number" && !stacked
          @entries.each_with_index do |e, i|
            pts = e.data.filter_map { |x, y| (xv = Series.number(x)) && [xv, Series.number(y)] }.sort_by(&:first)
            ys = pts.map(&:last)
            all_values.concat(ys)
            draw_line(ax, e, i, pts.map(&:first), ys.map { |v| nan(v) }, nil, area: area, label: names[i])
          end
        else
          keys, rows = Series.align(@entries, xt)
          xs = x_positions(ax, keys, xt)
          base = Array.new(keys.length, 0.0)
          rows.each_with_index do |row, i|
            all_values.concat(row)
            if stacked
              tops = row.each_with_index.map { |v, j| base[j] + (v || 0.0) }
              draw_line(ax, @entries[i], i, xs, tops, area ? base.dup : nil, area: area, label: names[i])
              totals.concat(tops)
              base = tops
            else
              draw_line(ax, @entries[i], i, xs, row.map { |v| nan(v) }, nil, area: area, label: names[i])
            end
          end
        end

        apply_value_axis(ax, :y, all_values, totals)
        apply_x_limits(ax, xt)
        apply_legend(ax)
      end

      def x_positions(ax, keys, xt)
        case xt
        when "datetime"
          times = keys.map { |k| Series.to_time(k) }
          if times.all? { |t| t.is_a?(::Date) && !t.is_a?(::DateTime) }
            times
          else
            times.map { |t| t.is_a?(::Date) && !t.is_a?(::DateTime) ? ::Time.utc(t.year, t.month, t.day) : t }
          end
        when "number"
          keys.map { |k| Series.number(k) || Float::NAN }
        else
          positions = (0...keys.length).map(&:to_f)
          ax.set_xticks(positions, category_labels(keys, 24))
          ax.x_margin = 0.04
          positions
        end
      end

      def apply_x_limits(ax, xt)
        xmin = opts[:xmin]
        xmax = opts[:xmax]
        return if xmin.nil? && xmax.nil?

        case xt
        when "datetime" then ax.set_xlim(xmin && Series.to_time(xmin), xmax && Series.to_time(xmax))
        when "number" then ax.set_xlim(xmin&.to_f, xmax&.to_f)
        end
      end

      # Chart.js dataset options that have an rbplot equivalent.
      def dataset_style(entry)
        style = {}
        [opts[:dataset], entry.options[:library], entry.options[:dataset]].each do |ds|
          next unless ds.is_a?(Hash)

          ds = ds.to_h { |k, v| [k.to_s, v] }
          style[:linewidth] = ds["borderWidth"].to_f if ds["borderWidth"]
          style[:markersize] = ds["pointRadius"].to_f if ds["pointRadius"]
          style[:linestyle] = :dashed if ds["borderDash"].is_a?(Array) && !ds["borderDash"].empty?
          style[:smooth] = false if ds.key?("tension") && ds["tension"].to_f.zero?
          style[:color] = ds["borderColor"].to_s if ds["borderColor"].is_a?(String)
        end
        style
      end

      def draw_line(ax, entry, index, xs, ys, base, area:, label:)
        style = dataset_style(entry)
        color = style[:color] || series_color(entry, index)
        curve = series_option(entry, :curve)
        smooth = style.key?(:smooth) ? style[:smooth] : curve != false
        points = series_option(entry, :points)
        n = ys.count { |v| v.finite? }
        markers = if points == false || style[:markersize]&.zero? then false
                  elsif points == true then true
                  else n <= MAX_POINTS_WITH_MARKERS && !area
                  end
        lw = style[:linewidth] || 2.2
        label = label.to_s.empty? ? nil : label
        if area
          ax.fill_between(xs, ys, base || 0.0, color: color, alpha: 0.22, linewidth: lw, smooth: smooth,
                                               label: label, gradient: base ? false : :auto)
          ax.plot(xs, ys, color: color, linestyle: :none, marker: :solid_circle, markersize: 3.6, tooltips: true) if markers
        else
          ax.plot(xs, ys, color: color, linewidth: lw, smooth: smooth, label: label,
                          linestyle: style[:linestyle] || :solid,
                          marker: markers ? :solid_circle : nil,
                          markersize: markers ? (style[:markersize] || 3.6) : nil)
        end
      end

      # --- column / bar -----------------------------------------------------------

      def category_labels(keys, max_len)
        if !keys.empty? && keys.all? { |k| Series.date_like?(k) }
          times = keys.map { |k| Series.to_time(k) }
          if times.none?(&:nil?)
            unit = Series.time_unit(times)
            years = times.map(&:year).uniq.length > 1 ? 1 : 0
            return times.map { |t| Series.date_label(t, unit, span_years: years) }
          end
        end
        keys.map do |k|
          s = k.is_a?(Numeric) ? Format.js_number(k) : k.to_s
          s.length > max_len ? "#{s[0, max_len - 1]}…" : s
        end
      end

      # Shortens labels on the left of horizontal bars and timelines to fit the
      # space rbplot leaves for y tick labels.
      def fit_labels(labels)
        size = Theme.resolve(theme).tick_size
        room = [@width * 0.36, 150.0].min - 14.0
        labels.map do |label|
          next label if TextMetrics.width(label, size: size) <= room

          cut = label.dup
          cut = cut[0...-1] while cut.length > 1 && TextMetrics.width("#{cut.rstrip}…", size: size) > room
          "#{cut.rstrip}…"
        end
      end

      def build_bars(ax, horizontal:)
        xt = xtype(no_datetime: true)
        keys, rows = Series.align(@entries, xt)
        n = keys.length
        # Horizontal bars count down from n so the first category is on top (and no bar sits on y = 0).
        positions = horizontal ? (0...n).map { |i| (n - i).to_f } : (0...n).map(&:to_f)
        labels = category_labels(keys, horizontal ? 60 : 22)
        labels = fit_labels(labels) if horizontal
        stacked = opts[:stacked] && opts[:stacked] != false
        nseries = rows.length
        group = 0.78
        width = stacked || nseries == 1 ? 0.68 : group / nseries
        value_fmt = opts[:data_labels] ? value_label_formatter : nil
        pos_base = Array.new(n, 0.0)
        neg_base = Array.new(n, 0.0)
        totals = []

        rows.each_with_index do |row, i|
          e = @entries[i]
          vals = row.map { |v| nan(v) }
          color = if nseries == 1 && @single && !e.color && Array(opts[:colors]).length > 1
                    palette
                  else
                    series_color(e, i)
                  end
          if stacked
            bottoms = vals.each_with_index.map { |v, j| v.finite? && v.negative? ? neg_base[j] : pos_base[j] }
            vals.each_with_index do |v, j|
              next unless v.finite?

              v.negative? ? neg_base[j] += v : pos_base[j] += v
            end
            pos = positions
          else
            offset = nseries == 1 ? 0.0 : (i - (nseries - 1) / 2.0) * width
            offset = -offset if horizontal
            pos = positions.map { |p| p + offset }
            bottoms = 0.0
          end
          label = e.name.to_s.empty? ? nil : e.name
          bar_width = stacked || nseries == 1 ? width : width * 0.9
          if horizontal
            ax.barh(pos, vals, height: bar_width, left: bottoms, color: color, label: label, alpha: 0.95,
                               show_values: !value_fmt.nil?, value_fmt: value_fmt)
          else
            ax.bar(pos, vals, width: bar_width, bottom: bottoms, color: color, label: label, alpha: 0.95,
                              show_values: !value_fmt.nil?, value_fmt: value_fmt)
          end
        end
        totals = pos_base + neg_base if stacked

        if horizontal
          ax.set_yticks(positions, labels)
          ax.grid(true, axis: :x)
        else
          ax.set_xticks(positions, labels)
          ax.xtick_rotation = 35 if rotate_labels?(labels)
        end
        apply_value_axis(ax, horizontal ? :x : :y, rows.flatten, totals)
        apply_legend(ax)
      end

      def rotate_labels?(labels)
        return false if labels.length < 2

        widest = TextMetrics.max_width(labels, size: Theme.resolve(theme).tick_size)
        slot = (@width - 90.0) / labels.length
        widest > slot * 1.6 && labels.length <= 40
      end

      # --- pie ----------------------------------------------------------------

      def build_pie(ax)
        pairs = @pairs.filter_map { |k, v| (n = Series.number(v)) && [k.to_s, n] }
        colors = palette
        ax.pie(pairs.to_h { |k, v| [k, v] }, colors: colors, donut: opts[:donut] ? 0.55 : 0.0)
        loc = legend_loc(true)
        loc = :outside_right if loc == :upper_left
        loc ? ax.legend(true, loc: loc) : ax.legend(false)
      end

      # --- scatter --------------------------------------------------------------

      def build_scatter(ax)
        values = []
        @entries.each_with_index do |e, i|
          pts = e.data.filter_map do |x, y|
            xv = Series.number(x)
            yv = Series.number(y)
            [xv, yv] if xv && yv
          end
          values.concat(pts.map(&:last))
          label = e.name.to_s.empty? ? nil : e.name
          ax.scatter(pts.map(&:first), pts.map(&:last), color: series_color(e, i), label: label, s: 5.0, alpha: 0.85)
        end
        if opts[:thousands] || opts[:decimal]
          num = opts.slice(:thousands, :decimal)
          ax.xformatter = ->(v) { Format.format_value(v, num, axis: true) }
        end
        apply_value_axis(ax, :y, values)
        apply_x_limits(ax, "number")
        apply_legend(ax)
      end

      # --- geo ------------------------------------------------------------------

      def build_geo(ax)
        values = @pairs.filter_map { |k, v| (n = Series.number(v)) && [GEO_ALIASES.fetch(k.to_s.downcase, k.to_s), n] }.to_h
        cmap = opts[:colors].is_a?(Symbol) || (opts[:colors].is_a?(String) && Color::COLORMAPS.key?(opts[:colors].to_sym)) ? opts[:colors].to_sym : :greens
        legend = opts.key?(:legend) ? opts[:legend] : true
        ax.choropleth(values, map: opts[:map] || :world, cmap: opts[:cmap] || cmap, colorbar: legend != false,
                              format: value_label_formatter)
      end

      # --- timeline -------------------------------------------------------------

      def build_timeline(ax)
        lanes = []
        bars = Hash.new { |h, k| h[k] = [] }
        @rows.each do |row|
          next if row.length < 3

          lane = row[0].to_s
          lanes << lane unless lanes.include?(lane)
          t0 = Series.to_time(row[-2])
          t1 = Series.to_time(row[-1])
          next unless t0 && t1

          bars[lane] << [t0, Scale::DateTime.to_epoch(t1) - Scale::DateTime.to_epoch(t0), row.length > 3 ? row[1].to_s : nil]
        end
        n = lanes.length
        lanes.each_with_index do |lane, i|
          y = (n - i).to_f
          spans = bars[lane].map { |t0, w, _| [t0, w] }
          labels = bars[lane].map(&:last)
          ax.broken_barh(spans, [y - 0.32, 0.64], color: palette[i % palette.length],
                                                  bar_labels: labels.any? ? labels : nil, rx: 3.0, alpha: 0.95)
        end
        ax.set_yticks((0...n).map { |i| (n - i).to_f }, fit_labels(lanes))
        ax.grid(true, axis: :x)
        ax.y_margin = 0.04
        ax.legend(false)
      end
    end
  end
end
