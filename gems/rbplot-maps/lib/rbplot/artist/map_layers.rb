# frozen_string_literal: true

module Rbplot
  module Geo
    module_function

    # Signed shoelace area of a ring in projected units.
    def ring_area(ring)
      return 0.0 if ring.length < 3

      sum = 0.0
      ring.each_with_index do |(x0, y0), i|
        x1, y1 = ring[(i + 1) % ring.length]
        sum += x0 * y1 - x1 * y0
      end
      sum / 2.0
    end

    # Area of a feature's projected rings (even-odd: holes subtract).
    def rings_area(rings)
      rings.sum { |r| ring_area(r).abs }.then do |total|
        holes = rings.select { |r| rings.any? { |o| !o.equal?(r) && inside_ring?(r.first, o) } }
        total - 2 * holes.sum { |r| ring_area(r).abs }
      end
    end

    # Area-weighted centroid of the largest ring (the mainland of a multipolygon).
    def centroid(rings)
      ring = rings.max_by { |r| ring_area(r).abs }
      return nil unless ring

      a = ring_area(ring)
      return [ring.sum(&:first) / ring.length, ring.sum(&:last) / ring.length] if a.abs < 1e-12

      cx = 0.0
      cy = 0.0
      ring.each_with_index do |(x0, y0), i|
        x1, y1 = ring[(i + 1) % ring.length]
        f = x0 * y1 - x1 * y0
        cx += (x0 + x1) * f
        cy += (y0 + y1) * f
      end
      [cx / (6 * a), cy / (6 * a)]
    end

    def inside_ring?(pt, ring)
      x, y = pt
      inside = false
      j = ring.length - 1
      ring.each_with_index do |(xi, yi), i|
        xj, yj = ring[j]
        inside = !inside if ((yi > y) != (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi).to_f + xi)
        j = i
      end
      inside
    end

    # Even-odd point-in-feature test over all rings (so holes and lakes stay empty).
    def inside?(pt, rings)
      rings.count { |r| inside_ring?(pt, r) }.odd?
    end

    # `count` points spread uniformly at random inside a feature's rings.
    def random_points(rings, count, rng)
      outer = rings.map { |r| [r, ring_area(r).abs] }.reject { |_, a| a <= 0 }
      total = outer.sum(&:last)
      return [] if total <= 0 || count <= 0

      bboxes = outer.map do |r, a|
        xs = r.map(&:first)
        ys = r.map(&:last)
        [r, a, xs.min, xs.max, ys.min, ys.max]
      end
      out = []
      tries = 0
      while out.length < count && tries < count * 60
        tries += 1
        pick = rng.rand * total
        _, _, x0, x1, y0, y1 = bboxes.find { |b| (pick -= b[1]) <= 0 } || bboxes.last
        pt = [x0 + rng.rand * (x1 - x0), y0 + rng.rand * (y1 - y0)]
        out << pt if inside?(pt, rings)
      end
      out
    end

    # Slippy-map tile servers (web mercator, 256 px tiles). Check each provider's usage policy:
    # the OpenStreetMap servers are for light use and require the attribution shown.
    TILE_PROVIDERS = {
      osm: { url: "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
             attribution: "© OpenStreetMap contributors", maxzoom: 19 },
      carto_light: { url: "https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png",
                     attribution: "© OpenStreetMap contributors © CARTO", maxzoom: 20, subdomains: "abcd" },
      carto_dark: { url: "https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png",
                    attribution: "© OpenStreetMap contributors © CARTO", maxzoom: 20, subdomains: "abcd" }
    }.freeze

    # Tiles covering a mercator view [x0, x1, y0, y1] (degrees, as Geo.project(:mercator) gives)
    # drawn `px_width` pixels wide: [[z, x, y, left, top, size_deg], ...], or [] when too many.
    def tiles_for(view, px_width, maxzoom: 19, limit: 256)
      x0, x1, y0, y1 = view
      span = (x1 - x0).abs
      return [] if span <= 0 || px_width <= 0

      ppd = px_width / span
      z = Math.log2([ppd * 360.0 / 256.0, 1e-9].max).ceil.clamp(0, maxzoom)
      n = 2**z
      deg = 360.0 / n
      tx0 = ((x0 + 180) / deg).floor
      tx1 = ((x1 + 180) / deg).ceil - 1 # a view ending on a tile edge does not need the next tile
      ty0 = ((180 - y1) / deg).floor.clamp(0, n - 1)
      ty1 = (((180 - y0) / deg).ceil - 1).clamp(0, n - 1)
      return [] if (tx1 - tx0 + 1) * (ty1 - ty0 + 1) > limit

      (ty0..ty1).flat_map do |ty|
        (tx0..tx1).map { |tx| [z, tx % n, ty, tx * deg - 180, 180 - ty * deg, deg] }
      end
    end

    def tile_url(template, z, x, y, subdomains: nil, retina: false)
      s = subdomains.to_s.empty? ? "" : subdomains[(x + y) % subdomains.length]
      template.gsub("{z}", z.to_s).gsub("{x}", x.to_s).gsub("{y}", y.to_s).gsub("{s}", s).gsub("{r}", retina ? "@2x" : "")
    end
  end

  module Artist
    # Slippy-map tiles under a mercator map (Axes#tiles). Drawn as images in SVG and in the
    # interactive HTML/WebGL widgets, which fetch new tiles as you zoom and pan; PNG and PDF
    # output leave them out (rbplot does not download anything while rendering).
    class TileLayer < Base
      attr_reader :template, :attribution, :maxzoom, :subdomains, :alpha

      def initialize(template, attribution:, maxzoom: 19, subdomains: nil, opacity: 1.0, zorder: -1)
        super(zorder: zorder, alpha: opacity, label: nil)
        @template = template
        @attribution = attribution
        @maxzoom = maxzoom.to_i
        @subdomains = subdomains
      end

      def data_bounds
        nil
      end

      def legend_entries
        []
      end

      def draw(renderer, transform)
        return unless @visible

        box = transform.plot_box
        view = [transform.xlim[0], transform.xlim[1], transform.ylim[0], transform.ylim[1]].map(&:to_f)
        if renderer.respond_to?(:draw_tiles)
          renderer.draw_tiles(self, box, view, transform)
        else
          Fonts.warn_once(:tiles_static, "map tiles appear in SVG, HTML and WebGL output; #{renderer.class.name.split('::').last.sub('Backend', '')} output draws the map without them")
        end
        return if @attribution.to_s.empty?

        renderer.draw_text(box[:x] + box[:width] - 4, box[:y] + box[:height] - 4, @attribution,
                           color: renderer.figure&.theme&.caption_color || "#6b6b6b", size: 7.5, anchor: :end)
      end

      def options_json
        { url: @template, maxzoom: @maxzoom, subdomains: @subdomains.to_s, opacity: @alpha.to_f }
      end
    end

    # Packed circles (Dorling) or shrunken regions (non-contiguous) sized by value
    # (Axes#cartogram).
    class CartogramSeries < Base
      attr_reader :cmap, :vmin, :vmax, :shapes

      def initialize(features, values, projection:, kind: :dorling, color_values: nil, cmap: :viridis,
                     fill: 0.55, iterations: 160, labels: true, format: :auto, edgecolor: nil, zorder: 2, alpha: 1.0)
        super(zorder: zorder, alpha: alpha, label: nil)
        @kind = kind.to_sym
        raise InvalidStyleError, "kind must be :dorling or :noncontiguous" unless %i[dorling noncontiguous].include?(@kind)

        @cmap = cmap.to_sym
        @labels = labels
        @format = format
        @edgecolor = edgecolor
        lookup = values.to_h { |k, v| [k.to_s.downcase, v.to_f] }
        colors = (color_values || values).to_h { |k, v| [k.to_s.downcase, v.to_f] }
        @shapes = features.filter_map do |f|
          key = f.keys.find { |k| lookup.key?(k) }
          rings = f.rings.map { |r| r.map { |lon, lat| Geo.project(lon, lat, projection) } }
          base = { name: f.name, rings: rings, value: key ? lookup[key] : nil,
                   color_value: key ? colors[key] : nil, area: Geo.rings_area(rings), center: Geo.centroid(rings) }
          base if base[:center]
        end
        found = @shapes.filter_map { |s| s[:color_value] }.select(&:finite?)
        @vmin = (found.min || 0.0).to_f
        @vmax = (found.max || 1.0).to_f
        @kind == :dorling ? place_circles(fill, iterations) : shrink_shapes
      end

      def colormapped?
        true
      end

      def auto_colorbar?
        true
      end

      def legend_entries
        []
      end

      def data_bounds
        pts = @shapes.flat_map { |s| s[:rings].flatten(1) }
        xmin, xmax = Data.finite_minmax(pts.map(&:first))
        ymin, ymax = Data.finite_minmax(pts.map(&:last))
        return nil unless xmin && ymin

        { xmin: xmin, xmax: xmax, ymin: ymin, ymax: ymax }
      end

      def interactive_points(transform)
        @shapes.filter_map do |s|
          next unless s[:value]

          cx, cy = s[:pos] || s[:center]
          px, py = transform.data_to_px(cx, cy)
          [px.round(1), py.round(1), s[:name], Ticker.format_number(s[:value], style: @format)]
        end
      end

      def draw(renderer, transform)
        return unless @visible

        theme = renderer.figure&.theme
        outline = theme&.grid_color || "#e4e2dc"
        edge = @edgecolor || theme&.figure_facecolor || "#ffffff"
        @shapes.each do |s|
          s[:rings].each do |ring|
            renderer.draw_polygon(ring.map { |x, y| transform.data_to_px(x, y) }, fill: nil, stroke: outline,
                                                                                    stroke_width: 0.6, alpha: 1.0)
          end
        end
        ordered = @shapes.select { |s| s[:value] }.sort_by { |s| -(s[:radius] || 0) }
        ordered.each do |s|
          color = color_for(s[:color_value])
          if @kind == :dorling
            cx, cy = transform.data_to_px(*s[:pos])
            ex, = transform.data_to_px(s[:pos][0] + s[:radius], s[:pos][1])
            r = (ex - cx).abs
            renderer.draw_circle(cx, cy, r, fill: color, stroke: edge, stroke_width: 0.8, alpha: @alpha)
            label_circle(renderer, s, cx, cy, r, color) if @labels
          else
            s[:scaled].each do |ring|
              renderer.draw_polygon(ring.map { |x, y| transform.data_to_px(x, y) }, fill: color, stroke: edge,
                                                                                    stroke_width: 0.5, alpha: @alpha)
            end
          end
        end
      end

      private

      def color_for(value)
        return "#cccccc" unless value&.finite?

        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : @vmax - @vmin
        Color.colormap(@cmap, 0.12 + 0.88 * ((value - @vmin) / span).clamp(0.0, 1.0))
      end

      def label_circle(renderer, shape, cx, cy, r, color)
        text = shape[:name].to_s
        size = (r * 0.42).clamp(0, 11.0)
        return if size < 6.5 || TextMetrics.width(text, size: size) > r * 1.8

        ink = Color.relative_luminance(color) > 0.4 ? "#1a1a1a" : "#ffffff"
        renderer.draw_text(cx, cy, text, color: ink, size: size, anchor: :middle, baseline: :central, weight: 600)
      end

      # Circle areas proportional to value; together they cover `fill` of the regions' area.
      # Overlaps are pushed apart while each circle is pulled back toward its region.
      def place_circles(fill, iterations)
        live = @shapes.select { |s| s[:value]&.positive? }
        return if live.empty?

        total_area = live.sum { |s| s[:area] }
        total_value = live.sum { |s| s[:value] }
        k = Math.sqrt(fill * total_area / (Math::PI * total_value))
        live.each do |s|
          s[:radius] = k * Math.sqrt(s[:value])
          s[:pos] = s[:center].dup
        end
        pad = live.map { |s| s[:radius] }.max * 0.02
        iterations.times do
          moved = false
          live.each_with_index do |a, i|
            live[(i + 1)..].each do |b|
              dx = b[:pos][0] - a[:pos][0]
              dy = b[:pos][1] - a[:pos][1]
              d = Math.sqrt(dx * dx + dy * dy)
              overlap = a[:radius] + b[:radius] + pad - d
              next unless overlap.positive?

              moved = true
              if d < 1e-9
                dx = 1.0
                dy = 0.0
                d = 1.0
              end
              wa = b[:radius] / (a[:radius] + b[:radius])
              ux = dx / d
              uy = dy / d
              a[:pos][0] -= ux * overlap * wa
              a[:pos][1] -= uy * overlap * wa
              b[:pos][0] += ux * overlap * (1 - wa)
              b[:pos][1] += uy * overlap * (1 - wa)
            end
          end
          live.each do |s|
            s[:pos][0] += (s[:center][0] - s[:pos][0]) * 0.04
            s[:pos][1] += (s[:center][1] - s[:pos][1]) * 0.04
          end
          break unless moved
        end
      end

      # Each region scaled about its centroid so its area is proportional to its value; the
      # densest region keeps its size.
      def shrink_shapes
        # The reference density is a high percentile, not the maximum, so one dense city-state
        # does not shrink every other region to a speck; denser regions keep their full size.
        dens = @shapes.filter_map { |s| s[:value] && s[:area].positive? ? s[:value] / s[:area] : nil }.sort
        top = dens.empty? ? nil : dens[((dens.length - 1) * 0.85).round]
        @shapes.each do |s|
          next s[:scaled] = [] unless s[:value] && top && s[:area].positive?

          f = Math.sqrt((s[:value] / s[:area]) / top).clamp(0.0, 1.0)
          cx, cy = s[:center]
          s[:radius] = f * Math.sqrt(s[:area])
          s[:scaled] = s[:rings].map { |r| r.map { |x, y| [cx + (x - cx) * f, cy + (y - cy) * f] } }
        end
      end
    end
  end
end
