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

    # Output options match Figure#to_pdf: `tagged:` (headings, paragraphs, tables and figures
    # with alt text in a structure tree), `pdfa:` (PDF/A-2b), `pdfua:` (PDF/UA-1),
    # `color: :cmyk`, `icc_profile:`, `embed_fonts:` and `lang:`.
    #
    # `parallel: 4` (or `true` for one per CPU) renders the figures in forked worker processes
    # when the PDF is written, so add figures in their final state. Processes rather than
    # Ractors: figures, themes and caches are ordinary mutable Ruby objects, which Ractors
    # cannot share without deep-freezing everything. Where fork is unavailable (Windows,
    # JRuby) figures render one after another.
    def initialize(size: :a4, margin: 54, title: nil, subtitle: nil, author: nil, theme: :impeccable,
                   footer: true, tagged: false, pdfa: false, pdfua: false, color: :rgb, icc_profile: nil,
                   embed_fonts: false, lang: nil, parallel: nil)
      @parallel = parallel == true ? Report.processor_count : parallel.to_i
      @output = { tagged: tagged || pdfa || pdfua, pdfa: pdfa, pdfua: pdfua, color: color, icc_profile: icc_profile,
                  embed_fonts: embed_fonts, lang: lang }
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
      @backend.mark("H#{[level, 0].max + 1}") do
        lines.each do |line|
          @cursor += size * 1.05
          @backend.draw_text(@margin, @cursor, line, color: @theme.title_color, size: size, weight: 700)
          @cursor += size * 0.2
        end
      end
      @cursor += size * 0.45
      self
    end

    def text(str, size: 10.5, color: nil, leading: 1.45)
      return self if str.nil?

      str.to_s.split(/\n{2,}/).each do |para|
        lines = TextMetrics.wrap(para.gsub(/\s+/, " ").strip, size: size, max_width: content_width, max_lines: 10_000)
        @backend.begin_mark("P")
        lines.each do |line|
          ensure_room(size * leading)
          @cursor += size * leading
          @backend.draw_text(@margin, @cursor - size * (leading - 1) / 2, line, color: color || @theme.text_color, size: size)
        end
        @backend.end_mark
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
      parts = @parallel > 1 ? { deferred: fig } : render_parts(fig)
      embed(parts, @margin + (content_width - w) / 2.0, @cursor, scale, alt: Agent::Describe.summarize(fig).alt_text)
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
        @backend.begin_mark("TR")
        cells.each_with_index do |cell, i|
          numeric = cell.match?(/\A[-+$€£₹¥]?[\d,.\s]+[%KMBkGT]?\z/) && !bold
          tx = numeric ? x + widths[i] - 6 : x + 6
          @backend.mark(bold ? "TH" : "TD") do
            @backend.draw_text(tx, base, cell, color: bold ? @theme.title_color : @theme.text_color, size: size,
                                               weight: bold ? 700 : 400, anchor: numeric ? :end : :start)
          end
          x += widths[i]
        end
        @backend.end_mark
        @cursor += row_h
        @backend.draw_line(@margin, @cursor, @margin + widths.sum, @cursor,
                           stroke: bold ? @theme.spine_color : @theme.grid_color, stroke_width: bold ? 0.9 : 0.6)
      end
      @backend.begin_mark("Table")
      strings.each_with_index { |cells, i| draw_row.call(cells, header && i.zero?) }
      @backend.end_mark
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
      open = @backend ? @backend.open_marks : []
      open.length.times { @backend.end_mark }
      finish_page
      @backend = Backends::PdfBackend.new(nil, **@output)
      @backend.begin_figure(width: @page_w, height: @page_h, background: "#ffffff")
      @embeds = []
      @cursor = @margin
      open.each { |tag, alt| @backend.begin_mark(tag, alt: alt) }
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
      backend = Backends::PdfBackend.new(fig, **@output)
      fig.render_to(backend)
      backend.page_parts
    end

    def embed(parts, x, top, scale, alt: nil)
      key = "figure#{@embeds.length}"
      @backend.slot(key)
      @embeds << { parts: parts, x: x, top: top, scale: scale, alt: alt, slot: key }
    end

    # --- PDF assembly ---------------------------------------------------------

    def assemble
      finish_page if @backend
      render_deferred
      pages = @pages.dup
      @pages.pop(pages.length)
      new_page # keep the report appendable after to_pdf
      writer = PdfWriter.new(title: @title || (@output[:pdfua] ? "Report" : nil), author: @author, lang: @output[:lang],
                             tagged: @output[:tagged], pdfa: @output[:pdfa], pdfua: @output[:pdfua],
                             color: @output[:color], icc_profile: @output[:icc_profile])
      pages.each_with_index do |page, page_no|
        pieces = [PdfWriter::Piece.new(parts: page[:parts])]
        page[:embeds].each do |emb|
          h = emb[:parts][:height] * emb[:scale]
          pieces << PdfWriter::Piece.new(parts: emb[:parts], place: [emb[:scale], emb[:x], @page_h - emb[:top] - h],
                                         tag: "Figure", alt: emb[:alt], slot: emb[:slot])
        end
        artifacts = @footer ? [footer_parts(page_no + 1, pages.length)] : []
        writer.add_page(width: @page_w, height: @page_h, pieces: pieces, artifacts: artifacts)
      end
      writer.to_pdf
    end

    def self.processor_count
      require "etc"
      Etc.nprocessors
    rescue StandardError
      2
    end

    # Renders figures added with `parallel:` - in forked workers when there are several.
    def render_deferred
      pending = @pages.flat_map { |page| page[:embeds] }.select { |e| e[:parts].key?(:deferred) }
      return if pending.empty?

      figures = pending.map { |e| e[:parts][:deferred] }
      results = if figures.length > 1 && Process.respond_to?(:fork) && RUBY_ENGINE == "ruby"
                  render_in_workers(figures)
                else
                  figures.map { |fig| render_parts(fig) }
                end
      pending.zip(results) { |e, parts| e[:parts] = parts }
    end

    def render_in_workers(figures)
      slices = figures.each_with_index.group_by { |_, i| i % [@parallel, figures.length].min }.values
      workers = slices.map do |slice|
        reader, writer = IO.pipe
        reader.binmode
        writer.binmode
        pid = fork do
          reader.close
          payload = begin
            [:ok, slice.map { |fig, i| [i, portable_parts(render_parts(fig))] }]
          rescue Exception => e # rubocop:disable Lint/RescueException
            [:error, e.class.name, e.message, e.backtrace&.first(5)]
          end
          writer.write(Marshal.dump(payload))
          writer.close
          exit!(0)
        end
        writer.close
        [pid, reader]
      end
      results = Array.new(figures.length)
      workers.each do |pid, reader|
        data = reader.read
        reader.close
        Process.wait(pid)
        status, *rest = Marshal.load(data) # rubocop:disable Security/MarshalLoad -- our own child process
        raise Error, "figure rendering failed in a worker: #{rest[0]}: #{rest[1]}\n#{Array(rest[2]).join("\n")}" unless status == :ok

        rest[0].each { |i, parts| results[i] = adopt_parts(parts) }
      end
      results
    end

    # Fonts travel between processes by file path; the parent gives them its own resource names.
    def portable_parts(parts)
      parts.merge(fonts: parts[:fonts].transform_values { |font| [font.path, font.face_index] })
    end

    def adopt_parts(parts)
      renames = {}
      fonts = {}
      parts[:fonts].each do |name, (path, index)|
        font = Fonts.load_path(path, index: index)
        new_name = Fonts.resource_name(font)
        renames[name] = new_name
        fonts[new_name] = font
      end
      return parts.merge(fonts: fonts) if renames.empty?

      ops = parts[:ops].map { |op| op.gsub(%r{/(TT\d+) }) { "/#{renames.fetch(Regexp.last_match(1), Regexp.last_match(1))} " } }
      glyphs = parts[:glyphs].to_h { |name, g| [renames.fetch(name, name), g] }
      parts.merge(ops: ops, fonts: fonts, glyphs: glyphs)
    end

    def footer_parts(number, total)
      pdf = Backends::PdfBackend.new(nil, **@output)
      pdf.begin_figure(width: @page_w, height: @page_h, background: "none")
      label = "#{number} / #{total}"
      pdf.draw_text(@page_w - @margin, @page_h - @margin / 2, label, color: @theme.caption_color, size: 8.5, anchor: :end)
      pdf.draw_text(@margin, @page_h - @margin / 2, @title.to_s, color: @theme.caption_color, size: 8.5) if @title && number > 1
      pdf.page_parts
    end
  end

  def self.report(**opts)
    r = Report.new(**opts)
    yield(r) if block_given?
    r
  end
end
