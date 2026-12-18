# frozen_string_literal: true

require "json"
require_relative "../backends/scene_graph_backend"
require_relative "../backends/png_backend"

module Rbplot
  module Agent
    # Deterministic visual regression & snapshot diffing engine (`Rbplot.diff(fig_a, fig_b)`).
    # Compares two Figures structurally via their SceneGraph (geometry, bounds, text labels,
    # colors, axis limits) and optionally pixel-by-pixel via pure-Ruby RGBA raster buffers.
    module Snapshot
      class DiffResult
        attr_reader :changes, :pixel_diff, :summary

        def initialize(changes:, pixel_diff: nil, summary: {})
          @changes = changes
          @pixel_diff = pixel_diff
          @summary = summary
        end

        def structural_identical?
          @changes.empty?
        end

        def identical?
          return structural_identical? unless @pixel_diff

          structural_identical? && @pixel_diff[:diff_pixels].zero?
        end

        def to_h
          {
            identical: identical?,
            structural_identical: structural_identical?,
            change_count: @changes.length,
            changes: @changes,
            pixel_diff: @pixel_diff,
            summary: @summary
          }
        end

        def to_json(pretty: false)
          pretty ? JSON.pretty_generate(to_h) : JSON.generate(to_h)
        end

        def to_markdown
          status = identical? ? "IDENTICAL" : "CHANGED (#{@changes.length} structural diff(s))"
          lines = ["### Rbplot Snapshot Diff — **#{status}**"]
          @changes.each { |c| lines << "- `#{c[:kind]}`: #{c[:message]}" }
          if @pixel_diff
            pct = (@pixel_diff[:diff_ratio] * 100.0).round(3)
            lines << "- Pixel diff: #{@pixel_diff[:diff_pixels]}/#{@pixel_diff[:total_pixels]} pixels changed (#{pct}%, max delta #{@pixel_diff[:max_channel_delta]})"
          end
          lines.join("\n")
        end
      end

      module_function

      # Compares two `Rbplot::Figure` instances (or scene-graph hashes) deterministically.
      def diff(fig_a, fig_b, pixel: false, pixel_tolerance: 2, pos_tolerance: 1.5)
        sg_a = fig_a.is_a?(Hash) ? fig_a : capture_scene_graph(fig_a)
        sg_b = fig_b.is_a?(Hash) ? fig_b : capture_scene_graph(fig_b)

        changes = []
        diff_canvas(sg_a[:canvas], sg_b[:canvas], changes)
        diff_plot_areas(sg_a[:plot_areas], sg_b[:plot_areas], pos_tolerance, changes)
        diff_texts(sg_a[:texts], sg_b[:texts], pos_tolerance, changes)
        diff_element_counts(sg_a[:elements], sg_b[:elements], changes)

        px_diff = nil
        if pixel && fig_a.is_a?(Figure) && fig_b.is_a?(Figure)
          px_diff = diff_pixels(fig_a, fig_b, tolerance: pixel_tolerance)
        end

        DiffResult.new(
          changes: changes,
          pixel_diff: px_diff,
          summary: {
            elements_a: sg_a[:elements].length,
            elements_b: sg_b[:elements].length,
            texts_a: sg_a[:texts].length,
            texts_b: sg_b[:texts].length
          }
        )
      end

      def capture_scene_graph(figure)
        sg = Backends::SceneGraphBackend.new(figure)
        figure.render_to(sg)
        sg.to_h
      end

      def diff_canvas(a, b, changes)
        if a[:width] != b[:width] || a[:height] != b[:height]
          changes << { kind: "canvas_size", message: "Canvas resized from #{a[:width]}x#{a[:height]} to #{b[:width]}x#{b[:height]}." }
        end
        if a[:background] != b[:background]
          changes << { kind: "canvas_background", message: "Background changed from #{a[:background]} to #{b[:background]}." }
        end
      end

      def diff_plot_areas(areas_a, areas_b, tol, changes)
        if areas_a.length != areas_b.length
          changes << { kind: "subplot_count", message: "Plot area count changed from #{areas_a.length} to #{areas_b.length}." }
          return
        end

        areas_a.zip(areas_b).each_with_index do |(a, b), i|
          if a[:xlim] != b[:xlim]
            changes << { kind: "xlim_changed", message: "Panel ##{i + 1} xlim changed from #{a[:xlim]} to #{b[:xlim]}." }
          end
          if a[:ylim] != b[:ylim]
            changes << { kind: "ylim_changed", message: "Panel ##{i + 1} ylim changed from #{a[:ylim]} to #{b[:ylim]}." }
          end
          %i[x y width height].each do |k|
            next if (a[:box][k] - b[:box][k]).abs <= tol

            changes << { kind: "plot_box_moved", message: "Panel ##{i + 1} box.#{k} shifted from #{a[:box][k]} to #{b[:box][k]}." }
          end
        end
      end

      def diff_texts(texts_a, texts_b, tol, changes)
        map_a = texts_a.group_by { |t| t[:plain_text] }
        map_b = texts_b.group_by { |t| t[:plain_text] }

        (map_a.keys - map_b.keys).each do |removed|
          changes << { kind: "text_removed", message: "Text label removed: \"#{removed}\"." }
        end
        (map_b.keys - map_a.keys).each do |added|
          changes << { kind: "text_added", message: "Text label added: \"#{added}\"." }
        end

        (map_a.keys & map_b.keys).each do |lbl|
          ta = map_a[lbl].first
          tb = map_b[lbl].first
          if (ta[:x] - tb[:x]).abs > tol || (ta[:y] - tb[:y]).abs > tol
            changes << { kind: "text_moved", message: "Text \"#{lbl}\" moved from (#{ta[:x]}, #{ta[:y]}) to (#{tb[:x]}, #{tb[:y]})." }
          end
          if ta[:color] != tb[:color]
            changes << { kind: "text_color", message: "Text \"#{lbl}\" color changed from #{ta[:color]} to #{tb[:color]}." }
          end
        end
      end

      def diff_element_counts(els_a, els_b, changes)
        counts_a = els_a.group_by { |e| e[:kind] }.transform_values(&:length)
        counts_b = els_b.group_by { |e| e[:kind] }.transform_values(&:length)
        (counts_a.keys | counts_b.keys).each do |kind|
          ca = counts_a[kind] || 0
          cb = counts_b[kind] || 0
          next if ca == cb

          changes << { kind: "element_count", message: "#{kind} count changed from #{ca} to #{cb}." }
        end
      end

      def diff_pixels(fig_a, fig_b, tolerance: 2)
        ba = Backends::PngBackend.new(fig_a)
        ba.native = false
        fig_a.render_to(ba)
        bb = Backends::PngBackend.new(fig_b)
        bb.native = false
        fig_b.render_to(bb)

        buf_a = ba.rgba_buffer
        buf_b = bb.rgba_buffer
        if buf_a.bytesize != buf_b.bytesize
          return {
            dimension_mismatch: true,
            diff_pixels: [buf_a.bytesize, buf_b.bytesize].max / 4,
            total_pixels: [buf_a.bytesize, buf_b.bytesize].max / 4,
            diff_ratio: 1.0,
            max_channel_delta: 255
          }
        end

        total = buf_a.bytesize / 4
        diff_px = 0
        max_delta = 0
        bytes_a = buf_a.bytes
        bytes_b = buf_b.bytes

        i = 0
        len = bytes_a.length
        while i < len
          dr = (bytes_a[i] - bytes_b[i]).abs
          dg = (bytes_a[i + 1] - bytes_b[i + 1]).abs
          db = (bytes_a[i + 2] - bytes_b[i + 2]).abs
          da = (bytes_a[i + 3] - bytes_b[i + 3]).abs
          d = [dr, dg, db, da].max
          max_delta = d if d > max_delta
          diff_px += 1 if d > tolerance
          i += 4
        end

        {
          dimension_mismatch: false,
          diff_pixels: diff_px,
          total_pixels: total,
          diff_ratio: total > 0 ? (diff_px.to_f / total).round(6) : 0.0,
          max_channel_delta: max_delta
        }
      end
    end
  end
end
