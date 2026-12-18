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
                         preview_ylim: nil)
        t = theme
        cursor_y = cell_box[:y] + (inset? ? 6.0 : 10.0)
        title_y = nil
        subtitle_y = nil
        inline_legend_y = nil

        if @title && !@title.empty?
          tsize = inset? ? [t.title_size * 0.78, 11.0].max : t.title_size
          title_y = cursor_y + tsize * 0.85
          cursor_y += tsize + ((@subtitle && !@subtitle.empty?) ? 5.0 : 8.0)
        end

        if @subtitle && !@subtitle.empty?
          subtitle_y = cursor_y + t.subtitle_size * 0.82
          cursor_y += t.subtitle_size + 9.0
        end

        if inline_legend_rows > 0
          inline_legend_y = cursor_y + 7.0
          cursor_y += inline_legend_rows * 17.0 + 7.0
        end

        cursor_y += 32.0 if has_twin_x && !pie_mode && !polar? && !three_d?

        top_pad = [cursor_y - cell_box[:y], inset? ? 12.0 : 18.0].max
        caption_extra = (@caption && !@caption.empty?) ? 18.0 : 0.0

        if pie_mode || polar? || three_d?
          side = inset? ? 8.0 : 14.0
          right_pad = legend_outside ? 130.0 : side
          right_pad += 58.0 if has_colorbar
          return {
            title_y: title_y,
            subtitle_y: subtitle_y,
            inline_legend_y: inline_legend_y,
            plot_box: {
              x: cell_box[:x] + side,
              y: cell_box[:y] + top_pad,
              width: [cell_box[:width] - side - right_pad, 40.0].max,
              height: [cell_box[:height] - top_pad - side - caption_extra, 40.0].max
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
        bottom_pad += 16.0 if !@hide_xticklabels && @xtick_rotation.abs > 10.0
        bottom_pad += caption_extra

        # Dynamic tight-layout left margin based on actual formatted y-tick label widths
        left_pad = compute_dynamic_left_pad(preview_ylim, cell_box[:width])

        right_pad = inset? ? 10.0 : 22.0
        unless direct_label_texts.empty?
          max_dl = direct_label_texts.map { |s| MathText.display_length(s) }.max || 4
          right_pad = [right_pad, max_dl * (t.legend_size * 0.6) + 22.0].max.clamp(68.0, 170.0)
        end
        right_pad = [right_pad, 64.0].max if has_twin_y
        right_pad += 58.0 if has_colorbar
        right_pad += 125.0 if legend_outside

        {
          title_y: title_y,
          subtitle_y: subtitle_y,
          inline_legend_y: inline_legend_y,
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
        max_chars = if @custom_yticklabels
                      @custom_yticklabels.map { |s| MathText.display_length(s) }.max || 3
                    elsif preview_ylim
                      ticks = compute_ticks(:y, preview_ylim)
                      ticks.map do |yv|
                        lbl = @yscale.is_a?(Scale::Log) ? Ticker.format_log(yv, base: @yscale.base) : Ticker.format_number(yv, style: @yformatter)
                        MathText.display_length(lbl)
                      end.max || 3
                    else
                      4
                    end

        tick_px = max_chars * (t.tick_size * 0.60) + t.tick_length + 12.0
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
        avg_w = (sample_labels.map { |s| MathText.display_length(s) }.max || 3) * (tick_sz * 0.62) + 10.0
        max_visible = [(plot_width / avg_w).floor, 2].max
        return 1 if x_ticks.length <= max_visible

        (x_ticks.length.to_f / max_visible).ceil
      end

      def apply_aspect_ratio(box, xlim, ylim, aspect)
        ratio = aspect == :equal ? 1.0 : aspect.to_f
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
          w = swatch_w + gap + MathText.display_length(entry[:label]) * (t.legend_size * 0.57)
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
