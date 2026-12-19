# frozen_string_literal: true

require_relative "../primitives"
require_relative "../advanced_primitives"
require_relative "../saas_primitives"
require_relative "../statistical_extras"
require_relative "../projection_3d"
require_relative "../datashade"
require_relative "../network"
require_relative "../../color"
require_relative "../../data"
require_relative "../../scale"

module Rbplot
  class Axes
    # Idiomatic Ruby & Matplotlib-compatible plotting DSL mixed into Axes.
    # Supports positional `(x, y)` arrays, Rails Hashes (`{ Date => val }`), and
    # tidy DataFrame/ActiveRecord calls (`ax.scatter(df, x: :age, y: :ltv, hue: :plan)`).
    module PlottingDSL
      # Line plot: accepts `plot(x, y, "r--o")`, `plot(y)`, `plot({ date => val })`,
      # or tidy `plot(records, x: :date, y: :mrr, hue: :tier, smooth: true, downsample: :lttb)`.
      def plot(x_or_y, y_vals = nil, fmt = nil,
               x: nil, y: nil, hue: nil,
               color: :default, line_color: :default,
               linewidth: :default, line_width: :default, lw: :default,
               linestyle: :default, line_type: :default, ls: :default,
               marker: :default, marker_type: :default,
               markersize: :default, marker_size: :default, ms: :default,
               markercolor: :default, marker_color: :default,
               step: nil, smooth: false, downsample: :auto,
               alpha: 1.0, label: nil, zorder: 3, tooltips: true, tooltip: nil, href: nil)
        if x && y && hue
          return Data.group_by_hue(x_or_y, x: x, y: y, hue: hue).map do |group_label, cols|
            plot(cols[:x], cols[:y], fmt,
                 linewidth: linewidth, line_width: line_width, lw: lw,
                 linestyle: linestyle, line_type: line_type, ls: ls,
                 marker: marker, marker_type: marker_type,
                 markersize: markersize, marker_size: marker_size, ms: ms,
                 step: step, smooth: smooth, downsample: downsample,
                 alpha: alpha, label: group_label, zorder: zorder, tooltips: tooltips)
          end
        end

        if y_vals.is_a?(String) && fmt.nil?
          fmt = y_vals
          y_vals = nil
        end

        parsed_fmt = Artist::StyleParser.parse_fmt(fmt)
        norm = Data.normalize_xy(x_or_y, y_vals, x_col: x, y_col: y)
        apply_data_axis_hints!(norm) unless polar?

        resolved_color = first_present(color, line_color, parsed_fmt[:color]) || next_color
        resolved_lw = first_present(linewidth, line_width, lw) || theme.line_width
        resolved_ls = first_present(linestyle, line_type, ls, parsed_fmt[:linestyle]) || :solid
        resolved_ms = first_present(markersize, marker_size, ms)
        resolved_marker = first_present(marker, marker_type, parsed_fmt[:marker])
        if resolved_marker.nil? && (!resolved_ms.nil? || (markercolor != :default && !markercolor.nil?) || (marker_color != :default && !marker_color.nil?))
          resolved_marker = :solid_circle
        end
        resolved_mc = first_present(markercolor, marker_color) || resolved_color

        artist = Artist::Line2D.new(
          norm[:x], norm[:y],
          color: resolved_color, linewidth: resolved_lw, linestyle: resolved_ls,
          marker: resolved_marker, markersize: resolved_ms ? normalize_marker_px(resolved_ms) : nil,
          markercolor: resolved_mc, step: step, smooth: smooth, downsample: downsample,
          alpha: alpha, label: label, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end
      alias line plot
      alias line! plot

      def step(x_or_y, y_vals = nil, fmt = nil, where: :post, **opts)
        plot(x_or_y, y_vals, fmt, step: where, **opts)
      end

      def fill(x_or_y, y_vals = nil, color: :default, edgecolor: nil, linewidth: 1.8,
               alpha: 0.24, label: nil, zorder: 2)
        norm = Data.normalize_xy(x_or_y, y_vals)
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::FillSeries.new(
          norm[:x], norm[:y],
          color: resolved_color, edgecolor: edgecolor, linewidth: linewidth,
          alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      # Scatter plot supporting positional `(x, y)` or tidy `scatter(df, x: :a, y: :b, hue: :group, size: :weight, point_labels: :name)`.
      def scatter(x_or_y, y_vals = nil,
                  x: nil, y: nil, hue: nil,
                  color: :default, marker_color: :default, c: nil,
                  cmap: nil, vmin: nil, vmax: nil,
                  s: :default, size: :default, marker_size: :default,
                  marker: :default, marker_type: :default,
                  edgecolor: nil, edgewidth: 0.7, alpha: :auto,
                  label: nil, zorder: 3, tooltips: true,
                  point_labels: nil, repel: true, label_size: 9.5, rasterize: :auto, tooltip: nil, href: nil,
                  aggregate: :auto)
        if x && y && hue
          size_col = (size.is_a?(Symbol) && size != :default) || size.is_a?(String) ? size : nil
          label_col = point_labels.is_a?(Symbol) || point_labels.is_a?(String) ? point_labels : nil
          rows = label_col ? Data.to_rows(x_or_y) : nil
          return Data.group_by_hue(x_or_y, x: x, y: y, hue: hue, size: size_col).map do |group_label, cols|
            grp_sizes = cols[:size] ? normalize_bubble_column(cols[:size]) : size
            grp_labels = if label_col && rows
                           rows.select { |r| (r[hue] || r[hue.to_sym] || r[hue.to_s]).to_s == group_label.to_s }
                               .map { |r| (r[label_col] || r[label_col.to_sym] || r[label_col.to_s]).to_s }
                         end
            scatter(cols[:x], cols[:y],
                    s: s, size: grp_sizes, marker_size: marker_size,
                    marker: marker, marker_type: marker_type,
                    edgecolor: edgecolor, edgewidth: edgewidth, alpha: alpha,
                    label: group_label, zorder: zorder, tooltips: tooltips,
                    point_labels: grp_labels, repel: repel, label_size: label_size,
                    rasterize: rasterize, aggregate: aggregate)
          end
        end

        if x && y && ((size.is_a?(Symbol) && size != :default) || size.is_a?(String))
          size_vals = Data.extract_columns(x_or_y, size)[size]
          size = normalize_bubble_column(size_vals)
        end

        resolved_point_labels = if x && y && (point_labels.is_a?(Symbol) || point_labels.is_a?(String))
                                  Data.extract_columns(x_or_y, point_labels)[point_labels]
                                else
                                  point_labels
                                end

        norm = Data.normalize_xy(x_or_y, y_vals, x_col: x, y_col: y)
        apply_data_axis_hints!(norm) unless polar?

        resolved_color = first_present(color, marker_color) || next_color
        raw_size = first_present(s, size, marker_size)
        resolved_size = if raw_size.is_a?(Array)
                          raw_size.map { |v| normalize_marker_px(v) }
                        elsif raw_size
                          normalize_marker_px(raw_size)
                        else
                          theme.marker_size
                        end
        resolved_marker = first_present(marker, marker_type) || :solid_circle

        artist = Artist::ScatterSeries.new(
          norm[:x], norm[:y],
          color: resolved_color, size: resolved_size, marker: resolved_marker,
          c: c, cmap: cmap || :viridis, vmin: vmin, vmax: vmax,
          edgecolor: edgecolor, edgewidth: edgewidth, alpha: auto_scatter_alpha(alpha, norm[:x].length),
          label: label, zorder: zorder, tooltips: tooltips,
          point_labels: resolved_point_labels, repel: repel, label_size: label_size,
          rasterize: rasterize, aggregate: aggregate, density_cmap: c.nil? ? cmap : nil,
          alpha_auto: alpha == :auto || alpha.nil?
        )
        @series << artist
        artist
      end
      alias scatter! scatter

      # Default scatter opacity: solid for small sets, fading as points pile up so
      # dense regions read as density instead of a saturated blob.
      def auto_scatter_alpha(alpha, n)
        return alpha.to_f unless alpha == :auto || alpha.nil?
        return 0.88 if n <= 500

        (0.88 * Math.sqrt(500.0 / n)).clamp(0.06, 0.88).round(3)
      end

      def bar(x_or_values, values = nil, x: nil, y: nil,
              color: :default, bar_color: :default,
              width: :default, bar_width: :default, bar_gap: :default,
              bottom: 0.0,
              edgecolor: :default, bar_edge_color: :default, bar_edge: :default,
              edgewidth: 0.8, bar_edge_width: :default,
              alpha: 0.92, label: nil, zorder: 2, rx: 2.0, tooltips: true,
              show_values: false, value_fmt: nil, tooltip: nil, href: nil)
        norm = Data.normalize_categorical(x_or_values, values, x_col: x, y_col: y)
        positions = norm[:positions]
        if bar_gap != :default && !bar_gap.nil?
          bw = first_present(width, bar_width) || 1.0
          step_sz = bw.to_f + bar_gap.to_f
          positions = (0...norm[:values].length).map { |i| i * step_sz }
          resolved_width = bw.to_f
        else
          default_w = polar? ? (2.0 * Math::PI / [norm[:values].length, 1].max * 0.82) : 0.68
          resolved_width = first_present(width, bar_width) || default_w
        end
        if norm[:temporal] && !polar?
          # On a date axis width is a fraction of the gap between bars (default 0.8).
          gaps = positions.sort.each_cons(2).map { |p0, p1| p1 - p0 }.select(&:positive?).sort
          gap = gaps.empty? ? 86_400.0 : gaps[gaps.length / 2]
          frac = first_present(width, bar_width)
          resolved_width = gap * (frac ? frac.to_f.clamp(0.05, 1.0) : 0.8)
          apply_data_axis_hints!(norm)
        end

        if norm[:labels] && !polar?
          @custom_xticks = positions
          @custom_xticklabels = norm[:labels]
        end

        resolved_color = first_present(color, bar_color) || next_color
        edge_enabled = (bar_edge == :default) ? (edgecolor != :default || bar_edge_color != :default) : bar_edge
        resolved_ec = edge_enabled ? (first_present(edgecolor, bar_edge_color) || "#18181b") : nil
        resolved_ew = (bar_edge_width != :default && !bar_edge_width.nil?) ? [bar_edge_width.to_f, 0.8].max : edgewidth

        artist = Artist::BarSeries.new(
          positions, norm[:values],
          color: resolved_color, width: resolved_width, bottom: bottom,
          edgecolor: resolved_ec, edgewidth: resolved_ew, orientation: :vertical,
          alpha: alpha, label: label, zorder: zorder, rx: rx, tooltips: tooltips,
          show_values: show_values, value_fmt: value_fmt
        )
        @series << artist
        artist
      end
      alias bar! bar

      def barh(y_or_values, values = nil, x: nil, y: nil,
               color: :default, height: 0.68, left: 0.0,
               edgecolor: nil, edgewidth: 0.8, alpha: 0.92,
               label: nil, zorder: 2, rx: 2.0, tooltips: true,
               show_values: false, value_fmt: nil, tooltip: nil, href: nil)
        norm = Data.normalize_categorical(y_or_values, values, x_col: y, y_col: x)
        if norm[:labels]
          @custom_yticks = norm[:positions]
          @custom_yticklabels = norm[:labels]
        end

        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::BarSeries.new(
          norm[:positions], norm[:values],
          color: resolved_color, width: height, bottom: left,
          edgecolor: edgecolor, edgewidth: edgewidth, orientation: :horizontal,
          alpha: alpha, label: label, zorder: zorder, rx: rx, tooltips: tooltips,
          show_values: show_values, value_fmt: value_fmt
        )
        @series << artist
        artist
      end

      def stacked_bar(data, labels: nil, categories: nil,
                      colors: :default, bar_colors: :default,
                      width: :default, bar_width: :default,
                      gap: :default, bar_gap: :default,
                      edgecolor: :default, bar_edge_color: :default, bar_edge: :default,
                      edgewidth: 0.8, bar_edge_width: :default,
                      alpha: 0.92, zorder: 2, tooltips: true)
        rows = data.is_a?(Hash) ? (labels ||= data.keys; data.values) : data
        resolved_colors = first_present(colors, bar_colors) || theme.palette
        resolved_width = first_present(width, bar_width) || 0.72
        resolved_gap = first_present(gap, bar_gap) || 0.28
        edge_enabled = (bar_edge == :default) ? (edgecolor != :default || bar_edge_color != :default) : bar_edge
        resolved_ec = edge_enabled ? (first_present(edgecolor, bar_edge_color) || "#18181b") : nil
        resolved_ew = (bar_edge_width != :default && !bar_edge_width.nil?) ? [bar_edge_width.to_f, 0.8].max : edgewidth

        if categories
          step_sz = resolved_width.to_f + resolved_gap.to_f
          @custom_xticks = (0...categories.length).map { |i| i * step_sz }
          @custom_xticklabels = categories.map(&:to_s)
        end

        artist = Artist::StackedBarSeries.new(
          rows, colors: resolved_colors, labels: labels, width: resolved_width, gap: resolved_gap,
          edgecolor: resolved_ec, edgewidth: resolved_ew, alpha: alpha, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end
      alias stacked_bar! stacked_bar

      def stacked_bar_z(data, labels: nil, categories: nil,
                        colors: :default, bar_colors: :default,
                        width: :default, bar_width: :default,
                        gap: :default, bar_gap: :default,
                        edgecolor: :default, bar_edge_color: :default, bar_edge: :default,
                        edgewidth: 0.8, bar_edge_width: :default,
                        alpha: 0.92, zorder: 2, tooltips: true)
        rows = data.is_a?(Hash) ? (labels ||= data.keys; data.values) : data
        resolved_colors = first_present(colors, bar_colors) || theme.palette
        resolved_width = first_present(width, bar_width) || 0.72
        resolved_gap = first_present(gap, bar_gap) || 0.28
        edge_enabled = (bar_edge == :default) ? (edgecolor != :default || bar_edge_color != :default) : bar_edge
        resolved_ec = edge_enabled ? (first_present(edgecolor, bar_edge_color) || "#18181b") : nil
        resolved_ew = (bar_edge_width != :default && !bar_edge_width.nil?) ? [bar_edge_width.to_f, 0.8].max : edgewidth

        if categories
          step_sz = resolved_width.to_f + resolved_gap.to_f
          @custom_xticks = (0...categories.length).map { |i| i * step_sz }
          @custom_xticklabels = categories.map(&:to_s)
        end

        artist = Artist::StackedBarZSeries.new(
          rows, colors: resolved_colors, labels: labels, width: resolved_width, gap: resolved_gap,
          edgecolor: resolved_ec, edgewidth: resolved_ew, alpha: alpha, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end
      alias stacked_bar_z! stacked_bar_z

      #   ax.hist(values, bins: 30)
      #   ax.hist(Order.all, column: :total)   # counted in the database (Rbplot::SQL)
      def hist(values, bins: :auto, range: nil, density: false, cumulative: false,
               color: :default, edgecolor: nil, edgewidth: 1.0,
               alpha: 0.85, label: nil, zorder: 2, tooltips: true, column: nil)
        resolved_color = (color == :default || color.nil?) ? next_color : color
        resolved_edge = edgecolor.nil? ? theme.axes_facecolor : edgecolor
        binned = SQL.histogram(values, column, bins: bins, range: range) if column && SQL.relation?(values)
        self.xlabel ||= column.to_s.tr("_", " ").capitalize if binned
        artist = Artist::HistogramSeries.new(
          values, color: resolved_color, bins: bins, range: range, density: density,
          cumulative: cumulative, edgecolor: resolved_edge, edgewidth: edgewidth,
          alpha: alpha, label: label, zorder: zorder, tooltips: tooltips, binned: binned
        )
        @series << artist
        artist
      end
      alias histogram hist

      def fill_between(x_or_hash, y1 = nil, y2 = 0.0, x: nil, y: nil,
                       color: :default, edgecolor: nil, linewidth: 1.6,
                       alpha: 0.24, gradient: :auto, smooth: false, label: nil, zorder: 1)
        norm = Data.normalize_xy(x_or_hash, y1, x_col: x, y_col: y)
        apply_data_axis_hints!(norm) unless polar?
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::AreaSeries.new(
          norm[:x], norm[:y], y2, color: resolved_color, edgecolor: edgecolor,
          linewidth: linewidth, alpha: alpha, gradient: gradient, smooth: smooth,
          label: label, zorder: zorder
        )
        @series << artist
        artist
      end
      alias area fill_between

      #   ax.boxplot({ "a" => [...], "b" => [...] })
      #   ax.boxplot(Order.all, column: :total, by: :plan)   # quantiles in the database
      def boxplot(datasets, labels: nil, positions: nil, color: :default,
                  median_color: "#d97706", edgecolor: nil, width: 0.45,
                  whis: 1.5, showfliers: true, alpha: 0.85, zorder: 3, column: nil, by: nil)
        stats = nil
        if column && SQL.relation?(datasets)
          groups = SQL.box_stats(datasets, column, by: by, whis: whis)
          stats = groups.map(&:last)
          labels ||= by ? groups.map { |k, _| k.to_s } : nil
          datasets = []
          self.ylabel ||= column.to_s.tr("_", " ").capitalize
        elsif datasets.is_a?(Hash)
          labels ||= datasets.keys.map(&:to_s)
          datasets = datasets.values
        end
        resolved_color = (color == :default || color.nil?) ? theme.palette : color
        resolved_edge = edgecolor || theme.axis_color
        artist = Artist::BoxPlotSeries.new(
          datasets, positions: positions, color: resolved_color, median_color: median_color,
          edgecolor: resolved_edge, width: width, whis: whis, showfliers: showfliers,
          alpha: alpha, zorder: zorder, stats: stats
        )
        if labels
          @custom_xticks = artist.positions
          @custom_xticklabels = labels.map(&:to_s)
        end
        @series << artist
        artist
      end

      def candlestick(open_vals, high_vals, low_vals, close_vals,
                      x: nil, width: :default, bar_width: :default,
                      gap: :default, bar_gap: :default,
                      up_color: :default, down_color: :default,
                      up_line_color: :default, down_line_color: :default,
                      alpha: 0.95, label: nil, zorder: 3, tooltips: true)
        @xscale = Scale::DateTime.new if x && Data.to_array(x).all? { |v| Scale::DateTime.temporal?(v) }
        artist = Artist::CandlestickSeries.new(
          open_vals, high_vals, low_vals, close_vals, x: x,
          width: first_present(width, bar_width) || 0.65,
          gap: first_present(gap, bar_gap) || 0.35,
          up_color: first_present(up_color) || "#15803d",
          down_color: first_present(down_color) || "#be123c",
          up_line_color: first_present(up_line_color) || "#14532d",
          down_line_color: first_present(down_line_color) || "#881337",
          alpha: alpha, label: label, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end
      alias candlestick! candlestick

      def errorbar(x_vals, y_vals, yerr: nil, xerr: nil, color: :default, ecolor: nil,
                   linewidth: 1.8, elinewidth: 1.3, capsize: 4.0,
                   marker: :solid_circle, markersize: 4.5, linestyle: :solid,
                   alpha: 1.0, label: nil, zorder: 3)
        norm = Data.normalize_xy(x_vals, y_vals)
        apply_data_axis_hints!(norm) unless polar?
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::ErrorBarSeries.new(
          norm[:x], norm[:y], yerr: yerr, xerr: xerr, color: resolved_color, ecolor: ecolor,
          linewidth: linewidth, elinewidth: elinewidth, capsize: capsize, marker: marker,
          markersize: markersize, linestyle: linestyle, alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      def heatmap(matrix, cmap: :viridis, vmin: nil, vmax: nil,
                  xticklabels: nil, yticklabels: nil,
                  annotate: false, fmt: :auto, colorbar: true,
                  colorbar_label: nil, alpha: 1.0, zorder: 1)
        artist = Artist::HeatmapSeries.new(
          matrix, cmap: cmap, vmin: vmin, vmax: vmax,
          annotate: annotate, fmt: fmt, alpha: alpha, zorder: zorder
        )
        @x_margin = 0.0
        @y_margin = 0.0
        @grid_override = { visible: false }

        @custom_xticks = (0...artist.ncols).map(&:to_f)
        @custom_xticklabels = xticklabels ? xticklabels.map(&:to_s) : (0...artist.ncols).map(&:to_s)
        @custom_yticks = (0...artist.nrows).map(&:to_f)
        @custom_yticklabels = yticklabels ? yticklabels.map(&:to_s).reverse : (0...artist.nrows).map(&:to_s).reverse

        if colorbar
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap,
                               vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end
      alias imshow heatmap

      def pie(values_or_hash, labels: nil, colors: :default, donut: 0.0,
              explode: nil, startangle: 90.0, autopct: "%1.0f%%",
              edgecolor: nil, edgewidth: 1.5, alpha: 0.95)
        if values_or_hash.is_a?(Hash)
          labels ||= values_or_hash.keys.map(&:to_s)
          values = values_or_hash.values
        else
          values = values_or_hash
        end
        resolved_colors = (colors == :default || colors.nil?) ? theme.palette : colors
        resolved_edge = edgecolor || theme.axes_facecolor
        artist = Artist::PieSeries.new(
          values, labels: labels, colors: resolved_colors, donut: donut,
          explode: explode, startangle: startangle, autopct: autopct,
          edgecolor: resolved_edge, edgewidth: edgewidth, alpha: alpha
        )
        @series << artist
        artist
      end

      # --- Advanced Matplotlib & Seaborn Plot Types ---

      def contourf(x_or_z, y_vals = nil, z_vals = nil, levels: 10, cmap: :viridis, vmin: nil, vmax: nil,
                   colorbar: true, colorbar_label: nil, alpha: 0.94, zorder: 1)
        if y_vals.nil? && z_vals.nil?
          z_vals = x_or_z
          x_or_z = nil
        end
        artist = Artist::ContourfSeries.new(x_or_z, y_vals, z_vals, levels: levels, cmap: cmap,
                                            vmin: vmin, vmax: vmax, alpha: alpha, zorder: zorder)
        @x_margin = 0.0
        @y_margin = 0.0
        if colorbar
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap,
                               vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end

      def contour(x_or_z, y_vals = nil, z_vals = nil, levels: 8, colors: nil, cmap: :viridis, linewidths: 1.15,
                  clabel: false, fmt: "%.1f", vmin: nil, vmax: nil, alpha: 0.92, zorder: 2)
        if y_vals.nil? && z_vals.nil?
          z_vals = x_or_z
          x_or_z = nil
        end
        artist = Artist::ContourSeries.new(x_or_z, y_vals, z_vals, levels: levels, colors: colors, cmap: cmap,
                                           linewidths: linewidths, clabel: clabel, fmt: fmt,
                                           vmin: vmin, vmax: vmax, alpha: alpha, zorder: zorder)
        @x_margin = 0.0
        @y_margin = 0.0
        @series << artist
        artist
      end

      def violinplot(datasets, labels: nil, positions: nil, color: :default, edgecolor: nil,
                     median_color: "#ffffff", width: 0.68, bw: :silverman,
                     showmedians: true, showextrema: true, showbox: true, alpha: 0.55, zorder: 3)
        if datasets.is_a?(Hash)
          labels ||= datasets.keys.map(&:to_s)
          datasets = datasets.values
        end
        resolved_color = (color == :default || color.nil?) ? theme.palette : color
        artist = Artist::ViolinPlotSeries.new(
          datasets, positions: positions, color: resolved_color, edgecolor: edgecolor,
          median_color: median_color, width: width, bw: bw,
          showmedians: showmedians, showextrema: showextrema, showbox: showbox,
          alpha: alpha, zorder: zorder
        )
        if labels
          @custom_xticks = artist.positions
          @custom_xticklabels = labels.map(&:to_s)
        end
        @series << artist
        artist
      end
      alias violin violinplot

      def kde(values, bw: :silverman, gridsize: 90, fill: true, rug: false,
              color: :default, linewidth: 2.2, alpha: 0.22, label: nil, zorder: 3)
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::KdeSeries.new(
          values, color: resolved_color, bw: bw, gridsize: gridsize, fill: fill, rug: rug,
          linewidth: linewidth, alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end
      alias density kde

      def rug(values, height: 0.045, color: :default, linewidth: 1.1, alpha: 0.65, label: nil, zorder: 4)
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::RugSeries.new(
          values, color: resolved_color, height: height, linewidth: linewidth,
          alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      # Datashader-style density image for very large data (see Artist::DatashadeSeries).
      #   ax.datashade(xs, ys)                         # millions of points
      #   ax.datashade(ts, values, kind: :line)        # many overlapping series (NaN breaks lines)
      #   how: :log (default) | :linear | :eq_hist
      #   ax.datashade(Ride.all, x: :lng, y: :lat)    # binned in the database (Rbplot::SQL)
      def datashade(x_vals, y_vals = nil, kind: :points, how: :log, cmap: :viridis, spread: 0,
                    colorbar: false, colorbar_label: "Count", label: nil, alpha: 1.0, zorder: 2, x: nil, y: nil)
        sql = SQL.relation?(x_vals) && x && y ? { relation: x_vals, x: x, y: y } : nil
        raise InvalidDataError, "datashade needs x and y values (or a relation with x: and y: columns)" if sql.nil? && y_vals.nil?

        artist = Artist::DatashadeSeries.new(x_vals, y_vals, kind: kind, how: how, cmap: cmap, sql: sql,
                                                             spread: spread, label: label, alpha: alpha, zorder: zorder)
        if sql
          self.xlabel ||= x.to_s.tr("_", " ").capitalize
          self.ylabel ||= y.to_s.tr("_", " ").capitalize
        end
        @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap, vmin: 0, vmax: 1 } if colorbar
        @series << artist
        artist
      end

      def hexbin(x_vals, y_vals, c: nil, gridsize: 16, cmap: :viridis, mincnt: 1,
                 edgecolor: nil, edgewidth: 0.5, colorbar: true, colorbar_label: nil,
                 alpha: 0.95, zorder: 2, regular: false)
        artist = Artist::HexbinSeries.new(
          x_vals, y_vals, c: c, gridsize: gridsize, cmap: cmap, mincnt: mincnt,
          edgecolor: edgecolor, edgewidth: edgewidth, alpha: alpha, zorder: zorder, regular: regular
        )
        if colorbar
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap,
                               vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end

      def quiver(x_vals, y_vals, u_vals, v_vals, color: :default, cmap: nil, scale: nil, linewidth: 1.4,
                 colorbar: false, colorbar_label: nil, alpha: 0.92, label: nil, zorder: 3)
        resolved_color = cmap ? nil : ((color == :default || color.nil?) ? next_color : color)
        artist = Artist::QuiverSeries.new(
          x_vals, y_vals, u_vals, v_vals, color: resolved_color, cmap: cmap, scale: scale,
          linewidth: linewidth, alpha: alpha, label: label, zorder: zorder
        )
        if colorbar && cmap
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap,
                               vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end

      def streamplot(x_vals, y_vals, u_vals, v_vals, density: 1.0, color: :default, cmap: nil,
                     linewidth: 1.4, arrow_size: 1.0, colorbar: false, colorbar_label: nil,
                     alpha: 0.92, zorder: 3)
        resolved_color = cmap ? nil : ((color == :default || color.nil?) ? next_color : color)
        artist = Artist::StreamplotSeries.new(
          x_vals, y_vals, u_vals, v_vals, density: density, color: resolved_color, cmap: cmap,
          linewidth: linewidth, arrow_size: arrow_size, alpha: alpha, zorder: zorder
        )
        @x_margin = 0.0
        @y_margin = 0.0
        if colorbar && cmap
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap,
                               vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end

      def ridgeline(groups, labels: nil, colors: nil, cmap: nil, overlap: 0.55,
                    bw: :silverman, linewidth: 1.8, alpha: 0.78, zorder: 2)
        artist = Artist::RidgelineSeries.new(
          groups, labels: labels, colors: colors, cmap: cmap, overlap: overlap,
          bw: bw, linewidth: linewidth, alpha: alpha, zorder: zorder
        )
        @custom_yticks = artist.baselines
        @custom_yticklabels = artist.labels
        @grid_override = { visible: false }
        @series << artist
        artist
      end

      def stem(x_or_y, y_vals = nil, color: :default, baseline_color: nil, marker: :solid_circle,
               markersize: 5.0, linewidth: 1.6, bottom: 0.0, alpha: 1.0, label: nil,
               zorder: 3, tooltips: true)
        norm = Data.normalize_xy(x_or_y, y_vals)
        apply_data_axis_hints!(norm) unless polar?
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::StemSeries.new(
          norm[:x], norm[:y], color: resolved_color, baseline_color: baseline_color,
          marker: marker, markersize: markersize, linewidth: linewidth, bottom: bottom,
          alpha: alpha, label: label, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end

      def grouped_bar(data, categories: nil, labels: nil, colors: :default, width: 0.78,
                      inner_gap: 0.06, edgecolor: nil, edgewidth: 0.7, alpha: 0.92, rx: 2.0,
                      show_values: false, value_fmt: nil, zorder: 2, tooltips: true)
        rows = data.is_a?(Hash) ? (labels ||= data.keys.map(&:to_s); data.values) : data
        resolved_colors = (colors == :default || colors.nil?) ? theme.palette : colors
        if categories
          @custom_xticks = (0...categories.length).map(&:to_f)
          @custom_xticklabels = categories.map(&:to_s)
        end
        artist = Artist::GroupedBarSeries.new(
          rows, colors: resolved_colors, labels: labels, width: width, inner_gap: inner_gap,
          edgecolor: edgecolor, edgewidth: edgewidth, alpha: alpha, rx: rx,
          show_values: show_values, value_fmt: value_fmt, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end

      # Choropleth map: regions coloured by value.
      #   ax.choropleth({ "India" => 3.2, "BRA" => 2.1, "us" => 1.4 })          # world, by name or ISO code
      #   ax.choropleth({ "Kerala" => 96, "Bihar" => 70 }, map: :india)
      #   ax.choropleth(values, map: "districts.geojson", key: "district")   # or a .shp path
      #   ax.choropleth(values, map: :india, worldview: :ind)    # India's official boundaries
      #   ax.choropleth(values, detail: :medium)                 # after `rbplot maps install medium`
      def choropleth(values, map: :world, key: nil, projection: :auto, cmap: :viridis, vmin: nil, vmax: nil,
                     missing_color: nil, edgecolor: nil, edgewidth: 0.5, colorbar: true, colorbar_label: nil,
                     format: :auto, label: nil, zorder: 2, worldview: nil, detail: nil)
        proj = projection == :auto ? Geo.default_projection(map) : projection.to_sym
        raise InvalidStyleError, "projection must be one of #{Geo::PROJECTIONS.join(', ')}" unless Geo::PROJECTIONS.include?(proj)

        feats = Geo.features(map, key: key, worldview: worldview, detail: detail)
        artist = Artist::ChoroplethSeries.new(
          feats, values.is_a?(Hash) ? values : Data.to_rows(values).to_h { |r| [r.values[0], r.values[1]] },
          projection: proj, cmap: cmap, vmin: vmin, vmax: vmax, missing_color: missing_color,
          edgecolor: edgecolor, edgewidth: edgewidth, label: label, zorder: zorder, format: format
        )
        @geo_projection = proj
        map_axes!
        @colorbar_config = colorbar ? { visible: true, label: colorbar_label, cmap: artist.cmap, vmin: artist.vmin, vmax: artist.vmax } : { visible: false }
        @series << artist
        artist
      end

      # Points at longitude/latitude, projected to match a choropleth on the same axes
      # (or drawn on their own with a light world basemap when basemap: true).
      def geo_scatter(lons, lats, projection: nil, basemap: false, worldview: nil, detail: nil, **scatter_opts)
        proj = (projection || @geo_projection || :equal_earth).to_sym
        if basemap && @geo_projection.nil?
          choropleth({}, map: basemap == true ? :world : basemap, projection: proj, colorbar: false,
                         missing_color: theme.grid_color, worldview: worldview, detail: detail)
        end
        pts = Data.to_array(lons).zip(Data.to_array(lats)).map { |lon, lat| Geo.project(lon.to_f, lat.to_f, proj) }
        @geo_projection ||= proj
        map_axes!
        scatter(pts.map(&:first), pts.map(&:last), **scatter_opts)
      end

      def map_axes!
        set_aspect(:equal)
        grid(false)
        @hide_xticklabels = true
        @hide_yticklabels = true
        @spines.each_value { |s| s[:visible] = false }
        @custom_xticks = []
        @custom_yticks = []
        @x_margin = 0.01
        @y_margin = 0.01
      end
      private :map_axes!

      # Network graph.
      #   ax.network([["Ana", "Bo"], ["Bo", "Cy", 3.0]])            # [source, target, weight]
      #   ax.network({ "api" => %w[db cache], "web" => %w[api] }, directed: true)
      # Nodes are coloured by community (label propagation) and sized by degree.
      def network(edges, nodes: nil, directed: false, layout: :force, iterations: 250, seed: 7,
                  node_color: nil, node_size: :degree, labels: :auto, edge_color: nil, label: nil, zorder: 3)
        artist = Artist::NetworkSeries.new(
          edges, nodes: nodes, directed: directed, layout: layout, iterations: iterations, seed: seed,
                 palette: theme.palette, node_color: node_color, node_size: node_size, labels: labels,
                 edge_color: edge_color, label: label, zorder: zorder
        )
        map_axes!
        set_aspect(:auto) # a graph has no true aspect ratio: use the whole panel
        @series << artist
        artist
      end

      # LOESS smoother with an optional bootstrap confidence band.
      #   ax.smooth(x, y)                          # robust LOESS, 95% bootstrap band
      #   ax.smooth(x, y, frac: 0.3, ci: false)    # tighter fit, no band
      def smooth(x_vals, y_vals, frac: 0.5, ci: true, level: 0.95, n_boot: 120, seed: 42,
                 scatter: true, color: :default, label: nil, markersize: 3.2, linewidth: 2.4, grid: 80)
        xs = Data.to_array(x_vals)
        ys = Data.to_array(y_vals)
        resolved = (color == :default || color.nil?) ? next_color : color
        scatter(xs, ys, color: resolved, s: markersize, alpha: 0.35, tooltips: false) if scatter
        gx, gy = Stats.loess(xs, ys, frac: frac, grid: grid)
        if ci
          lower, upper = Stats.bootstrap_band(xs, ys, gx, n: n_boot, level: level, seed: seed) do |bx, by, grid_x|
            Stats.loess(bx, by, frac: frac, iterations: 1, at: grid_x).last
          end
          fill_between(gx, upper, lower, color: resolved, alpha: 0.16, linewidth: 0)
        end
        plot(gx, gy, color: resolved, linewidth: linewidth, label: label || "LOESS (frac #{frac})")
      end

      # Residuals of a least-squares line against x, with a zero reference line.
      def residplot(x_vals, y_vals, color: :default, label: "Residuals")
        xs = Data.to_array(x_vals).map(&:to_f)
        fit = Stats.linear_fit(xs, y_vals)
        axhline(0, color: theme.zero_line_color, linestyle: :dashed)
        scatter(xs, fit[:residuals], color: color, label: label)
        fit
      end

      # Curve from any fitted model that answers #predict (Rumale, or your own), over
      # the x range. Inputs are passed as a Numo::DFloat column when Numo is loaded,
      # else as an Array of one-element rows.
      def predict_curve(model, x_range, points: 120, color: :default, label: "Model", linewidth: 2.4)
        lo, hi = x_range.minmax.map(&:to_f)
        gx = Array.new(points) { |i| lo + (hi - lo) * i / (points - 1).to_f }
        input = defined?(::Numo::DFloat) ? ::Numo::DFloat.cast(gx.map { |v| [v] }) : gx.map { |v| [v] }
        gy = Data.to_array(model.predict(input)).flatten.map(&:to_f)
        plot(gx, gy, color: color, label: label, linewidth: linewidth)
      end

      def regplot(x_or_hash, y_vals = nil, x: nil, y: nil, order: 1, ci: true, scatter: true,
                  color: :default, line_color: nil, linewidth: 2.3, markersize: 4.2,
                  alpha: 0.78, label: nil, show_r2: false, zorder: 3)
        norm = Data.normalize_xy(x_or_hash, y_vals, x_col: x, y_col: y)
        apply_data_axis_hints!(norm) unless polar?
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::RegPlotSeries.new(
          norm[:x], norm[:y], order: order, ci: ci, scatter: scatter,
          color: resolved_color, line_color: line_color, linewidth: linewidth,
          markersize: markersize, alpha: alpha, label: label, zorder: zorder
        )
        if show_r2
          r2_str = format("R^2 = %.3f", artist.r_squared)
          artist.label = label ? "#{label} (#{r2_str})" : r2_str
        end
        @series << artist
        artist
      end

      def broken_barh(xranges, yrange, color: :default, edgecolor: nil, edgewidth: 0.8,
                      bar_labels: nil, alpha: 0.92, rx: 3.0, label: nil, zorder: 2, tooltips: true)
        @xscale = Scale::DateTime.new if xranges.any? { |s, _| Scale::DateTime.temporal?(s) }
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::BrokenBarhSeries.new(
          xranges, yrange, color: resolved_color, edgecolor: edgecolor, edgewidth: edgewidth,
          bar_labels: bar_labels, alpha: alpha, rx: rx, label: label, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end

      def ecdf(values, color: :default, complementary: false, linewidth: 2.2,
               alpha: 1.0, label: nil, zorder: 3)
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::EcdfSeries.new(
          values, color: resolved_color, complementary: complementary,
          linewidth: linewidth, alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      # --- Rails & SaaS Domain Charts ---

      def waterfall(data, labels: nil, total: true, total_label: "Total", start_is_total: true,
                    positive_color: "#0f766e", negative_color: "#be123c", total_color: "#334155",
                    width: 0.62, show_values: true, value_fmt: nil, alpha: 0.94, rx: 2.5,
                    zorder: 2, tooltips: true)
        artist = Artist::WaterfallSeries.new(
          data, labels: labels, total: total, total_label: total_label,
          start_is_total: start_is_total, positive_color: positive_color,
          negative_color: negative_color, total_color: total_color,
          width: width, show_values: show_values, value_fmt: value_fmt,
          alpha: alpha, rx: rx, zorder: zorder, tooltips: tooltips
        )
        @custom_xticks = (0...artist.labels.length).map(&:to_f)
        @custom_xticklabels = artist.labels
        @series << artist
        artist
      end

      #   holidays: :in (India's fixed national holidays), { date => "name" } or [dates]: outlined.
      def calendar_heatmap(date_counts, cmap: :greens, empty_color: nil, gap: 0.14, rx: 2.0,
                           colorbar: true, colorbar_label: nil, alpha: 0.96, zorder: 2, tooltips: true,
                           holidays: nil)
        artist = Artist::CalendarHeatmapSeries.new(
          date_counts, cmap: cmap, empty_color: empty_color, gap: gap, rx: rx,
          alpha: alpha, zorder: zorder, tooltips: tooltips, holidays: holidays
        )
        @x_margin = 0.0
        @y_margin = 0.0
        @grid_override = { visible: false }
        %i[top right bottom left].each { |s| spine(s, visible: false) }
        mticks, mlabels = artist.month_ticks
        @custom_xticks = mticks
        @custom_xticklabels = mlabels
        @custom_yticks = [1.0, 3.0, 5.0]
        @custom_yticklabels = %w[Fri Wed Mon]
        if colorbar
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap,
                               vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end

      def funnel(data, labels: nil, colors: nil, show_conversion: true,
                 alpha: 0.94, zorder: 2, tooltips: true)
        artist = Artist::FunnelSeries.new(
          data, labels: labels, colors: colors, show_conversion: show_conversion,
          alpha: alpha, zorder: zorder, tooltips: tooltips
        )
        @series << artist
        artist
      end

      # --- Pure-Ruby 3D Projection Plot Methods (`projection: :"3d"`) ---

      def plot3d(x_vals, y_vals, z_vals, color: :default, linewidth: 2.0, linestyle: :solid,
                 marker: nil, markersize: 3.6, alpha: 1.0, label: nil, zorder: 3)
        @projection = :"3d"
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::Projection3D::Line3DSeries.new(
          x_vals, y_vals, z_vals, color: resolved_color, linewidth: linewidth,
          linestyle: linestyle, marker: marker, markersize: markersize,
          alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      def scatter3d(x_vals, y_vals, z_vals, color: :default, c: nil, cmap: :viridis, s: 4.5,
                    marker: :solid_circle, depthshade: true, alpha: 0.9, label: nil, zorder: 3)
        @projection = :"3d"
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::Projection3D::Scatter3DSeries.new(
          x_vals, y_vals, z_vals, color: resolved_color, c: c, cmap: cmap, s: s,
          marker: marker, depthshade: depthshade, alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      def plot_surface(x_vals, y_vals, z_vals, cmap: :viridis, edgecolor: nil, edgewidth: 0.45,
                       shade: true, colorbar: true, colorbar_label: nil,
                       vmin: nil, vmax: nil, alpha: 0.94, zorder: 2)
        @projection = :"3d"
        artist = Artist::Projection3D::Surface3DSeries.new(
          x_vals, y_vals, z_vals, cmap: cmap, edgecolor: edgecolor, edgewidth: edgewidth,
          shade: shade, alpha: alpha, vmin: vmin, vmax: vmax, zorder: zorder
        )
        if colorbar
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap,
                               vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end

      def plot_wireframe(x_vals, y_vals, z_vals, color: :default, linewidth: 1.0,
                         rstride: 1, cstride: 1, alpha: 0.85, label: nil, zorder: 3)
        @projection = :"3d"
        resolved_color = (color == :default || color.nil?) ? next_color : color
        artist = Artist::Projection3D::Wireframe3DSeries.new(
          x_vals, y_vals, z_vals, color: resolved_color, linewidth: linewidth,
          rstride: rstride, cstride: cstride, alpha: alpha, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      # --- Modern Better-Than-Matplotlib Plots (SaaS, Executive & AI/ML Diagnostics) ---

      def sankey(flows, colors: nil, node_width: 16.0, node_pad: 14.0,
                 ribbon_alpha: 0.36, show_values: true, zorder: 2)
        artist = Artist::SankeySeries.new(
          flows, colors: colors, node_width: node_width, node_pad: node_pad,
          ribbon_alpha: ribbon_alpha, show_values: show_values, zorder: zorder
        )
        @series << artist
        artist
      end

      def treemap(data, colors: nil, cmap: nil, pad: 3.0, rx: 4.0, show_values: true, zorder: 2)
        artist = Artist::TreemapSeries.new(
          data, colors: colors, cmap: cmap, pad: pad, rx: rx, show_values: show_values, zorder: zorder
        )
        @series << artist
        artist
      end

      def cohort_heatmap(cohorts, period_prefix: "M", cmap: :blues, suffix: "%", zorder: 2)
        artist = Artist::CohortHeatmapSeries.new(
          cohorts, period_prefix: period_prefix, cmap: cmap, suffix: suffix, zorder: zorder
        )
        @series << artist
        artist
      end

      def bullet(metrics, color: nil, target_color: nil, zorder: 2)
        artist = Artist::BulletSeries.new(metrics, color: color, target_color: target_color, zorder: zorder)
        @series << artist
        artist
      end

      def fan_chart(x_vals, p50:, p10: nil, p25: nil, p75: nil, p90: nil, p99: nil,
                    bands: nil, color: :default, smooth: true, label: "p50 Median", zorder: 3)
        norm = Data.normalize_xy(x_vals, p50)
        apply_data_axis_hints!(norm) unless polar?
        resolved_color = (color == :default || color.nil?) ? next_color : color

        built_bands = []
        if bands
          bands.each do |b|
            built_bands << {
              low: b[:low].map(&:to_f), high: b[:high].map(&:to_f),
              alpha: b[:alpha] || 0.18, label: b[:label]
            }
          end
        else
          built_bands << { low: p10.map(&:to_f), high: p90.map(&:to_f), alpha: 0.14, label: "p10–p90" } if p10 && p90
          built_bands << { low: p25.map(&:to_f), high: p75.map(&:to_f), alpha: 0.28, label: "p25–p75" } if p25 && p75
        end

        artist = Artist::FanChartSeries.new(
          norm[:x], p50: norm[:y], bands: built_bands, p99: p99,
          color: resolved_color, smooth: smooth, label: label, zorder: zorder
        )
        @series << artist
        artist
      end

      # ML Confusion Matrix with optional row-normalization and accuracy summary.
      def confusion_matrix(matrix, labels: nil, normalize: false, cmap: :blues, colorbar: true)
        rows = Data.to_matrix(matrix)
        n = rows.length
        lbls = labels ? labels.map(&:to_s) : (0...n).map { |i| "Class #{i}" }
        display_mat = if normalize
                        rows.map do |r|
                          s = r.sum
                          s > 0 ? r.map { |v| (v / s * 100.0).round(1) } : r
                        end
                      else
                        rows
                      end
        fmt = normalize ? "%.1f%%" : "%.0f"
        artist = heatmap(display_mat, cmap: cmap, xticklabels: lbls, yticklabels: lbls,
                                      annotate: true, fmt: fmt, colorbar: colorbar,
                                      colorbar_label: normalize ? "Recall (%)" : "Count")
        @xlabel ||= "Predicted"
        @ylabel ||= "Actual"
        total = rows.flatten.sum
        if total > 0 && @subtitle.nil?
          correct = (0...n).sum { |i| rows[i][i].to_f }
          @subtitle = format("Accuracy: %.1f%% (n = %d)", correct / total * 100.0, total.round)
        end
        artist
      end

      # Exact ROC Curve + Trapezoidal AUC with shaded fill and chance baseline.
      def roc_curve(y_true, y_score, label: nil, color: :default, fill: true, show_baseline: true)
        yt = y_true.map { |v| v.to_f > 0 ? 1 : 0 }
        ys = y_score.map(&:to_f)
        pos = yt.count(1).to_f
        neg = yt.count(0).to_f
        raise InvalidDataError, "roc_curve requires both positive and negative labels" if pos.zero? || neg.zero?

        ordered = ys.zip(yt).sort_by { |s, _| -s }
        fpr = [0.0]
        tpr = [0.0]
        tp = 0.0
        fp = 0.0
        ordered.each_with_index do |(sc, lbl), i|
          lbl == 1 ? tp += 1.0 : fp += 1.0
          next if i + 1 < ordered.length && ordered[i + 1][0] == sc

          fpr << (fp / neg)
          tpr << (tp / pos)
        end
        fpr << 1.0 unless fpr.last == 1.0
        tpr << 1.0 unless tpr.last == 1.0

        auc = fpr.each_cons(2).zip(tpr.each_cons(2)).sum { |(x0, x1), (y0, y1)| (x1 - x0) * (y0 + y1) / 2.0 }
        resolved_color = (color == :default || color.nil?) ? next_color : color
        lbl = label ? format("%s (AUC = %.3f)", label, auc) : format("ROC (AUC = %.3f)", auc)

        if show_baseline && @series.none? { |s| s.label == "Random (0.500)" }
          plot([0.0, 1.0], [0.0, 1.0], linestyle: :dashed, color: "#94a3b8", linewidth: 1.2, label: "Random (0.500)")
        end
        artist = if fill
                   area(fpr, tpr, 0.0, color: resolved_color, linewidth: 2.3, label: lbl, gradient: :auto)
                 else
                   plot(fpr, tpr, color: resolved_color, linewidth: 2.3, label: lbl)
                 end
        set_xlim(0.0, 1.0)
        set_ylim(0.0, 1.02)
        @xlabel ||= "False Positive Rate"
        @ylabel ||= "True Positive Rate"
        artist
      end

      # Exact Precision-Recall Curve + Average Precision (AP).
      def pr_curve(y_true, y_score, label: nil, color: :default, fill: true)
        yt = y_true.map { |v| v.to_f > 0 ? 1 : 0 }
        ys = y_score.map(&:to_f)
        pos = yt.count(1).to_f
        raise InvalidDataError, "pr_curve requires positive labels" if pos.zero?

        ordered = ys.zip(yt).sort_by { |s, _| -s }
        rec = [0.0]
        prec = [1.0]
        tp = 0.0
        fp = 0.0
        ordered.each_with_index do |(sc, lbl), i|
          lbl == 1 ? tp += 1.0 : fp += 1.0
          next if i + 1 < ordered.length && ordered[i + 1][0] == sc

          rec << (tp / pos)
          prec << (tp / (tp + fp))
        end

        ap = rec.each_cons(2).zip(prec.each_cons(2)).sum { |(r0, r1), (_, p1)| (r1 - r0) * p1 }
        resolved_color = (color == :default || color.nil?) ? next_color : color
        lbl = label ? format("%s (AP = %.3f)", label, ap) : format("PR (AP = %.3f)", ap)
        artist = if fill
                   area(rec, prec, 0.0, color: resolved_color, linewidth: 2.3, label: lbl, gradient: :auto)
                 else
                   plot(rec, prec, color: resolved_color, linewidth: 2.3, label: lbl)
                 end
        set_xlim(0.0, 1.0)
        set_ylim(0.0, 1.02)
        @xlabel ||= "Recall"
        @ylabel ||= "Precision"
        artist
      end

      # --- Reference Lines, Spans & Annotations ---

      def axhline(y_val, color: "#64748b", linewidth: 1.3, linestyle: :dashed, alpha: 0.85, label: nil)
        artist = Artist::ReferenceLine.new(orientation: :horizontal, value: y_val, color: color,
                                           linewidth: linewidth, linestyle: linestyle, alpha: alpha, label: label)
        @series << artist
        artist
      end

      def axvline(x_val, color: "#64748b", linewidth: 1.3, linestyle: :dashed, alpha: 0.85, label: nil)
        artist = Artist::ReferenceLine.new(orientation: :vertical, value: x_val, color: color,
                                           linewidth: linewidth, linestyle: linestyle, alpha: alpha, label: label)
        @series << artist
        artist
      end

      def axhspan(ymin, ymax, color: "#fef08a", alpha: 0.3, label: nil)
        artist = Artist::ReferenceSpan.new(orientation: :horizontal, vmin: ymin, vmax: ymax,
                                           color: color, alpha: alpha, label: label)
        @series << artist
        artist
      end

      def axvspan(xmin, xmax, color: "#bae6fd", alpha: 0.3, label: nil)
        artist = Artist::ReferenceSpan.new(orientation: :vertical, vmin: xmin, vmax: xmax,
                                           color: color, alpha: alpha, label: label)
        @series << artist
        artist
      end

      def text(x_val, y_val, str, color: nil, size: 11.0, weight: 500, ha: :left, alpha: 1.0)
        ann = Artist::Annotation.new(str, xy: [x_val, y_val], color: color, size: size, weight: weight, ha: ha, alpha: alpha)
        @annotations << ann
        ann
      end

      def annotate(str, xy:, xytext: nil, color: nil, size: 11.0, weight: 500, ha: :left, arrow_color: nil, alpha: 1.0)
        ann = Artist::Annotation.new(str, xy: xy, xytext: xytext, color: color, size: size,
                                     weight: weight, ha: ha, arrow: true, arrow_color: arrow_color, alpha: alpha)
        @annotations << ann
        ann
      end

      private

      def normalize_bubble_column(vals)
        nums = vals.map(&:to_f)
        lo, hi = nums.select(&:finite?).minmax
        return Array.new(nums.length, 5.5) if lo.nil? || (hi - lo).abs < 1e-12

        nums.map { |v| 3.5 + ((v - lo) / (hi - lo)) * 9.5 }
      end
    end
  end
end
