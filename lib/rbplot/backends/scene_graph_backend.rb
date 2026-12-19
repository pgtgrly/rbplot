# frozen_string_literal: true

require "json"
require_relative "base"
require_relative "../color"
require_relative "../mathtext"

module Rbplot
  module Backends
    # Deterministic Vector Scene Graph introspection backend (`:scene_graph`).
    # Captures exact rendered bounding boxes, text geometry, colors, plot areas, and legend/series
    # structure in pure Ruby (< 2ms), enabling zero-vision-token visual QA (`fig.critique`),
    # programmatic inspection (`fig.scene_graph`), and structural snapshot diffing (`Rbplot::Snapshot.diff`).
    class SceneGraphBackend < Base
      attr_reader :canvas, :plot_areas, :elements, :texts

      def initialize(figure)
        super(figure)
        @canvas = {}
        @plot_areas = []
        @elements = []
        @texts = []
        @clip_depth = 0
        @current_series = nil
        @in_legend = false
      end

      def begin_figure(width:, height:, background:, responsive: true, accessible_title: nil, accessible_desc: nil)
        @canvas = {
          width: width.to_f,
          height: height.to_f,
          background: background,
          responsive: responsive,
          accessible_title: accessible_title,
          accessible_desc: accessible_desc
        }
        @plot_areas = []
        @elements = []
        @texts = []
        @clip_depth = 0
        @current_series = nil
        @in_legend = false
      end

      def end_figure; end

      def with_clip(_x, _y, _width, _height)
        @clip_depth += 1
        yield
      ensure
        @clip_depth -= 1
      end

      def with_series(id:, label: nil, color: nil)
        prev = @current_series
        @current_series = { id: id, label: label, color: color }
        yield
      ensure
        @current_series = prev
      end

      def with_legend_item(series_id:, label: nil)
        prev = @in_legend
        @in_legend = { series_id: series_id, label: label }
        yield
      ensure
        @in_legend = prev
      end

      def register_plot_area(box:, xlim:, ylim:, xscale: :linear, yscale: :linear, polar: false)
        @plot_areas << {
          box: {
            x: round2(box[:x]),
            y: round2(box[:y]),
            width: round2(box[:width]),
            height: round2(box[:height])
          },
          # Significant digits, not decimal places: data around 1e-27 keeps its limits.
          xlim: xlim.map { |v| sig(v) },
          ylim: ylim.map { |v| sig(v) },
          xscale: xscale.to_sym,
          yscale: yscale.to_sym,
          polar: polar
        }
      end

      def draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        xs = [x1.to_f, x2.to_f]
        ys = [y1.to_f, y2.to_f]
        record_element(
          kind: :line,
          bbox: bbox_from_coords(xs, ys),
          stroke: stroke,
          stroke_width: stroke_width.to_f,
          dasharray: dasharray,
          alpha: alpha.to_f
        )
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return if points.empty?

        xs = points.map { |p| p[0].to_f }
        ys = points.map { |p| p[1].to_f }
        record_element(
          kind: :polyline,
          point_count: points.length,
          bbox: bbox_from_coords(xs, ys),
          stroke: stroke,
          stroke_width: stroke_width.to_f,
          dasharray: dasharray,
          alpha: alpha.to_f
        )
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return if points.empty?

        xs = points.map { |p| p[0].to_f }
        ys = points.map { |p| p[1].to_f }
        record_element(
          kind: :polygon,
          point_count: points.length,
          bbox: bbox_from_coords(xs, ys),
          fill: fill,
          stroke: stroke,
          stroke_width: stroke_width.to_f,
          alpha: alpha.to_f
        )
      end

      def draw_area_gradient(points, color:, top_alpha: 0.22, bottom_alpha: 0.0)
        draw_polygon(points, fill: color, stroke: nil, alpha: (top_alpha + bottom_alpha) * 0.5)
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        _ = rx
        record_element(
          kind: :rect,
          bbox: { x: round2(x), y: round2(y), width: round2(width.to_f.abs), height: round2(height.to_f.abs) },
          fill: fill,
          stroke: stroke,
          stroke_width: stroke_width.to_f,
          alpha: alpha.to_f,
          tooltip: tooltip
        )
      end

      def draw_gradient_rect(x, y, width, height, stops:, stroke: nil, stroke_width: 0.7)
        record_element(
          kind: :gradient_rect,
          bbox: { x: round2(x), y: round2(y), width: round2(width), height: round2(height) },
          stops: stops.length,
          stroke: stroke,
          stroke_width: stroke_width.to_f
        )
      end

      # A scatter drawn as a density image (Artist::ScatterSeries#aggregated?): one element
      # for the whole layer instead of one marker per point.
      def draw_density_summary(x, y, width, height, points:, color:)
        record_element(
          kind: :density_image,
          bbox: { x: round2(x), y: round2(y), width: round2(width), height: round2(height) },
          fill: color,
          point_count: points,
          # Mostly translucent: never treated as an opaque background behind text.
          alpha: 0.3
        )
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        r = size.to_f / 2.0
        record_element(
          kind: :marker,
          shape: shape,
          bbox: { x: round2(x.to_f - r), y: round2(y.to_f - r), width: round2(size.to_f), height: round2(size.to_f) },
          fill: color,
          stroke: edgecolor,
          stroke_width: edgewidth.to_f,
          alpha: alpha.to_f,
          tooltip: tooltip
        )
      end

      def draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        _ = inner_r
        _ = start_deg
        _ = end_deg
        r = outer_r.to_f
        record_element(
          kind: :wedge,
          bbox: { x: round2(cx.to_f - r), y: round2(cy.to_f - r), width: round2(r * 2.0), height: round2(r * 2.0) },
          fill: fill,
          stroke: stroke,
          stroke_width: stroke_width.to_f,
          alpha: alpha.to_f,
          tooltip: tooltip
        )
      end

      def draw_arrow(x1, y1, x2, y2, color:, stroke_width: 1.3, alpha: 1.0)
        record_element(
          kind: :arrow,
          bbox: bbox_from_coords([x1.to_f, x2.to_f], [y1.to_f, y2.to_f]),
          stroke: color,
          stroke_width: stroke_width.to_f,
          alpha: alpha.to_f
        )
      end

      def draw_text(x, y, text, color:, size: 12.0, weight: 400, anchor: :start, baseline: :auto,
                    rotate: 0.0, family: nil, alpha: 1.0, tabular_nums: false, letter_spacing: nil)
        _ = family
        _ = tabular_nums
        _ = letter_spacing
        str = text.to_s
        return if str.empty?

        bbox = estimate_text_bbox(x.to_f, y.to_f, str, size.to_f, anchor, baseline, rotate.to_f)
        node = {
          kind: :text,
          text: str,
          plain_text: MathText.to_unicode(str),
          x: round2(x),
          y: round2(y),
          size: round2(size),
          weight: weight,
          anchor: anchor.to_sym,
          baseline: baseline.to_sym,
          rotate: round2(rotate),
          color: color,
          alpha: alpha.to_f,
          bbox: bbox,
          clipped: @clip_depth > 0,
          in_legend: @in_legend ? true : false,
          series_id: @current_series ? @current_series[:id] : nil
        }
        @texts << node
        @elements << node
      end

      def to_h
        {
          schema: "rbplot.scene_graph.v1",
          canvas: @canvas,
          plot_areas: @plot_areas,
          counts: {
            total_elements: @elements.length,
            texts: @texts.length,
            plot_areas: @plot_areas.length
          },
          texts: @texts,
          elements: @elements
        }
      end

      def to_json(pretty: false)
        pretty ? JSON.pretty_generate(to_h) : JSON.generate(to_h)
      end

      def save(path)
        yield if block_given?
        File.write(path, to_json(pretty: true))
        path
      end

      def view
        yield if block_given?
        to_h
      end

      private

      def record_element(attrs)
        @elements << attrs.merge(
          clipped: @clip_depth > 0,
          in_legend: @in_legend ? true : false,
          series_id: @current_series ? @current_series[:id] : nil
        )
      end

      def sig(v)
        f = v.to_f
        f.zero? || !f.finite? ? f : f.round(9 - Math.log10(f.abs).floor)
      end

      def bbox_from_coords(xs, ys)
        min_x, max_x = xs.minmax
        min_y, max_y = ys.minmax
        {
          x: round2(min_x),
          y: round2(min_y),
          width: round2(max_x - min_x),
          height: round2(max_y - min_y)
        }
      end

      # Estimates realistic axis-aligned pixel bounding box for SVG/PDF/PNG text.
      def estimate_text_bbox(x, y, text, size, anchor, baseline, rotate_deg)
        w = [TextMetrics.width(text, size: size), size * 0.3].max
        h = size * 1.12

        left = case anchor.to_sym
               when :middle then x - w / 2.0
               when :end then x - w
               else x
               end

        top = case baseline.to_sym
              when :central, :middle then y - h / 2.0
              when :hanging then y
              else y - h * 0.82
              end

        if rotate_deg.abs > 0.5
          rad = rotate_deg * Math::PI / 180.0
          cos = Math.cos(rad)
          sin = Math.sin(rad)
          corners = [
            [left, top],
            [left + w, top],
            [left + w, top + h],
            [left, top + h]
          ].map do |cx, cy|
            dx = cx - x
            dy = cy - y
            [x + dx * cos - dy * sin, y + dx * sin + dy * cos]
          end
          return bbox_from_coords(corners.map(&:first), corners.map(&:last))
        end

        { x: round2(left), y: round2(top), width: round2(w), height: round2(h) }
      end

      def round2(v)
        v.to_f.round(2)
      end
    end

    register(:scene_graph, SceneGraphBackend)
  end
end
