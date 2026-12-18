# frozen_string_literal: true

require_relative "base"
require_relative "../color"
require_relative "../data"
require_relative "../mathtext"
require_relative "../ticker"

module Rbplot
  module Artist
    # Pure-Ruby Sankey / Alluvial Flow Diagram (`ax.sankey(flows)`).
    # Automatically assigns topological columns (BFS longest-path), lays out proportional
    # node bars with balanced vertical spacing, renders smooth cubic-Bézier flow ribbons,
    # and places collision-safe node + total readouts.
    class SankeySeries < Base
      attr_reader :flows, :nodes, :colors, :node_width, :node_pad

      def initialize(flows, colors: nil, node_width: 16.0, node_pad: 14.0,
                     ribbon_alpha: 0.36, show_values: true, zorder: 2)
        super(zorder: zorder, alpha: 1.0)
        @flows = normalize_flows(flows)
        raise InvalidDataError, "Sankey requires at least one positive flow [source, target, value]" if @flows.empty?

        @colors = colors
        @node_width = node_width.to_f
        @node_pad = node_pad.to_f
        @ribbon_alpha = ribbon_alpha.to_f
        @show_values = show_values
        @nodes = @flows.flat_map { |f| [f[:source], f[:target]] }.uniq
      end

      def full_canvas?
        true
      end

      def data_bounds
        { xmin: 0.0, xmax: 1.0, ymin: 0.0, ymax: 1.0 }
      end

      def to_spec
        {
          type: "sankey",
          flows: @flows.map { |f| [f[:source], f[:target], f[:value]] },
          show_values: @show_values
        }
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        t = transform.theme
        pal = @colors || t.palette

        layers = assign_layers
        max_col = layers.values.max || 0
        cols = (0..max_col).map { |c| @nodes.select { |n| layers[n] == c } }

        # Compute node magnitudes = max(inflow, outflow)
        inflow = Hash.new(0.0)
        outflow = Hash.new(0.0)
        @flows.each do |f|
          outflow[f[:source]] += f[:value]
          inflow[f[:target]] += f[:value]
        end
        node_val = @nodes.each_with_object({}) { |n, h| h[n] = [inflow[n], outflow[n]].max }

        # Reserve modest horizontal padding for outer labels
        pad_x = 12.0
        pad_y = 14.0
        usable_w = [box[:width] - pad_x * 2 - @node_width, 40.0].max
        usable_h = [box[:height] - pad_y * 2, 40.0].max
        col_step = max_col > 0 ? usable_w / max_col.to_f : 0.0

        # Unified vertical scale across all columns so flow thicknesses are 100% conserved
        ky = cols.map do |col_nodes|
          total_v = col_nodes.sum { |n| node_val[n] }
          avail_h = [usable_h - @node_pad * [col_nodes.length - 1, 0].max, 20.0].max
          total_v > 0 ? avail_h / total_v : 1.0
        end.min

        node_geom = {}
        node_color = {}
        @nodes.each_with_index { |n, i| node_color[n] = Color.resolve(pal[i % pal.length]) }

        cols.each_with_index do |col_nodes, c_idx|
          col_h = col_nodes.sum { |n| [node_val[n] * ky, 4.0].max } + @node_pad * [col_nodes.length - 1, 0].max
          cy = box[:y] + pad_y + (usable_h - col_h) / 2.0
          cx = box[:x] + pad_x + c_idx * col_step
          col_nodes.each do |n|
            nh = [node_val[n] * ky, 4.0].max
            node_geom[n] = { x: cx, y: cy, w: @node_width, h: nh, col: c_idx, out_y: cy, in_y: cy }
            cy += nh + @node_pad
          end
        end

        # Draw smooth cubic-Bézier ribbons (sorted by target y to reduce visual crossings)
        sorted_flows = @flows.sort_by { |f| [node_geom[f[:source]][:y], node_geom[f[:target]][:y]] }
        sorted_flows.each do |f|
          sg = node_geom[f[:source]]
          tg = node_geom[f[:target]]
          fh = [f[:value] * ky, 1.5].max
          x0 = sg[:x] + sg[:w]
          x1 = tg[:x]
          y0_top = sg[:out_y]
          y0_bot = y0_top + fh
          y1_top = tg[:in_y]
          y1_bot = y1_top + fh
          sg[:out_y] += fh
          tg[:in_y] += fh

          ribbon_pts = bezier_ribbon(x0, y0_top, y0_bot, x1, y1_top, y1_bot, steps: 20)
          renderer.draw_polygon(ribbon_pts, fill: node_color[f[:source]], stroke: nil, alpha: @ribbon_alpha)
        end

        # Draw node bars and crisp labels
        node_geom.each do |name, g|
          col = node_color[name]
          renderer.draw_rect(g[:x], g[:y], g[:w], g[:h], fill: col, stroke: t.figure_facecolor,
                             stroke_width: 1.0, rx: 3.0, tooltip: "#{name}: #{Ticker.format_number(node_val[name], style: :compact)}")

          label_txt = @show_values ? "#{name} (#{Ticker.format_number(node_val[name], style: :compact)})" : name
          label_y = g[:y] + g[:h] / 2.0
          if g[:col] == max_col && max_col > 0
            lx = g[:x] - 7.0
            anchor = :end
          else
            lx = g[:x] + g[:w] + 7.0
            anchor = :start
          end
          renderer.draw_text(
            lx, label_y, label_txt,
            color: t.text_color, size: [t.tick_size, 10.5].max, weight: 600,
            anchor: anchor, baseline: :central, family: t.font_family
          )
        end
      end

      private

      def normalize_flows(raw)
        raw.filter_map do |item|
          s, tgt, v = if item.is_a?(Hash)
                        [item[:source] || item["source"], item[:target] || item["target"], item[:value] || item["value"]]
                      else
                        [item[0], item[1], item[2]]
                      end
          val = v.to_f
          next unless s && tgt && val.finite? && val > 0.0

          { source: s.to_s, target: tgt.to_s, value: val }
        end
      end

      def assign_layers
        layers = Hash.new(0)
        @nodes.each { |n| layers[n] = 0 }
        # Relax longest path up to |V| times (gracefully handles DAGs without infinite loops)
        @nodes.length.times do
          changed = false
          @flows.each do |f|
            if layers[f[:target]] <= layers[f[:source]]
              layers[f[:target]] = layers[f[:source]] + 1
              changed = true
            end
          end
          break unless changed
        end
        layers
      end

      def bezier_ribbon(x0, y0t, y0b, x1, y1t, y1b, steps: 20)
        mid_x = (x0 + x1) / 2.0
        top = (0..steps).map do |i|
          u = i.to_f / steps
          [cubic(u, x0, mid_x, mid_x, x1), cubic(u, y0t, y0t, y1t, y1t)]
        end
        bot = (0..steps).map do |i|
          u = 1.0 - i.to_f / steps
          [cubic(u, x0, mid_x, mid_x, x1), cubic(u, y0b, y0b, y1b, y1b)]
        end
        top + bot
      end

      def cubic(u, p0, p1, p2, p3)
        om = 1.0 - u
        om**3 * p0 + 3 * om**2 * u * p1 + 3 * om * u**2 * p2 + u**3 * p3
      end
    end

    # Squarified Treemap (`ax.treemap(data)`) using Bruls-Huizing-van Wijk aspect-ratio optimization.
    # Renders proportional nested rectangles with automatic WCAG AA label contrast and overflow protection.
    class TreemapSeries < Base
      attr_reader :items, :cmap

      def initialize(data, colors: nil, cmap: nil, pad: 3.0, rx: 4.0, show_values: true, zorder: 2)
        super(zorder: zorder, alpha: 1.0)
        @items = normalize_items(data)
        raise InvalidDataError, "Treemap requires positive values" if @items.empty?

        @colors = colors
        @cmap = cmap&.to_sym
        @pad = pad.to_f
        @rx = rx.to_f
        @show_values = show_values
      end

      def full_canvas?
        true
      end

      def data_bounds
        { xmin: 0.0, xmax: 1.0, ymin: 0.0, ymax: 1.0 }
      end

      def to_spec
        {
          type: "treemap",
          values: @items.each_with_object({}) { |it, h| h[it[:label]] = it[:value] },
          cmap: @cmap&.to_s,
          show_values: @show_values
        }.compact
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        t = transform.theme
        pal = @colors || t.palette
        total = @items.sum { |it| it[:value] }
        return if total <= 0.0

        sorted = @items.sort_by { |it| -it[:value] }
        rects = squarify(sorted, box[:x], box[:y], box[:width], box[:height], total)

        rects.each_with_index do |r, idx|
          it = r[:item]
          col = if it[:color]
                  Color.resolve(it[:color])
                elsif @cmap
                  frac = sorted.length > 1 ? 0.18 + 0.72 * (1.0 - idx.to_f / (sorted.length - 1)) : 0.5
                  Color.colormap(@cmap, frac)
                else
                  Color.resolve(pal[idx % pal.length])
                end

          ix = r[:x] + @pad / 2.0
          iy = r[:y] + @pad / 2.0
          iw = [r[:w] - @pad, 1.0].max
          ih = [r[:h] - @pad, 1.0].max
          pct = (it[:value] / total * 100.0).round(1)
          val_str = Ticker.format_number(it[:value], style: :compact)

          renderer.draw_rect(
            ix, iy, iw, ih,
            fill: col, stroke: t.figure_facecolor, stroke_width: 1.0, alpha: 0.94, rx: @rx,
            tooltip: "#{it[:label]}: #{val_str} (#{pct}%)"
          )

          ink = Color.accessible_text_on(col)
          # Fit text cleanly inside tile without ever overflowing rectangle bounds
          next unless iw >= 42.0 && ih >= 22.0

          lbl_sz = (iw > 110 && ih > 52) ? 12.0 : 10.0
          max_chars = [(iw - 14.0) / (lbl_sz * 0.58), 3].max.floor
          shown_lbl = it[:label].length > max_chars ? "#{it[:label][0, [max_chars - 1, 1].max]}…" : it[:label]

          if @show_values && ih >= 40.0 && iw >= 58.0
            renderer.draw_text(ix + 8.0, iy + lbl_sz + 6.0, shown_lbl,
                               color: ink, size: lbl_sz, weight: 700, anchor: :start, family: t.font_family)
            sub_txt = iw >= 95.0 ? "#{val_str} (#{pct}%)" : "#{pct}%"
            renderer.draw_text(ix + 8.0, iy + lbl_sz * 2.15 + 6.0, sub_txt,
                               color: ink, size: [lbl_sz - 1.5, 9.0].max, weight: 500, alpha: 0.9,
                               anchor: :start, family: t.font_family, tabular_nums: true)
          else
            renderer.draw_text(ix + iw / 2.0, iy + ih / 2.0, shown_lbl,
                               color: ink, size: [lbl_sz, 9.5].min, weight: 600,
                               anchor: :middle, baseline: :central, family: t.font_family)
          end
        end
      end

      private

      def normalize_items(data)
        if data.is_a?(Hash)
          data.filter_map { |k, v| v.to_f > 0 && v.to_f.finite? ? { label: k.to_s, value: v.to_f } : nil }
        elsif data.is_a?(Array)
          data.filter_map do |d|
            next unless d.is_a?(Hash)

            v = (d[:value] || d["value"]).to_f
            next unless v > 0 && v.finite?

            { label: (d[:label] || d["label"]).to_s, value: v, color: d[:color] || d["color"] }
          end
        else
          []
        end
      end

      def squarify(items, x, y, w, h, total_val)
        return [] if items.empty? || w <= 1.0 || h <= 1.0

        area_scale = (w * h) / total_val
        areas = items.map { |it| { item: it, area: it[:value] * area_scale } }
        result = []
        layout_rows(areas, x, y, w, h, result)
        result
      end

      def layout_rows(remaining, x, y, w, h, out)
        return if remaining.empty?

        short_side = [w, h].min
        row = [remaining.first]
        idx = 1

        while idx < remaining.length
          cand = row + [remaining[idx]]
          break if worst_aspect(cand, short_side) > worst_aspect(row, short_side)

          row = cand
          idx += 1
        end

        row_area = row.sum { |r| r[:area] }
        if w >= h
          strip_w = h > 0 ? row_area / h : 0.0
          cy = y
          row.each do |r|
            rh = strip_w > 0 ? r[:area] / strip_w : 0.0
            out << { item: r[:item], x: x, y: cy, w: strip_w, h: rh }
            cy += rh
          end
          layout_rows(remaining[idx..], x + strip_w, y, w - strip_w, h, out)
        else
          strip_h = w > 0 ? row_area / w : 0.0
          cx = x
          row.each do |r|
            rw = strip_h > 0 ? r[:area] / strip_h : 0.0
            out << { item: r[:item], x: cx, y: y, w: rw, h: strip_h }
            cx += rw
          end
          layout_rows(remaining[idx..], x, y + strip_h, w, h - strip_h, out)
        end
      end

      def worst_aspect(row, side)
        return Float::INFINITY if row.empty? || side <= 1e-6

        s = row.sum { |r| r[:area] }
        s2 = s * s
        w2 = side * side
        row.map do |r|
          a = [r[:area], 1e-6].max
          [(w2 * a) / s2, s2 / (w2 * a)].max
        end.max
      end
    end

    # SaaS Cohort Retention Triangle Heatmap (`ax.cohort_heatmap(cohorts)`).
    # Renders Cohort labels, optional sample size column (`n`), period headers (M0, M1, ...),
    # and WCAG-contrast-checked retention cells.
    class CohortHeatmapSeries < Base
      attr_reader :rows, :cmap, :period_prefix

      def initialize(cohorts, period_prefix: "M", cmap: :blues, suffix: "%", zorder: 2)
        super(zorder: zorder, alpha: 1.0)
        @period_prefix = period_prefix.to_s
        @cmap = cmap.to_sym
        @suffix = suffix.to_s
        @rows = normalize_cohorts(cohorts)
        raise InvalidDataError, "cohort_heatmap requires a non-empty Hash of cohorts" if @rows.empty?
      end

      def full_canvas?
        true
      end

      def data_bounds
        { xmin: 0.0, xmax: 1.0, ymin: 0.0, ymax: 1.0 }
      end

      def to_spec
        {
          type: "cohort_heatmap",
          values: @rows.each_with_object({}) { |r, h| h[r[:label]] = r[:size] ? { size: r[:size], values: r[:values] } : r[:values] },
          period_prefix: @period_prefix,
          cmap: @cmap.to_s
        }
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        t = transform.theme
        has_sizes = @rows.any? { |r| !r[:size].nil? }
        max_cols = @rows.map { |r| r[:values].length }.max || 1

        label_w = [(@rows.map { |r| r[:label].length }.max || 6) * 7.2 + 12.0, 74.0].max.clamp(68.0, 128.0)
        size_w = has_sizes ? 52.0 : 0.0
        header_h = 24.0
        grid_x = box[:x] + label_w + size_w + 6.0
        grid_y = box[:y] + header_h
        grid_w = [box[:width] - label_w - size_w - 14.0, 40.0].max
        grid_h = [box[:height] - header_h - 8.0, 40.0].max

        cell_w = grid_w / max_cols.to_f
        cell_h = grid_h / @rows.length.to_f
        gap = 3.0

        # Column headers
        renderer.draw_text(box[:x] + 4.0, box[:y] + header_h - 8.0, "Cohort",
                           color: t.subtitle_color, size: 10.0, weight: 700, anchor: :start, family: t.font_family)
        if has_sizes
          renderer.draw_text(box[:x] + label_w + size_w - 4.0, box[:y] + header_h - 8.0, "Users",
                             color: t.subtitle_color, size: 10.0, weight: 700, anchor: :end, family: t.font_family)
        end
        max_cols.times do |c|
          renderer.draw_text(grid_x + (c + 0.5) * cell_w, box[:y] + header_h - 8.0, "#{@period_prefix}#{c}",
                             color: t.subtitle_color, size: 10.0, weight: 700, anchor: :middle, family: t.font_family)
        end

        all_vals = @rows.flat_map { |r| r[:values] }.compact.map(&:to_f)
        vmax = all_vals.max || 100.0
        vmax = vmax <= 1.05 ? 1.0 : [vmax, 100.0].max

        @rows.each_with_index do |row, r_idx|
          ry = grid_y + r_idx * cell_h
          mid_y = ry + cell_h / 2.0
          renderer.draw_text(box[:x] + 4.0, mid_y, row[:label],
                             color: t.text_color, size: 10.5, weight: 600,
                             anchor: :start, baseline: :central, family: t.font_family)
          if has_sizes && row[:size]
            renderer.draw_text(box[:x] + label_w + size_w - 4.0, mid_y, Ticker.format_number(row[:size], style: :compact),
                               color: t.subtitle_color, size: 10.0, weight: 500,
                               anchor: :end, baseline: :central, family: t.font_family, tabular_nums: true)
          end

          row[:values].each_with_index do |v, c_idx|
            next if v.nil?

            val = v.to_f
            pct = vmax <= 1.05 ? (val * 100.0) : val
            frac = (val / vmax).clamp(0.0, 1.0)
            fill = Color.colormap(@cmap, 0.08 + frac * 0.86)
            ink = Color.accessible_text_on(fill)
            cx = grid_x + c_idx * cell_w + gap / 2.0
            cy = ry + gap / 2.0
            cw = [cell_w - gap, 4.0].max
            ch = [cell_h - gap, 4.0].max

            lbl = "#{pct.round(pct < 10 ? 1 : 0)}#{@suffix}"
            renderer.draw_rect(cx, cy, cw, ch, fill: fill, stroke: nil, rx: 3.0,
                               tooltip: "#{row[:label]} #{@period_prefix}#{c_idx}: #{lbl}")
            if cw >= 28.0 && ch >= 16.0
              renderer.draw_text(cx + cw / 2.0, cy + ch / 2.0, lbl,
                                 color: ink, size: [cell_h * 0.36, 10.5].min.clamp(8.5, 10.5),
                                 weight: 600, anchor: :middle, baseline: :central,
                                 family: t.font_family, tabular_nums: true)
            end
          end
        end
      end

      private

      def normalize_cohorts(cohorts)
        cohorts.map do |k, v|
          row = if v.is_a?(Hash)
                  { label: k.to_s, size: v[:size] || v["size"], values: Array(v[:values] || v["values"]) }
                else
                  { label: k.to_s, size: nil, values: Array(v) }
                end
          unless row[:values].all? { |x| x.nil? || x.is_a?(Numeric) }
            raise InvalidDataError, "cohort #{row[:label].inspect}: values must be numbers or nil"
          end

          row
        end
      end
    end

    # Stephen Few Bullet Chart (`ax.bullet(metrics)`) for executive KPI tracking.
    # Displays poor/satisfactory/good qualitative ranges, actual performance bar, and target marker.
    class BulletSeries < Base
      attr_reader :metrics

      def initialize(metrics, color: nil, target_color: nil, zorder: 2)
        super(zorder: zorder, alpha: 1.0)
        @metrics = (metrics.is_a?(Array) ? metrics : [metrics]).map { |m| normalize_metric(m) }
        raise InvalidDataError, "bullet requires at least one metric hash" if @metrics.empty?

        @color = color ? Color.resolve(color) : nil
        @target_color = target_color ? Color.resolve(target_color) : nil
      end

      def full_canvas?
        true
      end

      def data_bounds
        { xmin: 0.0, xmax: 1.0, ymin: 0.0, ymax: 1.0 }
      end

      def to_spec
        { type: "bullet", metrics: @metrics }
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        t = transform.theme
        dark = Color.relative_luminance(t.figure_facecolor) < 0.25
        range_fills = dark ? ["#262b36", "#343b4a", "#434c5e"] : ["#d4d4d8", "#e4e4e7", "#f1f1ef"]
        bar_col = @color || t.color_at(0)
        tgt_col = @target_color || t.title_color

        max_lbl = @metrics.map { |m| m[:label].length }.max || 8
        label_w = (max_lbl * 7.2 + 16.0).clamp(84.0, 165.0)
        bar_x = box[:x] + label_w
        bar_w = [box[:width] - label_w - 58.0, 60.0].max
        row_h = box[:height] / @metrics.length.to_f

        @metrics.each_with_index do |m, idx|
          cy = box[:y] + (idx + 0.5) * row_h
          band_h = [row_h * 0.44, 30.0].min.clamp(16.0, 30.0)
          vmax = [m[:ranges].max, m[:actual], m[:target]].compact.max.to_f
          vmax = 1.0 if vmax <= 0.0

          # Metric label + subtitle
          renderer.draw_text(bar_x - 10.0, cy - (m[:unit] ? 5.0 : 0.0), m[:label],
                             color: t.title_color, size: 11.5, weight: 700,
                             anchor: :end, baseline: :central, family: t.font_family)
          if m[:unit]
            renderer.draw_text(bar_x - 10.0, cy + 9.0, m[:unit],
                               color: t.subtitle_color, size: 9.5, weight: 400,
                               anchor: :end, baseline: :central, family: t.font_family)
          end

          # Qualitative range bands (drawn largest -> smallest)
          sorted_r = m[:ranges].sort.reverse
          sorted_r.each_with_index do |rv, r_i|
            rw = (rv / vmax) * bar_w
            fill = range_fills[2 - [r_i, 2].min]
            renderer.draw_rect(bar_x, cy - band_h / 2.0, rw, band_h, fill: fill, stroke: nil, rx: 3.0)
          end

          # Actual performance bar
          act_w = (m[:actual] / vmax).clamp(0.0, 1.0) * bar_w
          act_h = band_h * 0.46
          renderer.draw_rect(bar_x, cy - act_h / 2.0, act_w, act_h, fill: bar_col, stroke: nil, rx: 2.0,
                             tooltip: "#{m[:label]}: actual #{m[:actual]} / target #{m[:target]}")

          # Target vertical tick
          if m[:target]
            tx = bar_x + (m[:target] / vmax).clamp(0.0, 1.0) * bar_w
            renderer.draw_line(tx, cy - band_h * 0.42, tx, cy + band_h * 0.42,
                               stroke: tgt_col, stroke_width: 2.6)
          end

          # Right-hand numeric readout
          readout = Ticker.format_number(m[:actual], style: :compact)
          renderer.draw_text(bar_x + bar_w + 8.0, cy, readout,
                             color: t.text_color, size: 10.5, weight: 700,
                             anchor: :start, baseline: :central, family: t.font_family, tabular_nums: true)
        end
      end

      private

      def normalize_metric(m)
        actual = (m[:actual] || m["actual"] || m[:value] || m["value"]).to_f
        target = m[:target] || m["target"]
        target_f = target ? target.to_f : nil
        ranges = Array(m[:ranges] || m["ranges"]).map(&:to_f)
        if ranges.empty?
          peak = [actual, target_f || actual].max * 1.25
          ranges = [peak * 0.5, peak * 0.8, peak]
        end
        {
          label: (m[:label] || m["label"] || "KPI").to_s,
          unit: (m[:unit] || m["unit"])&.to_s,
          actual: actual,
          target: target_f,
          ranges: ranges
        }
      end
    end

    # Multi-quantile Percentile Fan Chart (`ax.fan_chart`) for observability latencies & forecasting intervals.
    class FanChartSeries < Base
      attr_reader :x, :p50, :bands, :p99
      attr_accessor :color

      def initialize(x, p50:, bands: [], p99: nil, color:, smooth: true, label: "p50 Median", zorder: 3)
        super(zorder: zorder, alpha: 1.0, label: label)
        @x = x
        @p50 = p50.map(&:to_f)
        @bands = bands # Array of { low:, high:, alpha:, label: }
        @p99 = p99&.map(&:to_f)
        @color = Color.resolve(color)
        @smooth = smooth
      end

      def data_bounds
        xs = @x.select(&:finite?)
        ys = (@p50 + @bands.flat_map { |b| b[:low] + b[:high] } + (@p99 || [])).select(&:finite?)
        return nil if xs.empty? || ys.empty?

        { xmin: xs.min, xmax: xs.max, ymin: ys.min, ymax: ys.max }
      end

      def legend_entries
        entries = [{ label: @label.to_s, kind: :line, color: @color, linewidth: 2.4, linestyle: nil }]
        @bands.each do |b|
          next unless b[:label]

          entries << { label: b[:label].to_s, kind: :patch, color: @color, edgecolor: nil }
        end
        entries << { label: "p99 Tail", kind: :line, color: @color, linewidth: 1.5, linestyle: "6,4" } if @p99
        entries
      end

      def direct_label_anchor(transform)
        return nil if @x.empty? || @p50.empty?

        px, py = transform.data_to_px(@x.last, @p50.last)
        { x: px, y: py, label: @label.to_s, color: @color }
      end

      def draw(renderer, transform)
        return unless @visible

        # Draw bands outermost first
        @bands.each do |b|
          upper = @x.zip(b[:high]).select { |xv, yv| transform.valid_point?(xv, yv) }
          lower = @x.zip(b[:low]).select { |xv, yv| transform.valid_point?(xv, yv) }
          next if upper.length < 2 || lower.length < 2

          upper = Data.monotone_spline(upper) if @smooth
          lower = Data.monotone_spline(lower) if @smooth
          poly = (upper + lower.reverse).map { |xv, yv| transform.data_to_px(xv, yv) }
          renderer.draw_polygon(poly, fill: @color, stroke: nil, alpha: b[:alpha] || 0.16)
        end

        if @p99
          pts99 = @x.zip(@p99).select { |xv, yv| transform.valid_point?(xv, yv) }
          pts99 = Data.monotone_spline(pts99) if @smooth && pts99.length >= 3
          px99 = pts99.map { |xv, yv| transform.data_to_px(xv, yv) }
          renderer.draw_polyline(px99, stroke: @color, stroke_width: 1.4, dasharray: "5,4", alpha: 0.85)
        end

        pts50 = @x.zip(@p50).select { |xv, yv| transform.valid_point?(xv, yv) }
        pts50 = Data.monotone_spline(pts50) if @smooth && pts50.length >= 3
        px50 = pts50.map { |xv, yv| transform.data_to_px(xv, yv) }
        renderer.draw_polyline(px50, stroke: @color, stroke_width: 2.5, alpha: 1.0)
      end
    end
  end
end
