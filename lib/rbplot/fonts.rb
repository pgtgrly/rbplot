# frozen_string_literal: true

require "set"
require_relative "fonts/truetype"
require_relative "fonts/shaper"

module Rbplot
  # TrueType fonts for text the built-in Helvetica metrics and stroke font cannot draw:
  # Devanagari, Bengali, Tamil and other Indic scripts, Arabic, Hebrew, Thai, CJK.
  #
  #   Rbplot.register_font("Noto Sans Devanagari", "fonts/NotoSansDevanagari-Regular.ttf")
  #
  # Registered fonts are tried first, then common system fonts (Noto, FreeSans, DejaVu,
  # Liberation, Nirmala/Mangal on Windows). When the HarfBuzz shared library is installed
  # (libharfbuzz; `RBPLOT_HARFBUZZ` may name its path) text is shaped with it, so conjuncts,
  # matras and Arabic joining come out right; otherwise characters are placed one by one.
  module Fonts
    PositionedGlyph = Struct.new(:font, :gid, :x, :y, :text, keyword_init: true)
    Layout = Struct.new(:glyphs, :width, :size, keyword_init: true)

    # Text routed through TrueType fonts: anything outside Latin, Greek, Cyrillic and the
    # punctuation/symbol blocks the built-in fonts handle.
    NEEDS_FONT = /[^\u0000-\u052F\u1E00-\u1FFF\u2000-\u2BFF]/.freeze
    COMPLEX = /[\u0590-\u08FF\u0900-\u0DFF\u0E00-\u0EFF\u0F00-\u0FFF\u1000-\u109F\u1780-\u17FF\uA8E0-\uA8FF\uFB1D-\uFDFF\uFE70-\uFEFF]/.freeze

    SYSTEM_CANDIDATES = {
      regular: %w[
        NotoSans-Regular.ttf NotoSansDevanagari-Regular.ttf NotoSansBengali-Regular.ttf NotoSansTamil-Regular.ttf
        NotoSansTelugu-Regular.ttf NotoSansKannada-Regular.ttf NotoSansMalayalam-Regular.ttf NotoSansGujarati-Regular.ttf
        NotoSansGurmukhi-Regular.ttf NotoSansOriya-Regular.ttf NotoSansArabic-Regular.ttf NotoSansHebrew-Regular.ttf
        NotoSansThai-Regular.ttf LiberationSans-Regular.ttf FreeSans.ttf DejaVuSans.ttf Arial.ttf arial.ttf
        Nirmala.ttf Mangal.ttf mangal.ttf Lohit-Devanagari.ttf
        DroidSansFallbackFull.ttf DroidSansFallback.ttf wqy-microhei.ttc wqy-zenhei.ttc msyh.ttc simsun.ttc
        Arial\ Unicode.ttf FreeSerif.ttf Tahoma.ttf tahoma.ttf
      ],
      bold: %w[
        NotoSans-Bold.ttf NotoSansDevanagari-Bold.ttf NotoSansBengali-Bold.ttf NotoSansTamil-Bold.ttf
        NotoSansArabic-Bold.ttf NotoSansHebrew-Bold.ttf NotoSansThai-Bold.ttf LiberationSans-Bold.ttf
        FreeSansBold.ttf DejaVuSans-Bold.ttf Arial\ Bold.ttf arialbd.ttf NirmalaB.ttf FreeSerifBold.ttf tahomabd.ttf
      ]
    }.freeze

    FONT_DIRS = [
      "/usr/share/fonts", "/usr/local/share/fonts", "~/.fonts", "~/.local/share/fonts",
      "/Library/Fonts", "/System/Library/Fonts", "~/Library/Fonts", "C:/Windows/Fonts"
    ].freeze

    @registered = { regular: [], bold: [] }
    @loaded = {}
    @layout_cache = {}
    @mutex = Mutex.new
    @warned = Set.new

    class << self
      # Adds a TrueType font (.ttf, or the first face of a .ttc) ahead of the system fonts.
      def register(name, path, bold: nil)
        raise ArgumentError, "font file not found: #{path}" unless File.file?(path.to_s)

        @mutex.synchronize do
          @registered[:regular].unshift([name.to_s, File.expand_path(path)])
          @registered[:bold].unshift([name.to_s, File.expand_path(bold)]) if bold
          @chain = nil
          @layout_cache.clear
        end
        load_font(File.expand_path(path))
      end

      def registered
        @registered.transform_values(&:dup)
      end

      def reset!
        @mutex.synchronize do
          @registered = { regular: [], bold: [] }
          @chain = nil
          @system = nil
          @layout_cache.clear
        end
      end

      # Whether `text` needs a TrueType font (it holds characters the built-in fonts lack).
      def needed?(text)
        text.to_s.match?(NEEDS_FONT)
      end

      def complex?(text)
        text.to_s.match?(COMPLEX)
      end

      # Fonts tried in order: registered, then installed system fonts.
      def chain(bold: false)
        @mutex.synchronize do
          @chain ||= {}
          @chain[bold] ||= begin
            paths = (bold ? @registered[:bold].map(&:last) : []) + @registered[:regular].map(&:last)
            paths += system_paths(:bold) if bold
            paths += system_paths(:regular)
            paths.uniq
          end
        end.filter_map { |p| load_font(p) }
      end

      # The first font that has a glyph for `char`.
      def font_for(char, bold: false)
        chain(bold: bold).find { |f| f.glyph_id(char).positive? }
      end

      # Whether some font covers every non-space character of `text`.
      def covers?(text, bold: false)
        fonts = chain(bold: bold)
        text.to_s.each_char.all? { |c| c.match?(/\s/) || fonts.any? { |f| f.glyph_id(c).positive? } }
      end

      def available?
        !chain.empty?
      end

      # A font able to stand in for Helvetica (metric-compatible when Liberation Sans is installed).
      # A theme's CSS font stack as an installed TrueType font, for PNG and PDF: monospace,
      # serif and condensed stacks map to common free fonts; nil means "use the default".
      FAMILY_FILES = {
        mono: [%w[JetBrainsMono-Regular.ttf JetBrainsMono-Bold.ttf], %w[LiberationMono-Regular.ttf LiberationMono-Bold.ttf],
               %w[DejaVuSansMono.ttf DejaVuSansMono-Bold.ttf], %w[consola.ttf consolab.ttf]],
        serif: [%w[LiberationSerif-Regular.ttf LiberationSerif-Bold.ttf], %w[DejaVuSerif.ttf DejaVuSerif-Bold.ttf],
                %w[FreeSerif.ttf FreeSerifBold.ttf], %w[times.ttf timesbd.ttf], %w[georgia.ttf georgiab.ttf]],
        condensed: [%w[LiberationSansNarrow-Regular.ttf LiberationSansNarrow-Bold.ttf],
                    %w[DejaVuSansCondensed.ttf DejaVuSansCondensed-Bold.ttf], %w[arialn.ttf arialnb.ttf]]
      }.freeze

      def family_kind(stack)
        s = stack.to_s
        return :mono if s.match?(/monospace|\bMono\b|Consolas|Menlo|Courier/i)
        return :condensed if s.match?(/Oswald|Bebas|Narrow|Condensed|Impact/i)
        return :serif if s.match?(/(?<!sans-)serif|Georgia|Times|Palatino|Bodoni|Didot|Garamond/i)

        nil
      end

      def for_family(stack, bold: false)
        kind = family_kind(stack) or return nil
        @family_fonts ||= {}
        key = [kind, bold]
        return @family_fonts[key] if @family_fonts.key?(key)

        index = system_index
        path = FAMILY_FILES[kind].filter_map { |pair| index[pair[bold ? 1 : 0]] || index[pair[0]] }.first
        @family_fonts[key] = path ? load_path(path) : nil
      rescue StandardError
        @family_fonts[key] = nil
      end

      def latin_font(bold: false)
        chain(bold: bold).find { |f| f.family.to_s.match?(/Liberation Sans|Arimo|Arial|Helvetica/i) } || font_for("A", bold: bold)
      end

      # Shapes `text` at `size` points: glyphs positioned from the start of the baseline (y up).
      # `font` is tried first; characters it lacks fall back along the chain.
      def layout(text, size:, bold: false, font: nil)
        str = text.to_s
        key = [str, bold, font&.object_id]
        base = @mutex.synchronize { @layout_cache[key] }
        unless base
          base = layout_units(str, bold: bold, font: font)
          @mutex.synchronize do
            @layout_cache.shift if @layout_cache.size > 4096
            @layout_cache[key] = base
          end
        end
        scale = size.to_f
        Layout.new(
          glyphs: base[:glyphs].map { |g| PositionedGlyph.new(font: g[0], gid: g[1], x: g[2] * scale, y: g[3] * scale, text: g[4]) },
          width: base[:width] * scale, size: scale
        )
      end

      # Advance width of `text` at `size`, or nil when no installed font covers it.
      def width(text, size:, bold: false)
        return nil unless available?

        layout(text, size: size, bold: bold).width
      end

      # The cached font for a file (loads it on first use).
      def load_path(path, index: 0)
        index.zero? ? load_font(path) : (@loaded[[path, index]] ||= TrueType.load(path, index: index))
      end

      # A document-wide resource name for an embedded font ("TT1", "TT2"...).
      def resource_name(font)
        @mutex.synchronize do
          @names ||= {}
          @names[font.object_id] ||= "TT#{@names.size + 1}"
        end
      end

      def warn_once(key, message)
        return if @warned.include?(key)

        @warned << key
        warn "rbplot: #{message}"
      end

      private

      def load_font(path)
        return @loaded[path] if @loaded.key?(path)

        @loaded[path] = begin
          TrueType.load(path)
        rescue InvalidDataError, StandardError => e
          warn_once([:font, path], "skipping font #{path}: #{e.message}")
          nil
        end
      end

      def system_index
        @system ||= begin
          dirs = FONT_DIRS.map { |d| File.expand_path(d) }
          dirs += ENV.fetch("RBPLOT_FONT_PATH", "").split(File::PATH_SEPARATOR)
          index = {}
          dirs.uniq.each do |dir|
            next unless File.directory?(dir)

            Dir.glob(File.join(dir, "**", "*.{ttf,ttc,TTF,TTC}")).each { |p| index[File.basename(p)] ||= p }
          end
          index
        end
      end

      def system_paths(weight)
        index = system_index
        SYSTEM_CANDIDATES[weight].filter_map { |name| index[name] }
      end

      # Layout at size 1, in ems: font runs split where coverage changes, each shaped.
      def layout_units(str, bold:, font:)
        fonts = font ? ([font] + chain(bold: bold)).uniq : chain(bold: bold)
        return { glyphs: [], width: 0.0 } if fonts.empty? || str.empty?

        runs = []
        str.each_char do |c|
          f = if c.match?(/\s/) && runs.any? then runs.last[0]
              else fonts.find { |ft| ft.glyph_id(c).positive? } || runs.last&.first || fonts.first
              end
          if runs.any? && runs.last[0].equal?(f)
            runs.last[1] << c
          else
            runs << [f, +c]
          end
        end
        if Shaper.available?
          rtl = str.match?(/[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]/) && !str.match?(/[A-Za-z0-9]/)
          runs.reverse! if rtl && runs.length > 1
        elsif complex?(str)
          warn_once(:no_harfbuzz, "complex-script text is drawn without shaping; install HarfBuzz (libharfbuzz) for correct conjuncts and joining")
        end

        glyphs = []
        pen = 0.0
        runs.each do |f, text|
          em = f.units_per_em.to_f
          shaped(f, text).each do |gid, adv, xo, yo, piece|
            glyphs << [f, gid, pen + xo / em, yo / em, piece]
            pen += adv / em
          end
        end
        { glyphs: glyphs, width: pen }
      end

      # Glyphs of one single-font run: [gid, advance, x_offset, y_offset, text] in font units;
      # `text` is the cluster a glyph belongs to (a conjunct's glyphs all carry the conjunct).
      def shaped(font, text)
        if Shaper.available?
          infos = Shaper.shape(font, text)
          if infos
            bytes = text.b
            starts = infos.map { |i| i[1] }.uniq.sort
            return infos.map do |gid, cluster, adv, xo, yo, first|
              nxt = starts.find { |s| s > cluster } || bytes.bytesize
              _ = first
              [gid, adv, xo, yo, bytes.byteslice(cluster, nxt - cluster).force_encoding("UTF-8")]
            end
          end
        end
        text.each_char.map do |c|
          gid = font.glyph_id(c)
          [gid, font.advance(gid), 0, 0, c]
        end
      end
    end
  end

  # Registers a TrueType font for non-Latin text in PNG and PDF output; see Fonts.
  def self.register_font(name, path, bold: nil)
    Fonts.register(name, path, bold: bold)
  end
end
