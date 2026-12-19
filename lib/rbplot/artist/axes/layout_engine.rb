# frozen_string_literal: true

require_relative "../../mathtext"
require_relative "../../ticker"

module Rbplot
  class Axes
    # Smart auto-layout, dynamic tight-layout margin estimation, aspect-ratio fitting,
    # inline legend row wrapping, tick label overlap thinning, and collision-free direct labels.
    module LayoutEngine
      private

      def compute_layout(cell_box, pie_mode:, has_colorbar:, has_twin_y:, has_twin_x:,
                         legend_outside:, inline_legend_rows:, direct_label_texts:,
                         preview_ylim: nil, bottom_legend_rows: 0)
        t = theme
        cursor_y = cell_box[:y] + (inset? ? 6.0 : 10.0)
        title_y = nil
        subtitle_y = nil
        inline_legend_y = nil

        text_w = cell_box[:width] - (inset? ? 16.0 : 24.0)
        title_lines = nil
        subtitle_lines = nil
        if @title && !@title.empty?
          tsize = inset? ? [t.title_size * 0.78, 11.0].max : t.title_size
          title_lines = TextMetrics.wrap(t.title_text(@title), size: tsize, bold: true, max_width: text_w)
          title_y = cursor_y + tsize * 0.85
          cursor_y += tsize * (1 + 1.18 * (title_lines.length - 1)) + ((@subtitle && !@subtitle.empty?) ? 6.0 : 8.0) + (title_lines.length > 1 ? 2.0 : 0.0)
        end

        if @subtitle && !@subtitle.empty?
          subtitle_lines = TextMetrics.wrap(@subtitle, size: t.subtitle_size, max_width: text_w)
          subtitle_y = cursor_y + t.subtitle_size * 0.82
          cursor_y += t.subtitle_size * (1 + 1.25 * (subtitle_lines.length - 1)) + 9.0
        end

        if inline_legend_rows > 0
          inline_legend_y = cursor_y + 7.0
          cursor_y += inline_legend_rows * 17.0 + 7.0
        end

        cursor_y += 32.0 if has_twin_x && !pie_mode && !polar? && !three_d?

        top_pad = [cursor_y - cell_box[:y], inset? ? 12.0 : 18.0].max
        caption_extra = (@caption && !@caption.empty?) ? 18.0 : 0.0
        bottom_legend_extra = bottom_legend_rows.positive? ? bottom_legend_rows * 17.0 + 10.0 : 0.0
        bottom_legend_y = if bottom_legend_rows.positive?
                            cell_box[:y] + cell_box[:height] - caption_extra - bottom_legend_extra + 12.5
                          end

        if pie_mode || polar? || three_d?
          side = inset? ? 8.0 : 14.0
          right_pad = legend_outside ? 130.0 : side
          right_pad += 58.0 if has_colorbar
          return {
            title_y: title_y,
            subtitle_y: subtitle_y,
            inline_legend_y: inline_legend_y,
            bottom_legend_y: bottom_legend_y,
            title_lines: title_lines,
            subtitle_lines: subtitle_lines,
            plot_box: {
              x: cell_box[:x] + side,
              y: cell_box[:y] + top_pad,
              width: [cell_box[:width] - side - right_pad, 40.0].max,
              height: [cell_box[:height] - top_pad - side - caption_extra - bottom_legend_extra, 40.0].max
            }
          }
        end

        bottom_pad = if @hide_xticklabels
                       12.0
                     elsif inset?
                       22.0
                     else
                       (@xlabel && !@xlabel.empty?) ? 48.0 : 32.0
                     end
        rotated_labels = !@hide_xticklabels && @xtick_rotation.abs > 10.0 ? (@custom_xticklabels || []) : []
        if !@hide_xticklabels && @xtick_rotation.abs > 10.0
          angle = @xtick_rotation.abs * Math::PI / 180.0
          widest = rotated_labels.empty? ? 40.0 : TextMetrics.max_width(rotated_labels, size: t.tick_size)
          bottom_pad += [widest * Math.sin(angle) + t.tick_size * Math.cos(angle) - 12.0, 16.0].max
        end
        bottom_pad += caption_extra + bottom_legend_extra

        # Dynamic tight-layout left margin based on actual formatted y-tick label widths
        left_pad = compute_dynamic_left_pad(preview_ylim, cell_box[:width])
        unless rotated_labels.empty?
          # Angled labels hang left of their tick; keep the first one on the canvas.
          slot = (cell_box[:width] - left_pad - 22.0) / rotated_labels.length
          overhang = TextMetrics.width(rotated_labels.first, size: t.tick_size) * Math.cos(@xtick_rotation.abs * Math::PI / 180.0)
          left_pad = [left_pad, overhang - slot / 2.0 + 8.0].max
        end

        right_pad = inset? ? 10.0 : 22.0
        unless direct_label_texts.empty?
          dl_w = TextMetrics.max_width(direct_label_texts, size: t.legend_size, bold: true)
          right_pad = [right_pad, dl_w + 22.0].max.clamp(68.0, 170.0)
        end
        right_pad = [right_pad, 64.0].max if has_twin_y
        right_pad += 58.0 if has_colorbar
        right_pad += 125.0 if legend_outside

        {
          title_y: title_y,
          subtitle_y: subtitle_y,
          inline_legend_y: inline_legend_y,
          bottom_legend_y: bottom_legend_y,
          title_lines: title_lines,
          subtitle_lines: subtitle_lines,
          left_pad: left_pad,
          plot_box: {
            x: cell_box[:x] + left_pad,
            y: cell_box[:y] + top_pad,
            width: [cell_box[:width] - left_pad - right_pad, 40.0].max,
            height: [cell_box[:height] - top_pad - bottom_pad, 40.0].max
          }
        }
      end

      def compute_dynamic_left_pad(preview_ylim, cell_width)
        return 14.0 if @hide_yticklabels
        return 30.0 if inset?

        t = theme
        labels = if @custom_yticklabels
                   @custom_yticklabels
                 elsif preview_ylim
                   compute_ticks(:y, preview_ylim).map do |yv|
                     @yscale.is_a?(Scale::Log) ? Ticker.format_log(yv, base: @yscale.base) : Ticker.format_number(yv, style: @yformatter)
                   end
                 else
                   ["0000"]
                 end
        labels = ["000"] if labels.empty?

        tick_px = TextMetrics.max_width(labels, size: t.tick_size) + t.tick_length + 12.0
        label_extra = (@ylabel && !@ylabel.empty?) ? (t.label_size + 14.0) : 0.0
        max_allowed = [cell_width * 0.36, 150.0].min
        [tick_px + label_extra, (@ylabel && !@ylabel.empty?) ? 64.0 : 46.0].max.clamp(42.0, [max_allowed, 46.0].max)
      end

      # Computes integer tick label stride (>= 1) so dense x-tick labels never collide horizontally.
      def compute_xtick_label_stride(x_ticks, transform, plot_width)
        return 1 if x_ticks.length <= 2 || @xtick_rotation.abs > 20.0

        t = theme
        tick_sz = inset? ? [t.tick_size * 0.82, 8.5].max : t.tick_size
        sample_labels = x_ticks.each_with_index.map do |xv, i|
          (@custom_xticklabels && @custom_xticklabels[i]) || transform.format_x(xv)
        end
        avg_w = TextMetrics.max_width(sample_labels, size: tick_sz) + 10.0
        max_visible = [(plot_width / avg_w).floor, 2].max
        return 1 if x_ticks.length <= max_visible

        (x_ticks.length.to_f / max_visible).ceil
      end

      # Integer stride for y-tick labels so dense ones (a 60-row heatmap) never overlap vertically.
      def compute_ytick_label_stride(y_ticks, plot_height)
        return 1 if y_ticks.length <= 2

        tick_sz = inset? ? [theme.tick_size * 0.82, 8.5].max : theme.tick_size
        max_visible = [(plot_height / (tick_sz * 1.35)).floor, 2].max
        return 1 if y_ticks.length <= max_visible

        (y_ticks.length.to_f / max_visible).ceil
      end

      def apply_aspect_ratio(box, xlim, ylim, aspect)
        ratio = if aspect.to_s == "equal" then 1.0
                elsif aspect.is_a?(Numeric) then aspect.to_f
                else return box # :auto and anything else
                end
        return box if ratio <= 0 || !ratio.finite?

        dx = (xlim[1] - xlim[0]).abs
        dy = (ylim[1] - ylim[0]).abs
        return box if dx < 1e-12 || dy < 1e-12

        target_wh = (dx / dy) / ratio
        curr_wh = box[:width] / box[:height]
        if curr_wh > target_wh
          new_w = box[:height] * target_wh
          { x: box[:x] + (box[:width] - new_w) / 2.0, y: box[:y], width: new_w, height: box[:height] }
        else
          new_h = box[:width] / target_wh
          { x: box[:x], y: box[:y] + (box[:height] - new_h) / 2.0, width: box[:width], height: new_h }
        end
      end

      def layout_inline_legend_rows(entries, max_width)
        t = theme
        swatch_w = 16.0
        gap = 6.0
        item_gap = 16.0
        rows = []
        current_row = []
        curr_w = 0.0

        entries.each do |entry|
          w = swatch_w + gap + TextMetrics.width(entry[:label], size: t.legend_size)
          if !current_row.empty? && (curr_w + item_gap + w) > max_width
            rows << current_row
            current_row = []
            curr_w = 0.0
          end
          current_row << entry.merge(width: w)
          curr_w += (current_row.length > 1 ? item_gap : 0.0) + w
        end
        rows << current_row unless current_row.empty?
        rows
      end

      # Renders collision-free direct end-of-line series labels (Impeccable direct labeling).
      def draw_direct_labels(renderer, transform, box)
        anchors = @series.filter_map do |s|
          s.respond_to?(:direct_label_anchor) ? s.direct_label_anchor(transform) : nil
        end
        return if anchors.empty?

        t = theme
        min_y = box[:y] + 7.0
        max_y = box[:y] + box[:height] - 7.0
        min_gap = 14.5

        max_y = min_y if max_y < min_y # a plot area shorter than two labels
        anchors = anchors.select { |a| a[:y].finite? }
        items = anchors.map { |a| a.merge(label_y: a[:y].clamp(min_y, max_y)) }.sort_by { |a| a[:label_y] }

        14.times do
          moved = false
          (0...(items.length - 1)).each do |i|
            overlap = min_gap - (items[i + 1][:label_y] - items[i][:label_y])
            next unless overlap > 0.01

            shift = overlap / 2.0
            items[i][:label_y] = (items[i][:label_y] - shift).clamp(min_y, max_y)
            items[i + 1][:label_y] = (items[i + 1][:label_y] + shift).clamp(min_y, max_y)
            moved = true
          end
          break unless moved
        end

        label_x = box[:x] + box[:width] + 8.0
        items.each do |item|
          if (item[:label_y] - item[:y]).abs > 2.5 || (box[:x] + box[:width] - item[:x]).abs > 3.0
            renderer.draw_line(
              [item[:x] + 2.0, box[:x] + box[:width]].min, item[:y],
              label_x - 3.0, item[:label_y],
              stroke: item[:color], stroke_width: 0.9, alpha: 0.55
            )
          end
          renderer.draw_text(
            label_x, item[:label_y], item[:label],
            color: item[:color], size: t.legend_size, weight: 600,
            anchor: :start, baseline: :central, family: active_font_family
          )
        end
      end
    end
  end
end
