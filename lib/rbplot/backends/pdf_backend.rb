# frozen_string_literal: true

require "zlib"
require_relative "base"
require_relative "../color"
require_relative "../mathtext"
require_relative "../fonts"
require_relative "../pdf_writer"

module Rbplot
  module Backends
    # Zero-dependency pure-Ruby PDF 1.4 vector renderer (stdlib `zlib` only).
    # Produces print-ready, resolution-independent vector PDFs with FlateDecode
    # compression, Type1 Helvetica/Times/Courier fonts, ExtGState alpha transparency,
    # vector clipping, rounded rectangles, Bézier circles/wedges, and rotated text.
    class PdfBackend < Base
      # WinAnsi-safe ASCII/Latin-1 transliteration for Type1 Standard 14 fonts
      PDF_TRANSLIT = {
        "\u03b1" => "alpha", "\u03b2" => "beta", "\u03b3" => "gamma", "\u03b4" => "delta",
        "\u03b5" => "eps", "\u03b8" => "theta", "\u03bb" => "lambda", "\u03bc" => "\u00b5",
        "\u03c0" => "pi", "\u03c1" => "rho", "\u03c3" => "sigma", "\u03c4" => "tau",
        "\u03c6" => "phi", "\u03c9" => "omega", "\u0394" => "Delta", "\u03a3" => "Sigma",
        "\u03a9" => "Omega", "\u2248" => "~=", "\u2260" => "!=", "\u2264" => "<=",
        "\u2265" => ">=", "\u221e" => "inf", "\u2192" => "->", "\u2190" => "<-",
        "\u2014" => "--", "\u2013" => "-", "\u2026" => "...", "\u2018" => "'",
        "\u2019" => "'", "\u201c" => '"', "\u201d" => '"', "\u00b0" => "\u00b0",
        "\u00b1" => "\u00b1", "\u00d7" => "\u00d7", "\u00f7" => "\u00f7", "\u00b7" => "\u00b7",
        "\u2070" => "^0", "\u00b9" => "\u00b9", "\u00b2" => "\u00b2", "\u00b3" => "\u00b3",
        "\u2074" => "^4", "\u2075" => "^5", "\u2076" => "^6", "\u2077" => "^7",
        "\u2078" => "^8", "\u2079" => "^9", "\u207b" => "^-", "\u207a" => "^+",
        "\u2080" => "0", "\u2081" => "1", "\u2082" => "2", "\u2083" => "3",
        "\u2084" => "4", "\u2085" => "5", "\u2086" => "6", "\u2087" => "7",
        "\u2088" => "8", "\u2089" => "9"
      }.freeze

      KAPPA = 0.5522847498

      # PDF output options (see Figure#to_pdf): embed_fonts, tagged, pdfa, color, icc_profile,
      # lang, title, alt.
      attr_accessor :options

      def initialize(figure, **options)
        super(figure)
        @options = options
        @ops = []
        @gstates = {}
        @pdf = nil
        reset_fonts
      end

      def begin_figure(width:, height:, background:, **_opts)
        @width = width.to_f
        @height = height.to_f
        @ops = ["1 J 1 j"] # round line cap & join
        @gstates = {}
        @images = []
        reset_fonts

        if background && background != "none" && background != "transparent"
          draw_rect(0.0, 0.0, @width, @height, fill: background, stroke: nil)
        end
      end

      def end_figure
        @pdf = assemble_pdf
      end

      # Raw page content for multi-page documents (Rbplot::Report): drawing operators,
      # ExtGState alpha table and embedded images, as produced by the last render.
      def page_parts
        { ops: @ops.dup, gstates: @gstates.dup, images: (@images || []).dup, width: @width, height: @height,
          fonts: @fonts.dup, glyphs: @glyphs.transform_values(&:dup), structure: @structure.dup, mcids: @mcid }
      end

      # Wraps what the block draws in a structure element (H1, P, TD...) for tagged output.
      # Nested calls build a tree (`mark("Table") { mark("TR") { mark("TD") { ... } } }`);
      # only the innermost elements own content.
      def mark(tag, alt: nil)
        begin_mark(tag, alt: alt)
        yield
      ensure
        end_mark
      end

      def begin_mark(tag, alt: nil)
        node = { tag: tag.to_s }
        node[:alt] = alt if alt
        parent = @mark_stack.last&.first
        (parent ? (parent[:children] ||= []) : @structure) << node
        @mark_stack << [node, @ops.length]
        node
      end

      def end_mark
        node, start = @mark_stack.pop
        return unless node
        return if node[:children]

        node[:mcid] = @mcid
        @ops.insert(start, "/#{node[:tag]} <</MCID #{@mcid}>> BDC")
        @ops << "EMC"
        @mcid += 1
      end

      # Tags of the structure elements still open, outermost first.
      def open_marks
        @mark_stack.map { |node, _| [node[:tag], node[:alt]] }
      end

      # A structure placeholder that a later piece (an embedded figure) fills; see PdfWriter.
      def slot(key)
        parent = @mark_stack.last&.first
        (parent ? (parent[:children] ||= []) : @structure) << { slot: key }
      end

      def supports_images?
        true
      end

      # Embeds a Raster::Canvas as an RGB image XObject with a soft-mask alpha channel.
      def draw_image(x, y, width, height, canvas)
        rgba = canvas.to_rgba
        n = canvas.width * canvas.height
        rgb = String.new(capacity: n * 3, encoding: Encoding::BINARY)
        alpha = String.new(capacity: n, encoding: Encoding::BINARY)
        n.times do |i|
          rgb << rgba.byteslice(i * 4, 3)
          alpha << rgba.byteslice(i * 4 + 3, 1)
        end
        @images ||= []
        name = "Im#{@images.length + 1}"
        @images << { name: name, w: canvas.width, h: canvas.height, rgb: rgb, alpha: alpha }
        @ops << "q #{f(width)} 0 0 #{f(height)} #{f(x)} #{f(py(y + height))} cm /#{name} Do Q"
      end

      def to_pdf
        @pdf || "".b
      end

      def save(path)
        yield if block_given?
        File.binwrite(path, to_pdf)
        path
      end

      def view
        yield if block_given?
        to_pdf
      end

      def with_clip(x, y, width, height)
        @ops << "q"
        @ops << "#{f(x)} #{f(py(y + height))} #{f([width, 0.0].max)} #{f([height, 0.0].max)} re W n"
        yield
        @ops << "Q"
      end

      def draw_line(x1, y1, x2, y2, stroke:, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        return unless stroke && stroke != "none" && stroke_width > 0

        @ops << "q"
        emit_alpha(1.0, alpha)
        emit_stroke_style(stroke, stroke_width, dasharray)
        @ops << "#{f(x1)} #{f(py(y1))} m #{f(x2)} #{f(py(y2))} l S"
        @ops << "Q"
      end

      def draw_polyline(points, stroke:, stroke_width: 1.5, dasharray: nil, alpha: 1.0)
        return if points.length < 2 || !stroke || stroke == "none"

        @ops << "q"
        emit_alpha(1.0, alpha)
        emit_stroke_style(stroke, stroke_width, dasharray)
        path = points.each_with_index.map do |(x, y), i|
          "#{f(x)} #{f(py(y))} #{i.zero? ? 'm' : 'l'}"
        end.join(" ")
        @ops << "#{path} S"
        @ops << "Q"
      end

      def draw_polygon(points, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0)
        return if points.length < 3

        has_fill = fill && fill != "none"
        has_stroke = stroke && stroke != "none" && stroke_width > 0
        return unless has_fill || has_stroke

        @ops << "q"
        emit_alpha(has_fill ? alpha : 1.0, has_stroke ? alpha : 1.0)
        emit_fill_color(fill) if has_fill
        emit_stroke_style(stroke, stroke_width, nil) if has_stroke
        path = points.each_with_index.map do |(x, y), i|
          "#{f(x)} #{f(py(y))} #{i.zero? ? 'm' : 'l'}"
        end.join(" ")
        paint = has_fill && has_stroke ? "B" : (has_fill ? "f" : "S")
        @ops << "#{path} h #{paint}"
        @ops << "Q"
      end

      def draw_area_gradient(points, color:, top_alpha: 0.22, bottom_alpha: 0.02)
        return if points.length < 3

        ys = points.map(&:last)
        xs = points.map(&:first)
        y_min, y_max = ys.minmax
        x_min, x_max = xs.minmax
        return if (y_max - y_min) < 1.0

        @ops << "q"
        path = points.each_with_index.map do |(x, y), i|
          "#{f(x)} #{f(py(y))} #{i.zero? ? 'm' : 'l'}"
        end.join(" ")
        @ops << "#{path} h W n"
        emit_fill_color(color)

        strips = 14
        sh = (y_max - y_min) / strips.to_f
        strips.times do |i|
          frac = i.to_f / (strips - 1)
          a = top_alpha + (bottom_alpha - top_alpha) * frac
          sy = y_min + i * sh
          emit_alpha(a, 1.0)
          @ops << "#{f(x_min)} #{f(py(sy + sh + 0.6))} #{f(x_max - x_min)} #{f(sh + 0.8)} re f"
        end
        @ops << "Q"
      end

      def draw_rect(x, y, width, height, fill:, stroke: nil, stroke_width: 0.0, alpha: 1.0, rx: 0.0, tooltip: nil)
        _ = tooltip
        w = [width.to_f, 0.0].max
        h = [height.to_f, 0.0].max
        has_fill = fill && fill != "none" && !fill.to_s.start_with?("url(")
        has_stroke = stroke && stroke != "none" && stroke_width > 0
        return unless has_fill || has_stroke

        @ops << "q"
        emit_alpha(has_fill ? alpha : 1.0, has_stroke ? alpha : 1.0)
        emit_fill_color(fill) if has_fill
        emit_stroke_style(stroke, stroke_width, nil) if has_stroke

        r = [rx.to_f, w / 2.0, h / 2.0].min
        bx = x.to_f
        by = py(y.to_f + h)
        if r > 0.4
          emit_rounded_rect_path(bx, by, w, h, r)
        else
          @ops << "#{f(bx)} #{f(by)} #{f(w)} #{f(h)} re"
        end
        paint = has_fill && has_stroke ? "B" : (has_fill ? "f" : "S")
        @ops << paint
        @ops << "Q"
      end

      def draw_gradient_rect(x, y, width, height, stops:, stroke: nil, stroke_width: 0.7)
        bands = [stops.length * 4, 32].max
        band_h = height.to_f / bands
        bands.times do |i|
          frac = i.to_f / (bands - 1)
          col = sample_stops(stops, frac)
          draw_rect(x, y + i * band_h, width, band_h + 0.4, fill: col, stroke: nil)
        end
        draw_rect(x, y, width, height, fill: nil, stroke: stroke, stroke_width: stroke_width) if stroke
      end

      def draw_circle(cx, cy, r, fill: nil, stroke: nil, stroke_width: 1.0, dasharray: nil, alpha: 1.0)
        rad = r.to_f
        return if rad <= 0.0

        has_fill = fill && fill != "none"
        has_stroke = stroke && stroke != "none" && stroke_width > 0
        return unless has_fill || has_stroke

        px = cx.to_f
        pcy = py(cy)
        k = rad * KAPPA

        @ops << "q"
        emit_alpha(has_fill ? alpha : 1.0, has_stroke ? alpha : 1.0)
        emit_fill_color(fill) if has_fill
        emit_stroke_style(stroke, stroke_width, dasharray) if has_stroke
        @ops << "#{f(px + rad)} #{f(pcy)} m"
        @ops << "#{f(px + rad)} #{f(pcy + k)} #{f(px + k)} #{f(pcy + rad)} #{f(px)} #{f(pcy + rad)} c"
        @ops << "#{f(px - k)} #{f(pcy + rad)} #{f(px - rad)} #{f(pcy + k)} #{f(px - rad)} #{f(pcy)} c"
        @ops << "#{f(px - rad)} #{f(pcy - k)} #{f(px - k)} #{f(pcy - rad)} #{f(px)} #{f(pcy - rad)} c"
        @ops << "#{f(px + k)} #{f(pcy - rad)} #{f(px + rad)} #{f(pcy - k)} #{f(px + rad)} #{f(pcy)} c"
        paint = has_fill && has_stroke ? "B" : (has_fill ? "f" : "S")
        @ops << "h #{paint}"
        @ops << "Q"
      end

      def draw_marker(x, y, shape:, size:, color:, edgecolor: nil, edgewidth: 0.7, alpha: 1.0, tooltip: nil)
        _ = tooltip
        r = size.to_f
        case shape
        when :dot
          draw_circle(x, y, [r * 0.45, 1.5].max, fill: color, stroke: nil, alpha: alpha)
        when :circle
          draw_circle(x, y, r, fill: nil, stroke: color, stroke_width: [r * 0.35, 1.3].max, alpha: alpha)
        when :solid_circle
          draw_circle(x, y, r, fill: color, stroke: edgecolor, stroke_width: edgecolor ? edgewidth : 0, alpha: alpha)
        when :square
          draw_rect(x - r, y - r, r * 2, r * 2, fill: nil, stroke: color, stroke_width: [r * 0.35, 1.3].max, alpha: alpha)
        when :solid_square
          draw_rect(x - r, y - r, r * 2, r * 2, fill: color, stroke: edgecolor, stroke_width: edgecolor ? edgewidth : 0, alpha: alpha)
        when :triangle_up, :solid_tri_up
          pts = [[x, y - r * 1.15], [x - r, y + r * 0.85], [x + r, y + r * 0.85]]
          draw_polygon(pts, fill: shape == :triangle_up ? nil : color, stroke: shape == :triangle_up ? color : edgecolor,
                       stroke_width: shape == :triangle_up ? 1.4 : edgewidth, alpha: alpha)
        when :triangle_down, :solid_tri_down
          pts = [[x, y + r * 1.15], [x - r, y - r * 0.85], [x + r, y - r * 0.85]]
          draw_polygon(pts, fill: shape == :triangle_down ? nil : color, stroke: shape == :triangle_down ? color : edgecolor,
                       stroke_width: shape == :triangle_down ? 1.4 : edgewidth, alpha: alpha)
        when :diamond, :solid_diamond
          pts = [[x, y - r * 1.2], [x + r, y], [x, y + r * 1.2], [x - r, y]]
          draw_polygon(pts, fill: shape == :diamond ? nil : color, stroke: shape == :diamond ? color : edgecolor,
                       stroke_width: shape == :diamond ? 1.4 : edgewidth, alpha: alpha)
        when :plus
          draw_line(x - r, y, x + r, y, stroke: color, stroke_width: 1.5, alpha: alpha)
          draw_line(x, y - r, x, y + r, stroke: color, stroke_width: 1.5, alpha: alpha)
        when :diagonal_cross
          d = r * 0.85
          draw_line(x - d, y - d, x + d, y + d, stroke: color, stroke_width: 1.5, alpha: alpha)
          draw_line(x - d, y + d, x + d, y - d, stroke: color, stroke_width: 1.5, alpha: alpha)
        when :star, :solid_star
          pts = (0...10).map do |i|
            rad = (i * 36 - 90) * Math::PI / 180.0
            rr = i.even? ? r * 1.25 : r * 0.52
            [x + Math.cos(rad) * rr, y + Math.sin(rad) * rr]
          end
          draw_polygon(pts, fill: shape == :star ? nil : color, stroke: shape == :star ? color : edgecolor,
                       stroke_width: shape == :star ? 1.3 : edgewidth, alpha: alpha)
        else
          draw_circle(x, y, r, fill: color, stroke: edgecolor, stroke_width: edgecolor ? edgewidth : 0, alpha: alpha)
        end
      end

      def draw_wedge(cx, cy, inner_r, outer_r, start_deg, end_deg, fill:, stroke: nil, stroke_width: 1.0, alpha: 1.0, tooltip: nil)
        _ = tooltip
        steps = [((start_deg - end_deg).abs / 3.0).ceil, 8].max
        outer_pts = (0..steps).map do |i|
          deg = start_deg + (end_deg - start_deg) * (i.to_f / steps)
          rad = deg * Math::PI / 180.0
          [cx + Math.cos(rad) * outer_r, cy - Math.sin(rad) * outer_r]
        end
        pts = if inner_r > 0.5
                inner_pts = (0..steps).map do |i|
                  deg = end_deg + (start_deg - end_deg) * (i.to_f / steps)
                  rad = deg * Math::PI / 180.0
                  [cx + Math.cos(rad) * inner_r, cy - Math.sin(rad) * inner_r]
                end
                outer_pts + inner_pts
              else
                [[cx, cy]] + outer_pts
              end
        draw_polygon(pts, fill: fill, stroke: stroke, stroke_width: stroke_width, alpha: alpha)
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
        draw_line(x1, y1, x2 - ux * (head * 0.72), y2 - uy * (head * 0.72),
                  stroke: color, stroke_width: stroke_width, alpha: alpha)
        lx = x2 - ux * head - uy * wing
        ly = y2 - uy * head + ux * wing
        rx = x2 - ux * head + uy * wing
        ry = y2 - uy * head - ux * wing
        draw_polygon([[x2, y2], [lx, ly], [rx, ry]], fill: color, stroke: nil, alpha: alpha)
      end

      def draw_text(x, y, text, color:, size: 12.0, weight: 400, anchor: :start, baseline: :auto,
                    rotate: 0.0, family: nil, alpha: 1.0, tabular_nums: false, letter_spacing: nil)
        _ = tabular_nums
        _ = letter_spacing
        unicode = MathText.to_unicode(text).to_s
        return if unicode.empty?

        bold = weight.to_i >= 600
        if truetype_text?(unicode, family, bold)
          return draw_truetype_text(x, y, unicode, color: color, size: size, bold: bold, anchor: anchor,
                                                   baseline: baseline, rotate: rotate, alpha: alpha, family: family)
        end

        str = sanitize_pdf_text(unicode)
        font_key = resolve_font_key(family, weight)
        sz = size.to_f
        est_w = estimate_text_width(str, sz, bold)
        dx = case anchor.to_sym
             when :middle then -est_w * 0.5
             when :end then -est_w
             else 0.0
             end
        dy = baseline.to_sym == :central ? (-sz * 0.33) : 0.0

        @ops << "q"
        emit_alpha(alpha, 1.0)
        emit_fill_color(color)
        # Translate to anchor point, apply SVG-compatible clockwise rotation in PDF coords
        tx = x.to_f
        ty = py(y)
        if rotate.to_f.abs > 0.01
          rad = -rotate.to_f * Math::PI / 180.0
          c = Math.cos(rad)
          s = Math.sin(rad)
          @ops << "#{f(c)} #{f(s)} #{f(-s)} #{f(c)} #{f(tx)} #{f(ty)} cm"
          @ops << "BT /#{font_key} #{f(sz)} Tf #{f(dx)} #{f(dy)} Td (#{escape_pdf_string(str)}) Tj ET"
        else
          @ops << "BT /#{font_key} #{f(sz)} Tf #{f(tx + dx)} #{f(ty + dy)} Td (#{escape_pdf_string(str)}) Tj ET"
        end
        @ops << "Q"
      end

      # Assembles a one-page PDF of what was drawn (Figure#to_pdf).
      def assemble_pdf
        o = @options
        alt = o[:alt]
        writer = PdfWriter.new(title: o[:title] || (o[:pdfua] ? "Chart" : nil), subject: alt, lang: o[:lang],
                               pdfa: o[:pdfa], pdfua: o[:pdfua], tagged: o[:tagged], color: o[:color] || :rgb,
                               icc_profile: o[:icc_profile])
        tag = writer_tagged? ? "Figure" : nil
        writer.add_page(width: @width, height: @height,
                        pieces: [PdfWriter::Piece.new(parts: page_parts, tag: tag, alt: alt)])
        writer.to_pdf
      end

      private

      def reset_fonts
        @fonts = {}
        @glyphs = {}
        @structure = []
        @mark_stack = []
        @mcid = 0
      end

      def writer_tagged?
        @options[:tagged] || @options[:pdfa] || @options[:pdfua]
      end

      # Text goes through an embedded TrueType font when the Standard 14 fonts cannot show
      # it (Devanagari, Arabic, CJK...) or when every font must be embedded (PDF/A).
      def truetype_text?(str, family, bold)
        embed_all = @options[:embed_fonts] || @options[:pdfa] || @options[:pdfua]
        return true if !Fonts.needed?(str) && Fonts.for_family(family, bold: bold)
        return false unless embed_all || Fonts.needed?(str)

        if embed_all && !Fonts.available?
          raise BackendUnavailableError, "PDF/A and embed_fonts: need a TrueType font: install Liberation Sans or Noto Sans, or call Rbplot.register_font"
        end
        Fonts.available? && (embed_all || Fonts.covers?(str, bold: bold))
      end

      def draw_truetype_text(x, y, str, color:, size:, bold:, anchor:, baseline:, rotate:, alpha:, family: nil)
        sz = size.to_f
        font = Fonts.needed?(str) ? nil : (Fonts.for_family(family, bold: bold) || Fonts.latin_font(bold: bold))
        layout = Fonts.layout(str, size: sz, bold: bold, font: font)
        dx = case anchor.to_sym
             when :middle then -layout.width * 0.5
             when :end then -layout.width
             else 0.0
             end
        dy = baseline.to_sym == :central ? (-sz * 0.33) : 0.0
        rad = -rotate.to_f * Math::PI / 180.0
        c = Math.cos(rad)
        s = Math.sin(rad)
        @ops << "q"
        emit_alpha(alpha, 1.0)
        emit_fill_color(color)
        @ops << "#{f(c)} #{f(s)} #{f(-s)} #{f(c)} #{f(x.to_f)} #{f(py(y))} cm"
        @ops << "/Span <</ActualText <FEFF#{str.encode('UTF-16BE').unpack1('H*').upcase}>>> BDC"
        current = nil
        text_ops = +"BT"
        layout.glyphs.each do |g|
          name = Fonts.resource_name(g.font)
          @fonts[name] ||= g.font
          (@glyphs[name] ||= {})[g.gid] ||= g.text
          if current != name
            text_ops << " /#{name} #{f(sz)} Tf"
            current = name
          end
          text_ops << " 1 0 0 1 #{f(dx + g.x)} #{f(dy + g.y)} Tm <#{format('%04X', g.gid)}> Tj"
        end
        text_ops << " ET"
        @ops << text_ops
        @ops << "EMC"
        @ops << "Q"
      end

      def py(y)
        @height - y.to_f
      end

      def f(num)
        v = num.to_f
        return "0" if !v.finite? || v.abs < 1e-7

        format("%.2f", v).sub(/\.?0+\z/, "")
      end

      def emit_fill_color(color)
        r, g, b = Color.hex_to_rgb_float(color)
        @ops << "#{f(r)} #{f(g)} #{f(b)} rg"
      end

      def emit_stroke_style(color, width, dasharray)
        r, g, b = Color.hex_to_rgb_float(color)
        @ops << "#{f(r)} #{f(g)} #{f(b)} RG #{f(width)} w"
        if dasharray && dasharray != :none
          parts = dasharray.to_s.split(",").map { |v| f(v.to_f) }.join(" ")
          @ops << "[#{parts}] 0 d"
        else
          @ops << "[] 0 d"
        end
      end

      def emit_alpha(fill_a, stroke_a)
        fa = fill_a.to_f.clamp(0.0, 1.0).round(2)
        sa = stroke_a.to_f.clamp(0.0, 1.0).round(2)
        return if fa >= 0.995 && sa >= 0.995

        key = [fa, sa]
        name = (@gstates[key] ||= "GS#{@gstates.length + 1}")
        @ops << "/#{name} gs"
      end

      def emit_rounded_rect_path(x, y, w, h, r)
        k = r * KAPPA
        @ops << "#{f(x + r)} #{f(y)} m"
        @ops << "#{f(x + w - r)} #{f(y)} l"
        @ops << "#{f(x + w - r + k)} #{f(y)} #{f(x + w)} #{f(y + r - k)} #{f(x + w)} #{f(y + r)} c"
        @ops << "#{f(x + w)} #{f(y + h - r)} l"
        @ops << "#{f(x + w)} #{f(y + h - r + k)} #{f(x + w - r + k)} #{f(y + h)} #{f(x + w - r)} #{f(y + h)} c"
        @ops << "#{f(x + r)} #{f(y + h)} l"
        @ops << "#{f(x + r - k)} #{f(y + h)} #{f(x)} #{f(y + h - r + k)} #{f(x)} #{f(y + h - r)} c"
        @ops << "#{f(x)} #{f(y + r)} l"
        @ops << "#{f(x)} #{f(y + r - k)} #{f(x + r - k)} #{f(y)} #{f(x + r)} #{f(y)} c h"
      end

      def sample_stops(stops, frac)
        return stops.first[1] if frac <= stops.first[0]
        return stops.last[1] if frac >= stops.last[0]

        stops.each_cons(2) do |(o0, c0), (o1, c1)|
          if frac >= o0 && frac <= o1
            t = (o1 - o0).abs < 1e-9 ? 0.0 : (frac - o0) / (o1 - o0)
            return Color.blend(c0, c1, t)
          end
        end
        stops.last[1]
      end

      def resolve_font_key(family, weight)
        fam = (family || figure&.theme&.font_family || "Helvetica").to_s.downcase
        bold = weight.to_i >= 600
        if fam.include?("serif") && !fam.include?("sans-serif")
          bold ? "F4" : "F3"
        elsif fam.include?("mono") || fam.include?("courier") || fam.include?("consolas")
          bold ? "F6" : "F5"
        else
          bold ? "F2" : "F1"
        end
      end

      def estimate_text_width(str, size, bold)
        TextMetrics.width(str, size: size, bold: bold)
      end

      def sanitize_pdf_text(str)
        out = str.to_s.dup
        PDF_TRANSLIT.each { |k, v| out.gsub!(k, v) }
        out.encode("Windows-1252", invalid: :replace, undef: :replace, replace: "?")
      end

      def escape_pdf_string(str)
        str.b.gsub("\\".b, "\\\\".b).gsub("(".b, "\\(".b).gsub(")".b, "\\)".b)
      end
    end

    register(:pdf, PdfBackend)
  end
end
