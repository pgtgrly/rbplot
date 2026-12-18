# frozen_string_literal: true

require "zlib"
require_relative "backends/pdf_backend"
require_relative "text_metrics"

module Rbplot
  # Multi-page PDF reports: headings, wrapped paragraphs, vector charts and tables,
  # with page numbers. Pure Ruby, no Prawn needed.
  #
  #   report = Rbplot::Report.new(title: "Q4 revenue review", subtitle: "Prepared 2026-01-05")
  #   report.heading("Revenue")
  #   report.text("Enterprise grew 18% quarter over quarter, driven by ...")
  #   report.figure(fig)                       # full content width, vector
  #   report.table([["Region", "MRR"], ["EU", "$1.2M"], ["US", "$2.4M"]])
  #   report.page_break
  #   report.save("q4.pdf")
  class Report
    SIZES = { a4: [595.28, 841.89], letter: [612.0, 792.0], a5: [419.53, 595.28] }.freeze

    attr_reader :pages

    def initialize(size: :a4, margin: 54, title: nil, subtitle: nil, author: nil, theme: :impeccable,
                   footer: true)
      @page_w, @page_h = size.is_a?(Array) ? size.map(&:to_f) : SIZES.fetch(size.to_sym)
      @margin = margin.to_f
      @theme = Theme.resolve(theme)
      @footer = footer
      @author = author
      @title = title
      @pages = []
      new_page
      if title
        heading(title, level: 0)
        text(subtitle, size: 11, color: @theme.subtitle_color) if subtitle
        space(10)
      end
    end

    def content_width
      @page_w - 2 * @margin
    end

    # level 0 = document title, 1 = section, 2 = subsection.
    def heading(str, level: 1)
      size = { 0 => 22.0, 1 => 15.0, 2 => 12.5 }.fetch(level, 12.5)
      space(level.zero? ? 0 : 10)
      lines = TextMetrics.wrap(str.to_s, size: size, bold: true, max_width: content_width, max_lines: 4)
      ensure_room(lines.length * size * 1.25 + size * 2.5)
      lines.each do |line|
        @cursor += size * 1.05
        @backend.draw_text(@margin, @cursor, line, color: @theme.title_color, size: size, weight: 700)
        @cursor += size * 0.2
      end
      @cursor += size * 0.45
      self
    end

    def text(str, size: 10.5, color: nil, leading: 1.45)
      return self if str.nil?

      str.to_s.split(/\n{2,}/).each do |para|
        lines = TextMetrics.wrap(para.gsub(/\s+/, " ").strip, size: size, max_width: content_width, max_lines: 10_000)
        lines.each do |line|
          ensure_room(size * leading)
          @cursor += size * leading
          @backend.draw_text(@margin, @cursor - size * (leading - 1) / 2, line, color: color || @theme.text_color, size: size)
        end
        @cursor += size * 0.7
      end
      self
    end

    # Places a Figure as vector graphics. width: :full (default) or points.
    def figure(fig, width: :full, caption: nil)
      w = width == :full ? content_width : [width.to_f, content_width].min
      scale = w / fig.width
      h = fig.height * scale
      if h > usable_height
        scale = usable_height / fig.height
        w = fig.width * scale
        h = usable_height
      end
      ensure_room(h + (caption ? 22 : 8))
      parts = render_parts(fig)
      embed(parts, @margin + (content_width - w) / 2.0, @cursor, scale)
      @cursor += h + 6
      text(caption, size: 9, color: @theme.caption_color) if caption
      @cursor += 6
      self
    end

    # rows: Array of Arrays; the first row is the header. Numeric-looking cells align right.
    def table(rows, header: true, size: 9.5, col_widths: nil)
      return self if rows.empty?

      cols = rows.map(&:length).max
      strings = rows.map { |r| Array.new(cols) { |i| r[i].is_a?(Numeric) ? Ticker.format_number(r[i]) : r[i].to_s } }
      widths = col_widths || column_widths(strings, size)
      row_h = size * 2.1
      draw_row = lambda do |cells, bold|
        ensure_room(row_h)
        x = @margin
        base = @cursor + row_h * 0.66
        cells.each_with_index do |cell, i|
          numeric = cell.match?(/\A[-+$€£₹¥]?[\d,.\s]+[%KMBkGT]?\z/) && !bold
          tx = numeric ? x + widths[i] - 6 : x + 6
          @backend.draw_text(tx, base, cell, color: bold ? @theme.title_color : @theme.text_color, size: size,
                                             weight: bold ? 700 : 400, anchor: numeric ? :end : :start)
          x += widths[i]
        end
        @cursor += row_h
        @backend.draw_line(@margin, @cursor, @margin + widths.sum, @cursor,
                           stroke: bold ? @theme.spine_color : @theme.grid_color, stroke_width: bold ? 0.9 : 0.6)
      end
      strings.each_with_index { |cells, i| draw_row.call(cells, header && i.zero?) }
      @cursor += 12
      self
    end

    def space(points)
      @cursor += points.to_f
      self
    end

    def page_break
      new_page
      self
    end

    def to_pdf
      assemble
    end

    def save(path)
      File.binwrite(path, to_pdf)
      path
    end

    private

    def usable_height
      @page_h - 2 * @margin - (@footer ? 18 : 0)
    end

    def new_page
      finish_page
      @backend = Backends::PdfBackend.new(nil)
      @backend.begin_figure(width: @page_w, height: @page_h, background: "#ffffff")
      @embeds = []
      @cursor = @margin
    end

    def finish_page
      return unless @backend

      @pages << { parts: @backend.page_parts, embeds: @embeds }
      @backend = nil
    end

    def ensure_room(height)
      new_page if @cursor + height > @margin + usable_height && @cursor > @margin + 1
    end

    def column_widths(strings, size)
      natural = Array.new(strings.first.length) do |i|
        strings.map.with_index { |r, ri| TextMetrics.width(r[i], size: size, bold: ri.zero?) }.max + 14
      end
      total = natural.sum
      return natural if total <= content_width

      natural.map { |w| w * content_width / total }
    end

    def render_parts(fig)
      backend = Backends::PdfBackend.new(fig)
      fig.render_to(backend)
      backend.page_parts
    end

    def embed(parts, x, top, scale)
      @embeds << { parts: parts, x: x, top: top, scale: scale }
    end

    # --- PDF assembly ---------------------------------------------------------

    FONTS = [%w[F1 Helvetica], %w[F2 Helvetica-Bold], %w[F3 Times-Roman], %w[F4 Times-Bold],
             %w[F5 Courier], %w[F6 Courier-Bold]].freeze

    def assemble
      finish_page if @backend
      pages = @pages.dup
      @pages.pop(pages.length)
      new_page # keep the report appendable after to_pdf
      objects = []
      add = ->(body) { objects << body; objects.length }

      catalog = add.call(nil)
      pages_id = add.call(nil)
      font_ids = FONTS.map { |_, base| add.call("<< /Type /Font /Subtype /Type1 /BaseFont /#{base} /Encoding /WinAnsiEncoding >>") }
      font_res = FONTS.each_with_index.map { |(k, _), i| "/#{k} #{font_ids[i]} 0 R" }.join(" ")

      page_ids = []
      pages.each_with_index do |page, page_no|
        gs_res = []
        xobj_res = []
        ops = []
        merge = lambda do |parts, prefix|
          renames = {}
          parts[:gstates].each do |(fa, sa), name|
            new_name = "#{prefix}#{name}"
            renames[name] = new_name
            gs_res << "/#{new_name} #{add.call("<< /Type /ExtGState /ca #{fmt(fa)} /CA #{fmt(sa)} >>")} 0 R"
          end
          parts[:images].each do |img|
            smask = add.call(image_object(img[:w], img[:h], "/DeviceGray", img[:alpha], nil))
            id = add.call(image_object(img[:w], img[:h], "/DeviceRGB", img[:rgb], smask))
            new_name = "#{prefix}#{img[:name]}"
            renames[img[:name]] = new_name
            xobj_res << "/#{new_name} #{id} 0 R"
          end
          parts[:ops].map { |op| op.gsub(%r{/(GS\d+|Im\d+)\b}) { "/#{renames.fetch(Regexp.last_match(1), Regexp.last_match(1))}" } }
        end

        ops.concat(merge.call(page[:parts], "P#{page_no}_"))
        page[:embeds].each_with_index do |emb, ei|
          parts = emb[:parts]
          h = parts[:height] * emb[:scale]
          y = @page_h - emb[:top] - h
          ops << "q #{fmt(emb[:scale])} 0 0 #{fmt(emb[:scale])} #{fmt(emb[:x])} #{fmt(y)} cm"
          ops << "0 0 #{fmt(parts[:width])} #{fmt(parts[:height])} re W n"
          ops.concat(merge.call(parts, "P#{page_no}E#{ei}_"))
          ops << "Q"
        end
        ops.concat(footer_ops(page_no + 1, pages.length)) if @footer

        stream = Zlib::Deflate.deflate(ops.join("\n"))
        content = add.call("<< /Length #{stream.bytesize} /Filter /FlateDecode >>\nstream\n".b + stream + "\nendstream".b)
        res = "/Font << #{font_res} >>"
        res += " /ExtGState << #{gs_res.join(' ')} >>" unless gs_res.empty?
        res += " /XObject << #{xobj_res.join(' ')} >>" unless xobj_res.empty?
        page_ids << add.call("<< /Type /Page /Parent #{pages_id} 0 R /MediaBox [0 0 #{fmt(@page_w)} #{fmt(@page_h)}] " \
                             "/Resources << #{res} >> /Contents #{content} 0 R >>")
      end

      objects[catalog - 1] = "<< /Type /Catalog /Pages #{pages_id} 0 R >>"
      objects[pages_id - 1] = "<< /Type /Pages /Kids [#{page_ids.map { |i| "#{i} 0 R" }.join(' ')}] /Count #{page_ids.length} >>"
      info = add.call("<< /Producer (rbplot #{VERSION})#{@title ? " /Title (#{pdf_string(@title)})" : ''}" \
                      "#{@author ? " /Author (#{pdf_string(@author)})" : ''} >>")
      write(objects, catalog, info)
    end

    def footer_ops(number, total)
      pdf = Backends::PdfBackend.new(nil)
      pdf.begin_figure(width: @page_w, height: @page_h, background: "none")
      label = "#{number} / #{total}"
      pdf.draw_text(@page_w - @margin, @page_h - @margin / 2, label, color: @theme.caption_color, size: 8.5, anchor: :end)
      pdf.draw_text(@margin, @page_h - @margin / 2, @title.to_s, color: @theme.caption_color, size: 8.5) if @title && number > 1
      pdf.page_parts[:ops].drop(1)
    end

    def image_object(w, h, colorspace, data, smask)
      body = Zlib::Deflate.deflate(data)
      "<< /Type /XObject /Subtype /Image /Width #{w} /Height #{h} /ColorSpace #{colorspace} /BitsPerComponent 8 " \
        "#{smask ? "/SMask #{smask} 0 R " : ''}/Filter /FlateDecode /Length #{body.bytesize} >>\nstream\n".b + body + "\nendstream".b
    end

    def write(objects, root, info)
      buf = +"%PDF-1.4\n%\xE2\xE3\xCF\xD3\n".b
      offsets = []
      objects.each_with_index do |body, i|
        offsets << buf.bytesize
        buf << "#{i + 1} 0 obj\n".b << body.to_s.b << "\nendobj\n".b
      end
      xref = buf.bytesize
      buf << "xref\n0 #{objects.length + 1}\n0000000000 65535 f \n".b
      offsets.each { |off| buf << format("%010d 00000 n \n", off).b }
      buf << "trailer\n<< /Size #{objects.length + 1} /Root #{root} 0 R /Info #{info} 0 R >>\nstartxref\n#{xref}\n%%EOF\n".b
      buf
    end

    def pdf_string(str)
      str.to_s.encode("Windows-1252", invalid: :replace, undef: :replace, replace: "?").b
         .gsub("\\".b, "\\\\\\\\".b).gsub("(".b, "\\(".b).gsub(")".b, "\\)".b)
    end

    def fmt(num)
      v = num.to_f.round(3)
      v == v.to_i ? v.to_i.to_s : v.to_s
    end
  end

  def self.report(**opts)
    r = Report.new(**opts)
    yield(r) if block_given?
    r
  end
end
