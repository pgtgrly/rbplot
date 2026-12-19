# frozen_string_literal: true

require "securerandom"
require "json"
require_relative "base"
require_relative "../mathtext"

module Rbplot
  module Backends
    # Zero-dependency pure-Ruby SVG 1.1 renderer with Impeccable visual craft:
    # - Tabular numerals (`font-variant-numeric: tabular-nums`) on numeric readouts
    # - Inline MathText `<tspan>` superscripts, subscripts, and Greek/math symbols
    # - Subtle vertical area fade-out gradients
    # - Crisp native `<circle>` polar rings and clean accessible `<title>`/`<desc>`
    # - Series & legend `<g>` grouping hooks for interactive HTML legend toggling
    class SvgBackend < Base
      XML_ESCAPE = {
        "&" => "&amp;",
        "<" => "&lt;",
        ">" => "&gt;",
        '"' => "&quot;",
        "'" => "&#39;"
      }.freeze
      XML_ESCAPE_RE = /[&<>"']/.freeze

      attr_reader :uid, :plot_areas, :interactive_points

      ADAPTIVE_COLOR_MAP = {
        "#faf9f6" => ["--rbp-bg", "#faf9f6", "#111318"],
        "#18181b" => ["--rbp-title", "#18181b", "#f9fafb"],
        "#27272a" => ["--rbp-ink", "#27272a", "#e5e7eb"],
        "#52525b" => ["--rbp-muted", "#52525b", "#9ca3af"],
        "#a1a1aa" => ["--rbp-spine", "#a1a1aa", "#3f4451"],
        "#71717a" => ["--rbp-zero", "#71717a", "#6b7280"],
        "#e4e2dc" => ["--rbp-grid", "#e4e2dc", "#262b36"],
        "#eeece6" => ["--rbp-mgrid", "#eeece6", "#1f242e"],
        "#d4d4d8" => ["--rbp-legborder", "#d4d4d8", "#374151"],
        "#0f766e" => ["--rbp-c0", "#0f766e", "#2dd4bf"],
        "#c2410c" => ["--rbp-c1", "#c2410c", "#fb923c"],
        "#1d4ed8" => ["--rbp-c2", "#1d4ed8", "#60a5fa"],
        "#b45309" => ["--rbp-c3", "#b45309", "#fbbf24"],
        "#7e22ce" => ["--rbp-c4", "#7e22ce", "#c084fc"],
        "#15803d" => ["--rbp-c5", "#15803d", "#4ade80"],
        "#be123c" => ["--rbp-c6", "#be123c", "#fb7185"],
        "#475569" => ["--rbp-c7", "#475569", "#94a3b8"]
      }.freeze

      def initialize(figure)
        super
        # Derived from the chart, so the same chart renders to the same bytes (cacheable,
        # diffable) while different charts on one page still get different ids.
        @uid = "rp#{figure.respond_to?(:dom_seed) ? figure.dom_seed : SecureRandom.hex(4)}"
        @def_counter = 0
        @defs = []
        @elements = []
        @plot_areas = []
        @interactive_points = []
        @svg = nil
      end

      def begin_figure(width:, height:, background:, responsive: true, accessible_title: nil, accessible_desc: nil)
        @width = width.to_f
        @height = height.to_f
        @background = background
        @responsive = responsive
        @accessible_title = accessible_title
        @accessible_desc = accessible_desc
        @defs = []
        @elements = []
        @plot_areas = []
        @interactive_points = []

        if @background && @background != "none" && @background != "transparent"
          @elements << %(<rect x="0" y="0" width="#{fmt(@width)}" height="#{fmt(@height)}" fill="#{esc(@background)}" />)
        end
      end

      def register_interactive_points(series_id:, label:, color:, points:)
        return if points.nil? || points.empty?

        @interactive_points << {
          id: series_id.to_s,
          label: (label || series_id).to_s,
          color: color.to_s,
          area: @plot_areas.length - 1,
          points: points
        }
      end

      def end_figure
        defs_out = @defs
        els_out = @elements

        if figure&.theme&.adaptive?
          defs_out = @defs.map { |d| apply_adaptive_vars(d) }
          els_out = @elements.map { |e| apply_adaptive_vars(e) }
        end

        out = [svg_open_tag] + svg_head_lines
        unless defs_out.empty?
          out << "  <defs>"
          defs_out.each { |d| out << "    #{d}" }
          out << "  </defs>"
        end
        els_out.each { |el| out << "  #{el}" }
        out << "</svg>"
        @svg = out.join("\n")
      end

      def svg_open_tag
        attrs = [
          %(xmlns="http://www.w3.org/2000/svg"),
          (@uses_xlink ? %(xmlns:xlink="http://www.w3.org/1999/xlink") : nil),
          %(id="#{@uid}"),
          %(viewBox="0 0 #{fmt(@width)} #{fmt(@height)}"),
          %(role="img")
        ].compact
        if @responsive
          attrs << %(style="width:100%;height:auto;max-width:#{fmt(@width)}px;display:block;")
        else
          attrs << %(width="#{fmt(@width)}")
          attrs << %(height="#{fmt(@height)}")
        end
        "<svg #{attrs.join(' ')}>"
      end

      def svg_head_lines
        out = []
        out << "  <title>#{esc(MathText.to_unicode(@accessible_title))}</title>" if @accessible_title && !@accessible_title.empty?
        out << "  <desc>#{esc(MathText.to_unicode(@accessible_desc))}</desc>" if @accessible_desc && !@accessible_desc.empty?
        out << "  #{build_adaptive_style_block}" if figure&.theme&.adaptive?
        out
      end

      def build_adaptive_style_block
        light_vars = ADAPTIVE_COLOR_MAP.values.map { |var, light, _| "#{var}:#{light};" }.join
        dark_vars = ADAPTIVE_COLOR_MAP.values.map { |var, _, dark| "#{var}:#{dark};" }.join
        %(<style>##{@uid}{#{light_vars}}@media(prefers-color-scheme:dark){##{@uid}{#{dark_vars}}}.dark ##{@uid},[data-theme="dark"] ##{@uid}{#{dark_vars}}.light ##{@uid},[data-theme="light"] ##{@uid}{#{light_vars}}</style>)
      end

      def apply_adaptive_vars(fragment)
        fragment.gsub(/(fill|stroke|stop-color)="(#[0-9a-fA-F]{6})"/) do
          attr = Regexp.last_match(1)
          hex = Regexp.last_match(2).downcase
          entry = ADAPTIVE_COLOR_MAP[hex]
          entry ? %(#{attr}="var(#{entry[0]}, #{entry[1]})") : %(#{attr}="#{hex}")
        end
      end

      def to_svg
        @svg || ""
      end

      def save(path)
        yield if block_given?
        File.write(path, to_svg)
        path
      end

      def view
        yield if block_given?
        to_svg
      end

      def with_clip(x, y, width, height)
        cid = next_id("clip")
        @defs << %(<clipPath id="#{cid}"><rect x="#{fmt(x)}" y="#{fmt(y)}" width="#{fmt(width)}" height="#{fmt(height)}" /></clipPath>)
        @elements << %(<g clip-path="url(##{cid})">)
        yield
        @elements << "</g>"
      end

      def with_series(id:, label: nil, color: nil)
        attrs = [%(class="rp-series"), %(data-series-id="#{esc(id)}"), %(data-area="#{@plot_areas.length - 1}")]
        attrs << %(data-series-label="#{esc(label)}") if label && !label.to_s.empty?
        attrs << %(data-series-color="#{esc(color)}") if color.is_a?(String)
        @elements << "<g #{attrs.join(' ')}>"
        yield
        @elements << "</g>"
      end

      def with_group(css_class)
        @elements << %(<g class="#{esc(css_class)}" data-area="#{@plot_areas.length - 1}">)
        yield
        @elements << "</g>"
      end

      def with_legend_item(series_id:, label: nil)
        attrs = [%(class="rp-legend-item"), %(data-series-id="#{esc(series_id)}")]
        attrs << %(data-legend-label="#{esc(label)}") if label && !label.to_s.empty?
        @elements << "<g #{attrs.join(' ')}>"
        yield
        @elements << "</g>"
      end

      def register_plot_area(box:, xlim:, ylim:, xscale: :linear, yscale: :linear, polar: false)
        @plot_areas << {
          x: box[:x].round(2),
          y: box[:y].round(2),
          width: box[:width].round(2),
          height: box[:height].round(2),
          xlim: [xlim[0].to_f, xlim[1].to_f],
          ylim: [ylim[0].to_f, ylim[1].to_f],
          xscale: xscale.to_s,
          yscale: yscale.to_s,
          polar: polar
        }
      end

      def draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        attrs = [
          %(x1="#{fmt(x1)}"), %(y1="#{fmt(y1)}"),
          %(x2="#{fmt(x2)}"), %(y2="#{fmt(y2)}"),
          %(stroke="#{esc(stroke)}"),
          %(stroke-width="#{fmt(stroke_width)}")
        ]
        attrs << %(stroke-dasharray="#{esc(dasharray)}") if dasharray
        attrs << %(stroke-opacity="#{fmt(alpha)}") if alpha < 1.0
        @elements << "<line #{attrs.join(' ')} />"
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return if points.length < 2

        d = points.each_with_index.map do |(x, y), i|
          "#{i.zero? ? 'M' : 'L'}#{fmt(x)},#{fmt(y)}"
        end.join(" ")

        attrs = [
          %(d="#{d}"),
          %(fill="none"),
          %(stroke="#{esc(stroke)}"),
          %(stroke-width="#{fmt(stroke_width)}"),
          %(stroke-linecap="round"),
          %(stroke-linejoin="round")
        ]
        attrs << %(stroke-dasharray="#{esc(dasharray)}") if dasharray
        attrs << %(stroke-opacity="#{fmt(alpha)}") if alpha < 1.0
        @elements << "<path #{attrs.join(' ')} />"
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return if points.length < 3

        pts_str = points.map { |x, y| "#{fmt(x)},#{fmt(y)}" }.join(" ")
        attrs = [
          %(points="#{pts_str}"),
          %(fill="#{esc(fill || 'none')}")
        ]
        attrs << %(fill-opacity="#{fmt(alpha)}") if fill && alpha < 1.0
        if stroke && stroke_width > 0
          attrs << %(stroke="#{esc(stroke)}")
          attrs << %(stroke-width="#{fmt(stroke_width)}")
        end
        @elements << "<polygon #{attrs.join(' ')} />"
      end

      def draw_area_gradient(points, color:, top_alpha: 0.22, bottom_alpha: 0.02)
        return if points.length < 3

        gid = next_id("areagrad")
        @defs << %(<linearGradient id="#{gid}" x1="0%" y1="0%" x2="0%" y2="100%"><stop offset="0%" stop-color="#{esc(color)}" stop-opacity="#{fmt(top_alpha)}" /><stop offset="100%" stop-color="#{esc(color)}" stop-opacity="#{fmt(bottom_alpha)}" /></linearGradient>)
        pts_str = points.map { |x, y| "#{fmt(x)},#{fmt(y)}" }.join(" ")
        @elements << %(<polygon points="#{pts_str}" fill="url(##{gid})" />)
      end

      def supports_images?
        true
      end

      def draw_image(x, y, width, height, canvas)
        data = [canvas.to_png].pack("m0")
        @elements << %(<image x="#{fmt(x)}" y="#{fmt(y)}" width="#{fmt(width)}" height="#{fmt(height)}" ) +
                     %(preserveAspectRatio="none" xlink:href="data:image/png;base64,#{data}" />)
        @uses_xlink = true
      end

      # Map tiles for the current view as <image> elements (see Artist::TileLayer); the
      # interactive widgets read data-tiles to fetch new ones as the view changes.
      def draw_tiles(layer, box, view, _transform = nil)
        span_x = view[1] - view[0]
        span_y = view[3] - view[2]
        return if span_x <= 0 || span_y <= 0

        opts = JSON.generate(layer.options_json)
        opacity = layer.alpha.to_f < 1 ? %( opacity="#{fmt(layer.alpha)}") : ""
        @elements << %(<g class="rp-tiles" data-area="#{@plot_areas.length - 1}" data-tiles="#{esc(opts)}"#{opacity}>)
        Geo.tiles_for(view, box[:width], maxzoom: layer.maxzoom).each do |z, x, y, left, top, deg|
          px = box[:x] + (left - view[0]) / span_x * box[:width]
          py = box[:y] + box[:height] - (top - view[2]) / span_y * box[:height]
          w = deg / span_x * box[:width]
          h = deg / span_y * box[:height]
          url = Geo.tile_url(layer.template, z, x, y, subdomains: layer.subdomains)
          @elements << %(<image x="#{fmt(px)}" y="#{fmt(py)}" width="#{fmt(w + 0.4)}" height="#{fmt(h + 0.4)}" ) +
                       %(preserveAspectRatio="none" xlink:href="#{esc(url)}" />)
        end
        @elements << "</g>"
        @uses_xlink = true
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        attrs = [
          %(x="#{fmt(x)}"), %(y="#{fmt(y)}"),
          %(width="#{fmt([width, 0.0].max)}"), %(height="#{fmt([height, 0.0].max)}"),
          %(fill="#{esc(fill || 'none')}")
        ]
        attrs << %(rx="#{fmt(rx)}") if rx && rx > 0
        attrs << %(fill-opacity="#{fmt(alpha)}") if fill && alpha < 1.0
        if stroke && stroke_width > 0
          attrs << %(stroke="#{esc(stroke)}")
          attrs << %(stroke-width="#{fmt(stroke_width)}")
          attrs << %(stroke-opacity="#{fmt(alpha)}") if !fill && alpha < 1.0
        end

        if tooltip && !tooltip.empty?
          @elements << "<rect #{attrs.join(' ')}><title>#{esc(tooltip)}</title></rect>"
        else
          @elements << "<rect #{attrs.join(' ')} />"
        end
      end

      def draw_gradient_rect(x, y, width, height, stops:, stroke: nil, stroke_width: 0.7)
        gid = next_id("grad")
        stop_tags = stops.map do |offset, color|
          %(<stop offset="#{fmt(offset * 100)}%" stop-color="#{esc(color)}" />)
        end.join
        @defs << %(<linearGradient id="#{gid}" x1="0%" y1="0%" x2="0%" y2="100%">#{stop_tags}</linearGradient>)
        draw_rect(x, y, width, height, fill: "url(##{gid})", stroke: stroke, stroke_width: stroke_width)
      end

      def draw_circle(cx, cy, r, fill: nil, stroke: nil, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        attrs = [
          %(cx="#{fmt(cx)}"), %(cy="#{fmt(cy)}"), %(r="#{fmt([r, 0.0].max)}"),
          %(fill="#{esc(fill || 'none')}")
        ]
        attrs << %(fill-opacity="#{fmt(alpha)}") if fill && fill != "none" && alpha < 1.0
        if stroke && stroke_width > 0
          attrs << %(stroke="#{esc(stroke)}")
          attrs << %(stroke-width="#{fmt(stroke_width)}")
          attrs << %(stroke-dasharray="#{esc(dasharray)}") if dasharray
          attrs << %(stroke-opacity="#{fmt(alpha)}") if alpha < 1.0
        end
        @elements << "<circle #{attrs.join(' ')} />"
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        r = size.to_f
        tip = (tooltip && !tooltip.empty?) ? "<title>#{esc(tooltip)}</title>" : nil
        op_attr = alpha < 1.0 ? %( opacity="#{fmt(alpha)}") : ""
        stroke_attr = edgecolor ? %( stroke="#{esc(edgecolor)}" stroke-width="#{fmt(edgewidth)}") : ""

        el = case shape
             when :dot
               wrap_tag("circle", %(cx="#{fmt(x)}" cy="#{fmt(y)}" r="#{fmt([r * 0.45, 1.5].max)}" fill="#{esc(color)}"#{op_attr}), tip)
             when :circle
               wrap_tag("circle", %(cx="#{fmt(x)}" cy="#{fmt(y)}" r="#{fmt(r)}" fill="none" stroke="#{esc(color)}" stroke-width="#{fmt([r * 0.35, 1.4].max)}"#{op_attr}), tip)
             when :solid_circle
               wrap_tag("circle", %(cx="#{fmt(x)}" cy="#{fmt(y)}" r="#{fmt(r)}" fill="#{esc(color)}"#{stroke_attr}#{op_attr}), tip)
             when :square
               wrap_tag("rect", %(x="#{fmt(x - r)}" y="#{fmt(y - r)}" width="#{fmt(r * 2)}" height="#{fmt(r * 2)}" fill="none" stroke="#{esc(color)}" stroke-width="#{fmt([r * 0.35, 1.4].max)}"#{op_attr}), tip)
             when :solid_square
               wrap_tag("rect", %(x="#{fmt(x - r)}" y="#{fmt(y - r)}" width="#{fmt(r * 2)}" height="#{fmt(r * 2)}" fill="#{esc(color)}"#{stroke_attr}#{op_attr}), tip)
             when :triangle_up, :solid_tri_up
               pts = "#{fmt(x)},#{fmt(y - r * 1.15)} #{fmt(x - r)},#{fmt(y + r * 0.85)} #{fmt(x + r)},#{fmt(y + r * 0.85)}"
               fill = shape == :triangle_up ? "none" : esc(color)
               st = shape == :triangle_up ? %( stroke="#{esc(color)}" stroke-width="1.5") : stroke_attr
               wrap_tag("polygon", %(points="#{pts}" fill="#{fill}"#{st}#{op_attr}), tip)
             when :triangle_down, :solid_tri_down
               pts = "#{fmt(x)},#{fmt(y + r * 1.15)} #{fmt(x - r)},#{fmt(y - r * 0.85)} #{fmt(x + r)},#{fmt(y - r * 0.85)}"
               fill = shape == :triangle_down ? "none" : esc(color)
               st = shape == :triangle_down ? %( stroke="#{esc(color)}" stroke-width="1.5") : stroke_attr
               wrap_tag("polygon", %(points="#{pts}" fill="#{fill}"#{st}#{op_attr}), tip)
             when :solid_tri_left
               pts = "#{fmt(x - r * 1.15)},#{fmt(y)} #{fmt(x + r * 0.85)},#{fmt(y - r)} #{fmt(x + r * 0.85)},#{fmt(y + r)}"
               wrap_tag("polygon", %(points="#{pts}" fill="#{esc(color)}"#{stroke_attr}#{op_attr}), tip)
             when :solid_tri_right
               pts = "#{fmt(x + r * 1.15)},#{fmt(y)} #{fmt(x - r * 0.85)},#{fmt(y - r)} #{fmt(x - r * 0.85)},#{fmt(y + r)}"
               wrap_tag("polygon", %(points="#{pts}" fill="#{esc(color)}"#{stroke_attr}#{op_attr}), tip)
             when :diamond, :solid_diamond
               pts = "#{fmt(x)},#{fmt(y - r * 1.2)} #{fmt(x + r)},#{fmt(y)} #{fmt(x)},#{fmt(y + r * 1.2)} #{fmt(x - r)},#{fmt(y)}"
               fill = shape == :diamond ? "none" : esc(color)
               st = shape == :diamond ? %( stroke="#{esc(color)}" stroke-width="1.5") : stroke_attr
               wrap_tag("polygon", %(points="#{pts}" fill="#{fill}"#{st}#{op_attr}), tip)
             when :plus
               d = "M#{fmt(x - r)},#{fmt(y)} L#{fmt(x + r)},#{fmt(y)} M#{fmt(x)},#{fmt(y - r)} L#{fmt(x)},#{fmt(y + r)}"
               wrap_tag("path", %(d="#{d}" fill="none" stroke="#{esc(color)}" stroke-width="#{fmt([r * 0.4, 1.6].max)}" stroke-linecap="round"#{op_attr}), tip)
             when :diagonal_cross
               d = "M#{fmt(x - r * 0.85)},#{fmt(y - r * 0.85)} L#{fmt(x + r * 0.85)},#{fmt(y + r * 0.85)} M#{fmt(x - r * 0.85)},#{fmt(y + r * 0.85)} L#{fmt(x + r * 0.85)},#{fmt(y - r * 0.85)}"
               wrap_tag("path", %(d="#{d}" fill="none" stroke="#{esc(color)}" stroke-width="#{fmt([r * 0.4, 1.6].max)}" stroke-linecap="round"#{op_attr}), tip)
             when :asterisk
               d = "M#{fmt(x - r)},#{fmt(y)} L#{fmt(x + r)},#{fmt(y)} M#{fmt(x)},#{fmt(y - r)} L#{fmt(x)},#{fmt(y + r)} M#{fmt(x - r * 0.7)},#{fmt(y - r * 0.7)} L#{fmt(x + r * 0.7)},#{fmt(y + r * 0.7)} M#{fmt(x - r * 0.7)},#{fmt(y + r * 0.7)} L#{fmt(x + r * 0.7)},#{fmt(y - r * 0.7)}"
               wrap_tag("path", %(d="#{d}" fill="none" stroke="#{esc(color)}" stroke-width="1.4" stroke-linecap="round"#{op_attr}), tip)
             when :star, :solid_star
               pts = (0...10).map do |i|
                 rad = (i * 36 - 90) * Math::PI / 180.0
                 rr = i.even? ? r * 1.25 : r * 0.52
                 "#{fmt(x + Math.cos(rad) * rr)},#{fmt(y + Math.sin(rad) * rr)}"
               end.join(" ")
               fill = shape == :star ? "none" : esc(color)
               st = shape == :star ? %( stroke="#{esc(color)}" stroke-width="1.3") : stroke_attr
               wrap_tag("polygon", %(points="#{pts}" fill="#{fill}"#{st}#{op_attr}), tip)
             else
               wrap_tag("circle", %(cx="#{fmt(x)}" cy="#{fmt(y)}" r="#{fmt(r)}" fill="#{esc(color)}"#{stroke_attr}#{op_attr}), tip)
             end
        @elements << el
      end

      def draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        sweep = (start_deg - end_deg).abs
        tip = (tooltip && !tooltip.empty?) ? "<title>#{esc(tooltip)}</title>" : nil

        if sweep >= 359.99
          if inner_r <= 0.5
            attrs = %(cx="#{fmt(cx)}" cy="#{fmt(cy)}" r="#{fmt(outer_r)}" fill="#{esc(fill)}" fill-opacity="#{fmt(alpha)}")
            attrs += %( stroke="#{esc(stroke)}" stroke-width="#{fmt(stroke_width)}") if stroke && stroke_width > 0
            @elements << wrap_tag("circle", attrs, tip)
            return
          else
            end_deg = start_deg - 359.9
          end
        end

        s_rad = start_deg * Math::PI / 180.0
        e_rad = end_deg * Math::PI / 180.0
        large_arc = sweep > 180.0 ? 1 : 0

        ox0 = cx + Math.cos(s_rad) * outer_r
        oy0 = cy - Math.sin(s_rad) * outer_r
        ox1 = cx + Math.cos(e_rad) * outer_r
        oy1 = cy - Math.sin(e_rad) * outer_r

        d = if inner_r > 0.5
              ix0 = cx + Math.cos(e_rad) * inner_r
              iy0 = cy - Math.sin(e_rad) * inner_r
              ix1 = cx + Math.cos(s_rad) * inner_r
              iy1 = cy - Math.sin(s_rad) * inner_r
              "M#{fmt(ox0)},#{fmt(oy0)} A#{fmt(outer_r)},#{fmt(outer_r)} 0 #{large_arc},1 #{fmt(ox1)},#{fmt(oy1)} " \
              "L#{fmt(ix0)},#{fmt(iy0)} A#{fmt(inner_r)},#{fmt(inner_r)} 0 #{large_arc},0 #{fmt(ix1)},#{fmt(iy1)} Z"
            else
              "M#{fmt(cx)},#{fmt(cy)} L#{fmt(ox0)},#{fmt(oy0)} " \
              "A#{fmt(outer_r)},#{fmt(outer_r)} 0 #{large_arc},1 #{fmt(ox1)},#{fmt(oy1)} Z"
            end

        attrs = %(d="#{d}" fill="#{esc(fill)}" fill-opacity="#{fmt(alpha)}")
        attrs += %( stroke="#{esc(stroke)}" stroke-width="#{fmt(stroke_width)}" stroke-linejoin="round") if stroke && stroke_width > 0
        @elements << wrap_tag("path", attrs, tip)
      end

      def draw_arrow(x1, y1, x2, y2, color:, stroke_width: 1.3, alpha: 1.0)
        dx = x2 - x1
        dy = y2 - y1
        len = Math.hypot(dx, dy)
        return if len < 1.0

        ux = dx / len
        uy = dy / len
        head = [len * 0.35, 7.5].min.clamp(4.0, 7.5)
        wing = head * 0.48
        sx = x2 - ux * (head * 0.72)
        sy = y2 - uy * (head * 0.72)
        draw_line(x1, y1, sx, sy, stroke: color, stroke_width: stroke_width, alpha: alpha)

        lx = x2 - ux * head - uy * wing
        ly = y2 - uy * head + ux * wing
        rx = x2 - ux * head + uy * wing
        ry = y2 - uy * head - ux * wing
        draw_polygon([[x2, y2], [lx, ly], [rx, ry]], fill: color, stroke: nil, alpha: alpha)
      end

      def draw_text(x, y, text, color:, size: 12.0, weight: 400, anchor: :start, baseline: :auto,
                    rotate: 0.0, family: nil, alpha: 1.0, tabular_nums: false, letter_spacing: nil)
        fam = family || figure.theme.font_family
        attrs = [
          %(x="#{fmt(x)}"), %(y="#{fmt(y)}"),
          %(fill="#{esc(color)}"),
          %(font-size="#{fmt(size)}"),
          %(font-family="#{esc(fam)}"),
          %(text-anchor="#{anchor}")
        ]
        attrs << %(font-weight="#{weight}") if weight && weight != 400
        attrs << %(dominant-baseline="#{baseline}") if baseline && baseline != :auto
        attrs << %(letter-spacing="#{esc(letter_spacing)}") if letter_spacing && letter_spacing.to_s != "0" && !letter_spacing.to_s.empty?
        attrs << %(style="font-variant-numeric:tabular-nums;") if tabular_nums
        attrs << %(transform="rotate(#{fmt(rotate)},#{fmt(x)},#{fmt(y)})") if rotate.to_f.abs > 0.01
        attrs << %(fill-opacity="#{fmt(alpha)}") if alpha < 1.0

        content = render_mathtext(text.to_s)
        @elements << "<text #{attrs.join(' ')}>#{content}</text>"
      end

      private

      def render_mathtext(str)
        return esc(str) unless MathText.has_math?(str)

        runs = MathText.parse(str)
        if runs.length == 1 && runs.first.script == :normal
          return esc(runs.first.text)
        end

        runs.map do |run|
          case run.script
          when :sup
            %(<tspan baseline-shift="super" font-size="72%">#{esc(run.text)}</tspan>)
          when :sub
            %(<tspan baseline-shift="sub" font-size="72%">#{esc(run.text)}</tspan>)
          else
            esc(run.text)
          end
        end.join
      end

      def next_id(prefix)
        @def_counter += 1
        "#{@uid}-#{prefix}-#{@def_counter}"
      end

      def wrap_tag(tag, attrs, inner)
        inner ? "<#{tag} #{attrs}>#{inner}</#{tag}>" : "<#{tag} #{attrs} />"
      end

      def fmt(num)
        v = num.to_f
        return "0" if !v.finite? || v.abs < 1e-9

        s = format("%.2f", v)
        s.sub(/\.?0+\z/, "")
      end

      def esc(str)
        str.to_s.gsub(XML_ESCAPE_RE, XML_ESCAPE)
      end
    end

    register(:svg, SvgBackend)
  end
end
