# frozen_string_literal: true

require_relative "../errors"

module Rbplot
  # Pluggable backend registry and abstract vector/raster/terminal renderer interface.
  module Backends
    @registry = {}

    class << self
      def register(name, klass)
        @registry[name.to_sym] = klass
      end

      def available
        @registry.keys
      end

      def build(name, figure)
        key = name.to_s.downcase.to_sym
        key = :svg if key == :default
        key = :terminal if key == :unicode || key == :ascii || key == :ansi
        klass = @registry[key]
        unless klass
          raise BackendUnavailableError,
                "Unknown backend #{name.inspect}. Registered backends: #{@registry.keys.join(', ')}"
        end

        klass.new(figure)
      end
    end

    # Abstract renderer contract implemented by every backend
    # (SVG, PDF, PNG, interactive HTML, Unicode Braille Terminal, SceneGraph JSON).
    class Base
      attr_reader :figure

      def initialize(figure)
        @figure = figure
      end

      def begin_figure(width:, height:, background:, responsive: true, accessible_title: nil, accessible_desc: nil)
        raise NotImplementedError
      end

      def end_figure; end

      def with_clip(_x, _y, _width, _height)
        yield
      end

      # Optional grouping hooks for interactive backends (legend toggling, inspection).
      def with_series(id:, label: nil, color: nil)
        _ = id
        _ = label
        _ = color
        yield
      end

      # Optional semantic grouping (SVG emits <g class=...>), e.g. the x axis so the
      # interactive widget can re-tick it on zoom.
      def with_group(_css_class)
        yield
      end

      # A GPU backend takes over drawing of large point and line series (see WebglBackend).
      # Returns true when the series was captured and must not draw itself.
      def capture_gpu(_series, _transform)
        false
      end

      def with_legend_item(series_id:, label: nil)
        _ = series_id
        _ = label
        yield
      end

      # Optional plot-area metadata hook for interactive crosshairs.
      def register_plot_area(box:, xlim:, ylim:, xscale: :linear, yscale: :linear, polar: false)
        _ = box
        _ = xlim
        _ = ylim
        _ = xscale
        _ = yscale
        _ = polar
      end

      # Optional point registry hook for nearest-point snapping tooltips and CSV export in interactive HTML.
      def register_interactive_points(series_id:, label:, color:, points:)
        _ = series_id
        _ = label
        _ = color
        _ = points
      end

      def draw_line(_x1, _y1, _x2, _y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        raise NotImplementedError
      end

      def draw_polyline(_points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        raise NotImplementedError
      end

      def draw_polygon(_points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        raise NotImplementedError
      end

      # Subtle vertical fade-out area fill (Impeccable editorial area chart treatment).
      # Backends without native gradient polygons inherit a clean translucent fallback.
      def draw_area_gradient(points, color:, top_alpha: 0.22, bottom_alpha: 0.0)
        draw_polygon(points, fill: color, stroke: nil, alpha: (top_alpha + bottom_alpha) * 0.65)
      end

      def draw_rect(_x, _y, _width, _height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        raise NotImplementedError
      end

      def draw_gradient_rect(_x, _y, _width, _height, stops:, stroke: nil, stroke_width: 0.7)
        raise NotImplementedError
      end

      def draw_circle(cx, cy, r, fill: nil, stroke: nil, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        steps = 64
        pts = (0..steps).map do |i|
          a = 2.0 * Math::PI * i / steps
          [cx + Math.cos(a) * r, cy + Math.sin(a) * r]
        end
        draw_polygon(pts[0...-1], fill: fill, stroke: nil, alpha: alpha) if fill && fill != "none"
        if stroke && stroke_width > 0
          draw_polyline(pts, stroke: stroke, stroke_width: stroke_width, dasharray: dasharray, alpha: alpha)
        end
      end

      def draw_marker(_x, _y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        raise NotImplementedError
      end

      # Whether #draw_image is available. Dense marker layers are rasterized into one
      # image on backends that support it and drawn as vector marks elsewhere.
      def supports_images?
        false
      end

      # Pixels per logical unit at which images for this backend should be rasterized.
      def raster_scale
        2.0
      end

      # Pixels per logical unit for density images of big scatters (Rbplot::Density).
      # One cell per CSS pixel keeps a 1M-point SVG near 100 KB; PNG matches its own scale.
      def density_scale
        1.0
      end

      # Draws a Raster::Canvas stretched over the logical box (x, y, width, height).
      def draw_image(_x, _y, _width, _height, _canvas)
        raise NotImplementedError
      end

      def draw_wedge(_cx, _cy, _inner_r, _outer_r, _start_deg, _end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        raise NotImplementedError
      end

      def draw_arrow(_x1, _y1, _x2, _y2, color:, stroke_width: 1.3, alpha: 1.0)
        raise NotImplementedError
      end

      def draw_text(_x, _y, _text, color:, size: 12.0, weight: 400, anchor: :start, baseline: :auto,
                    rotate: 0.0, family: nil, alpha: 1.0, tabular_nums: false, letter_spacing: nil)
        raise NotImplementedError
      end

      def save(_path)
        raise NotImplementedError
      end

      def view
        raise NotImplementedError
      end
    end
  end
end
