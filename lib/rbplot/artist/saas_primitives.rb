# frozen_string_literal: true

require "date"
require_relative "base"
require_relative "../color"
require_relative "../data"
require_relative "../ticker"

module Rbplot
  module Artist
    # SaaS & Financial Waterfall (Bridge) Chart.
    # Visualizes cumulative positive/negative contributions from a starting value to a total
    # (e.g. Starting MRR -> +New -> +Expansion -> -Churn -> Ending MRR).
    class WaterfallSeries < Base
      attr_reader :labels, :values, :steps, :show_values

      def initialize(data, labels: nil, total: true, total_label: "Total",
                     start_is_total: true,
                     positive_color: "#0f766e", negative_color: "#be123c", total_color: "#334155",
                     width: 0.62, show_values: true, value_fmt: nil, alpha: 0.94, rx: 2.5,
                     zorder: 2, tooltips: true)
        super(zorder: zorder, alpha: alpha)
        if data.is_a?(Hash)
          @labels = data.keys.map(&:to_s)
          @values = data.values.map(&:to_f)
        else
          @values = Data.to_array(data).map(&:to_f)
          @labels = labels ? labels.map(&:to_s) : (1..@values.length).map { |i| "Step #{i}" }
        end
        raise InvalidDataError, "waterfall requires at least one value" if @values.empty?

        # A missing (NaN / Infinity) delta contributes nothing rather than poisoning every later bar.
        @values = @values.map { |v| v.finite? ? v : 0.0 }

        @positive_color = Color.resolve(positive_color)
        @negative_color = Color.resolve(negative_color)
        @total_color = Color.resolve(total_color)
        @width = width.to_f
        @show_values = show_values
        @value_fmt = value_fmt
        @rx = rx.to_f
        @tooltips = tooltips

        @steps = build_steps(total: total, total_label: total_label, start_is_total: start_is_total)
        @labels = @steps.map { |s| s[:label] }
      end

      def zero_anchored?
        @steps.all? { |s| s[:y0] >= 0.0 && s[:y1] >= 0.0 }
      end

      def data_bounds
        lo, hi = Data.finite_minmax(@steps.flat_map { |s| [s[:y0], s[:y1]] })
        { xmin: -0.5, xmax: @steps.length - 0.5, ymin: [0.0, lo || 0.0].min, ymax: [0.0, hi || 1.0].max }
      end

      def legend_entries
        [
          { label: "Increase", kind: :patch, color: @positive_color },
          { label: "Decrease", kind: :patch, color: @negative_color },
          { label: "Total", kind: :patch, color: @total_color }
        ]
      end

      def draw(renderer, transform)
        return unless @visible

        t = transform.theme
        half = @width / 2.0

        @steps.each_with_index do |step, i|
          col = case step[:kind]
                when :total then @total_color
                when :negative then @negative_color
                else @positive_color
                end

          x0, py0 = transform.data_to_px(i - half, step[:y0])
          x1, py1 = transform.data_to_px(i + half, step[:y1])
          rx = [x0, x1].min
          ry = [py0, py1].min
          rw = (x1 - x0).abs
          rh = [(py1 - py0).abs, 1.5].max

          # Thin dashed connector line to the next bar's running baseline
          if i + 1 < @steps.length
            _, cy = transform.data_to_px(i, step[:end_level])
            nx0, _ = transform.data_to_px((i + 1) - half, step[:end_level])
            renderer.draw_line(x1, cy, nx0, cy, stroke: t.spine_color, stroke_width: 0.85, dasharray: "3,2", alpha: 0.85)
          end

          vtxt = format_step_value(step, transform)
          tip = @tooltips ? "#{step[:label]}: #{vtxt} (Cumulative: #{transform.format_y(step[:end_level])})" : nil
          renderer.draw_rect(rx, ry, rw, rh, fill: col, stroke: nil, alpha: @alpha, rx: @rx, tooltip: tip)

          next unless @show_values

          label_y = step[:delta] >= 0 || step[:kind] == :total ? (ry - 5.0) : (ry + rh + 12.0)
          renderer.draw_text(
            rx + rw / 2.0, label_y, vtxt,
            color: t.text_color, size: t.tick_size * 0.9, weight: 600,
            anchor: :middle, tabular_nums: true
          )
        end
      end

      private

      def build_steps(total:, total_label:, start_is_total:)
        running = 0.0
        list = @values.each_with_index.map do |v, i|
          if i.zero? && start_is_total
            running = v
            { label: @labels[i], delta: v, y0: 0.0, y1: v, end_level: running, kind: :total }
          else
            y0 = running
            running += v
            {
              label: @labels[i],
              delta: v,
              y0: y0,
              y1: running,
              end_level: running,
              kind: v >= 0 ? :positive : :negative
            }
          end
        end

        if total
          list << {
            label: total_label.to_s,
            delta: running,
            y0: 0.0,
            y1: running,
            end_level: running,
            kind: :total
          }
        end
        list
      end

      def format_step_value(step, transform)
        return @value_fmt.call(step[:delta]).to_s if @value_fmt.respond_to?(:call)
        return format(@value_fmt, step[:delta]) if @value_fmt.is_a?(String)

        base = transform.format_y(step[:delta].abs)
        if step[:kind] == :total
          step[:delta] < 0 ? "-#{base}" : base
        else
          step[:delta] >= 0 ? "+#{base}" : "-#{base}"
        end
      end
    end

    # GitHub-style Daily Calendar Activity Heatmap (`{ Date => count }`).
    class CalendarHeatmapSeries < Base
      WEEKDAY_LABELS = %w[Sun Mon Tue Wed Thu Fri Sat].freeze

      attr_reader :cmap, :vmin, :vmax, :weeks, :cells

      attr_reader :holidays

      def initialize(date_counts, cmap: :greens, empty_color: nil, gap: 0.14, rx: 2.0,
                     alpha: 0.96, zorder: 2, tooltips: true, holidays: nil)
        super(zorder: zorder, alpha: alpha)
        raise InvalidDataError, "calendar_heatmap requires a non-empty { Date => value } Hash" unless date_counts.is_a?(Hash) && !date_counts.empty?

        normalized = {}
        date_counts.each do |k, v|
          d = k.is_a?(Date) ? k : (k.respond_to?(:to_date) ? k.to_date : Date.parse(k.to_s))
          normalized[d] = v.to_f
        end

        min_d, max_d = normalized.keys.minmax
        @holidays = Fiscal.holidays(holidays, (min_d.year..max_d.year).to_a)
        # Align start to Sunday of first week, end to Saturday of last week
        @start_date = min_d - min_d.wday
        @end_date = max_d + (6 - max_d.wday)
        @weeks = ((@end_date - @start_date).to_i / 7) + 1

        vals = normalized.values.select { |v| v.finite? && v > 0 }
        @vmin = 0.0
        @vmax = vals.max || 1.0
        @cmap = cmap.to_sym
        @empty_color = empty_color ? Color.resolve(empty_color) : nil
        @gap = gap.to_f.clamp(0.0, 0.35)
        @rx = rx.to_f
        @tooltips = tooltips

        @cells = []
        (@start_date..@end_date).each do |d|
          col = (d - @start_date).to_i / 7
          row = 6 - d.wday # Sunday on top (row 6), Saturday on bottom (row 0)
          @cells << { date: d, col: col, row: row, value: normalized[d] || 0.0 }
        end
      end

      def colormapped?
        true
      end

      def auto_colorbar?
        true
      end

      def month_ticks
        seen = {}
        ticks = []
        labels = []
        @cells.each do |c|
          key = [c[:date].year, c[:date].month]
          next if seen[key] || c[:date].day > 7

          seen[key] = true
          ticks << c[:col].to_f
          labels << c[:date].strftime("%b")
        end
        [ticks, labels]
      end

      def data_bounds
        { xmin: -0.5, xmax: @weeks - 0.5, ymin: -0.5, ymax: 6.5 }
      end

      def draw(renderer, transform)
        return unless @visible

        t = transform.theme
        dark = Color.relative_luminance(t.axes_facecolor) < 0.25
        zero_fill = @empty_color || (dark ? "#222732" : "#eceae3")
        half = 0.5 - @gap * 0.5
        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : (@vmax - @vmin)

        @cells.each do |cell|
          v = cell[:value]
          fill = if v <= 0.0
                   zero_fill
                 else
                   frac = (0.18 + 0.82 * ((v - @vmin) / span)).clamp(0.0, 1.0)
                   Color.colormap(@cmap, frac)
                 end

          x0, y0 = transform.data_to_px(cell[:col] - half, cell[:row] - half)
          x1, y1 = transform.data_to_px(cell[:col] + half, cell[:row] + half)
          holiday = @holidays[cell[:date]]
          tip = @tooltips ? "#{cell[:date].strftime('%b %d, %Y')}#{holiday ? " (#{holiday})" : ''}: #{Ticker.trim_float(v, 2)}" : nil
          renderer.draw_rect(
            [x0, x1].min, [y0, y1].min, (x1 - x0).abs, (y1 - y0).abs,
            fill: fill, stroke: holiday ? t.text_color : nil, stroke_width: holiday ? 1.4 : 0.0,
            alpha: @alpha, rx: @rx, tooltip: tip
          )
        end
      end
    end

    # Centered Trapezoidal SaaS Conversion Funnel Chart.
    class FunnelSeries < Base
      attr_reader :stages, :values, :colors

      def initialize(data, labels: nil, colors: nil, show_conversion: true,
                     alpha: 0.94, zorder: 2, tooltips: true)
        super(zorder: zorder, alpha: alpha)
        if data.is_a?(Hash)
          @stages = data.keys.map(&:to_s)
          @values = data.values.map(&:to_f)
        else
          @values = Data.to_array(data).map(&:to_f)
          @stages = labels ? labels.map(&:to_s) : (1..@values.length).map { |i| "Stage #{i}" }
        end
        @values = @values.map { |v| v.finite? ? v : 0.0 }
        raise InvalidDataError, "funnel requires at least one positive value" if @values.empty? || @values.max <= 0

        @colors = colors ? colors.map { |c| Color.resolve(c) } : Color.oklch_ramp(195, steps: [@values.length, 3].max, light_range: 0.42..0.70)
        @show_conversion = show_conversion
        @tooltips = tooltips
      end

      def pie?
        # Uses frameless canvas (no Cartesian axes/spines) just like PieSeries
        true
      end

      def data_bounds
        { xmin: 0.0, xmax: 1.0, ymin: 0.0, ymax: 1.0 }
      end

      def draw(renderer, transform)
        return unless @visible

        t = transform.theme
        box = transform.plot_box
        n = @values.length
        max_v = @values.first > 0 ? @values.first : @values.max
        gap_px = 5.0
        stage_h = (box[:height] - gap_px * (n - 1)) / n.to_f
        cx = box[:x] + box[:width] * 0.56
        max_w = box[:width] * 0.62

        @values.each_with_index do |v, i|
          top_w = [(v / max_v) * max_w, 26.0].max
          next_v = i + 1 < n ? @values[i + 1] : v * 0.88
          bot_w = [(next_v / max_v) * max_w, 22.0].max

          y0 = box[:y] + i * (stage_h + gap_px)
          y1 = y0 + stage_h
          pts = [
            [cx - top_w / 2.0, y0],
            [cx + top_w / 2.0, y0],
            [cx + bot_w / 2.0, y1],
            [cx - bot_w / 2.0, y1]
          ]
          col = @colors[i % @colors.length]
          renderer.draw_polygon(pts, fill: col, stroke: nil, alpha: @alpha)

          # Stage label cleanly aligned to the left of the funnel
          mid_y = (y0 + y1) / 2.0
          renderer.draw_text(
            box[:x] + 4.0, mid_y, @stages[i],
            color: t.text_color, size: t.label_size * 0.94, weight: 600,
            anchor: :start, baseline: :central
          )

          # Numeric count inside trapezoid when it fits comfortably, otherwise cleanly beside right edge
          count_str = Ticker.format_compact(v)
          if @show_conversion
            pct_overall = Ticker.trim_float(v / max_v * 100.0, 1)
            text_inside = i.zero? ? count_str : "#{count_str} (#{pct_overall}%)"
          else
            text_inside = count_str
          end
          est_label_w = text_inside.length * (t.tick_size * 0.62)
          mid_w = (top_w + bot_w) * 0.5
          if mid_w >= est_label_w + 14.0
            renderer.draw_text(
              cx, mid_y, text_inside,
              color: Color.accessible_text_on(col), size: t.tick_size, weight: 600,
              anchor: :middle, baseline: :central, tabular_nums: true
            )
          else
            renderer.draw_text(
              cx + [top_w, bot_w].max * 0.5 + 8.0, mid_y, text_inside,
              color: t.text_color, size: t.tick_size, weight: 600,
              anchor: :start, baseline: :central, tabular_nums: true
            )
          end

          # Step-to-step conversion badge on the right margin
          if @show_conversion && i > 0 && @values[i - 1] > 0
            step_pct = Ticker.trim_float(v / @values[i - 1] * 100.0, 1)
            renderer.draw_text(
              box[:x] + box[:width] - 4.0, mid_y, "\u2193 #{step_pct}%",
              color: t.subtitle_color, size: t.tick_size * 0.9, weight: 500,
              anchor: :end, baseline: :central, tabular_nums: true
            )
          end
        end
      end
    end
  end
end
