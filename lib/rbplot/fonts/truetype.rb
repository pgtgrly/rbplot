# frozen_string_literal: true

module Rbplot
  module Fonts
    # Reads TrueType (glyf-outline) fonts: character map, metrics and glyph outlines, plus a
    # glyph subset for embedding. OpenType/CFF fonts (.otf with PostScript outlines) are not
    # supported; most system TrueType fonts (Noto *.ttf, Liberation, DejaVu, FreeFont) are.
    class TrueType
      attr_reader :path, :data, :units_per_em, :ascent, :descent, :num_glyphs, :family, :post_script_name,
                  :bbox, :italic_angle, :cap_height, :face_index

      # `index` picks the face inside a TrueType collection (.ttc).
      def self.load(path, index: 0)
        new(File.binread(path), path: path, index: index)
      end

      def initialize(data, path: nil, index: 0)
        @data = data.b
        @path = path
        @face_index = 0
        dir = 0
        if @data.byteslice(0, 4) == "ttcf"
          count = u32(8)
          raise InvalidDataError, "#{path || 'font'} has no face #{index}" if index >= count

          @face_index = index
          dir = u32(12 + 4 * index)
        end
        @tables = read_directory(dir)
        raise InvalidDataError, "#{path || 'font'} has CFF outlines (.otf); use a TrueType .ttf font" if @tables.key?("CFF ") && !@tables.key?("glyf")
        raise InvalidDataError, "#{path || 'font'} is not a TrueType font" unless %w[head hhea maxp hmtx loca glyf].all? { |t| @tables.key?(t) }

        read_head
        read_hhea
        @num_glyphs = u16(@tables["maxp"][0] + 4)
        read_hmtx
        read_cmap
        read_name
        read_post_and_os2
        @glyph_cache = {}
      rescue NoMethodError, TypeError, ArgumentError, RangeError, FloatDomainError, IndexError => e
        raise InvalidDataError, "font is malformed (#{e.class})"
      end

      # Glyph id for a character (0 = .notdef).
      def glyph_id(char)
        @cmap[char.ord] || 0
      end

      def covers?(text)
        text.each_char.all? { |c| c.match?(/\s/) || @cmap.key?(c.ord) }
      end

      def advance(gid)
        @advances[gid] || @advances.last || 0
      end

      # Width of text in units of the font size (no shaping).
      def width(text, size)
        text.each_char.sum { |c| advance(glyph_id(c)) } * size / units_per_em.to_f
      end

      # Contours of a glyph: [[[x, y, on_curve], ...], ...] in font units (composites resolved).
      # Points one glyph may expand to (composites can reuse components exponentially).
      MAX_GLYPH_POINTS = 100_000

      def contours(gid, depth = 0)
        @glyph_cache[gid] ||= begin
          @point_budget = MAX_GLYPH_POINTS
          read_glyph(gid, depth)
        end
      rescue NoMethodError, TypeError, ArgumentError, RangeError, FloatDomainError, IndexError => e
        raise InvalidDataError, "font is malformed (#{e.class})"
      end

      # Contours flattened to polygons (quadratic curves subdivided), in font units.
      def polygons(gid, steps: 4)
        (@polygon_cache ||= {})[[gid, steps]] ||= contours(gid).map { |c| flatten_contour(c, steps) }.freeze
      rescue NoMethodError, TypeError, ArgumentError, RangeError, FloatDomainError, IndexError => e
        raise InvalidDataError, "font is malformed (#{e.class})"
      end

      # The raw `glyf` record of a glyph, and the component glyph ids it references.
      def glyph_record(gid)
        start, stop = glyph_range(gid)
        return ["".b, []] if stop <= start

        rec = @data.byteslice(@tables["glyf"][0] + start, stop - start)
        n = rec.unpack1("s>")
        [rec, n.negative? ? composite_components(rec) : []]
      rescue NoMethodError, TypeError, ArgumentError, RangeError, FloatDomainError, IndexError => e
        raise InvalidDataError, "font is malformed (#{e.class})"
      end

      # A copy of the font whose glyph outlines are kept only for `gids` (plus their
      # components and .notdef). Glyph ids stay the same, so text can use the original ids.
      def subset(gids)
        keep = Set.new([0])
        queue = gids.to_a.dup
        until queue.empty?
          g = queue.shift
          next if keep.include?(g) || g >= @num_glyphs

          keep << g
          queue.concat(glyph_record(g)[1])
        end
        glyf = +"".b
        offsets = []
        @num_glyphs.times do |g|
          offsets << glyf.bytesize
          next unless keep.include?(g)

          rec, = glyph_record(g)
          glyf << rec
          glyf << ("\x00".b * ((4 - rec.bytesize % 4) % 4))
        end
        offsets << glyf.bytesize
        loca = offsets.pack("N*") # long offsets
        head = @data.byteslice(*@tables["head"]).dup
        head[50, 2] = [1].pack("n") # indexToLocFormat = long
        head[8, 4] = [0].pack("N")  # checkSumAdjustment is optional for embedding
        tables = { "head" => head, "loca" => loca, "glyf" => glyf }
        # cmap, post and name are not needed by a CIDFontType2 (glyphs are addressed by id).
        %w[hhea maxp hmtx cvt\  fpgm prep OS/2].each do |t|
          tables[t] = @data.byteslice(*@tables[t]) if @tables[t] && !tables.key?(t)
        end
        build_font(tables)
      rescue NoMethodError, TypeError, ArgumentError, RangeError, FloatDomainError, IndexError => e
        raise InvalidDataError, "font is malformed (#{e.class})"
      end

      private

      def u16(o)
        a = o >= 0 && @data.getbyte(o)
        b = o >= 0 && @data.getbyte(o + 1)
        raise InvalidDataError, "font data is truncated" unless a && b

        a << 8 | b
      end

      def s16(o) = (v = u16(o)) >= 0x8000 ? v - 0x10000 : v

      def u32(o)
        bytes = o >= 0 && @data.byteslice(o, 4)
        raise InvalidDataError, "font data is truncated" unless bytes && bytes.bytesize == 4

        bytes.unpack1("N")
      end

      def read_directory(base)
        n = u16(base + 4)
        (0...n).to_h do |i|
          rec = base + 12 + 16 * i
          [@data.byteslice(rec, 4), [u32(rec + 8), u32(rec + 12)]]
        end
      end

      def read_head
        o, len = @tables["head"]
        raise InvalidDataError, "font head table is truncated" if len < 54 || o + len > @data.bytesize
        @units_per_em = u16(o + 18)
        @bbox = [s16(o + 36), s16(o + 38), s16(o + 40), s16(o + 42)]
        @long_loca = s16(o + 50) == 1
      end

      def read_hhea
        o = @tables["hhea"][0]
        @ascent = s16(o + 4)
        @descent = s16(o + 6)
        @num_hmetrics = u16(o + 34)
      end

      def read_hmtx
        o = @tables["hmtx"][0]
        @advances = (0...@num_hmetrics).map { |i| u16(o + 4 * i) }
      end

      def read_cmap
        @cmap = {}
        return unless @tables["cmap"] # subsets made for embedding address glyphs by id only

        o = @tables["cmap"][0]
        n = u16(o + 2)
        subtables = (0...n).map { |i| [u16(o + 4 + 8 * i), u16(o + 6 + 8 * i), o + u32(o + 8 + 8 * i)] }
        best = subtables.find { |p, e, so| p == 3 && e == 10 && u16(so) == 12 } ||
               subtables.find { |p, _, so| p.zero? && u16(so) == 12 } ||
               subtables.find { |p, e, so| p == 3 && e == 1 && u16(so) == 4 } ||
               subtables.find { |p, _, so| p.zero? && u16(so) == 4 }
        raise InvalidDataError, "font has no Unicode character map" unless best

        so = best[2]
        @cmap = u16(so) == 12 ? read_cmap12(so) : read_cmap4(so)
      end

      def read_cmap4(so)
        segx2 = u16(so + 6)
        ends = so + 14
        starts = ends + segx2 + 2
        deltas = starts + segx2
        ranges = deltas + segx2
        map = {}
        budget = 0x20000 # code points a format-4 table can map; more means a crafted table
        (segx2 / 2).times do |i|
          e = u16(ends + 2 * i)
          s = u16(starts + 2 * i)
          d = u16(deltas + 2 * i)
          r = u16(ranges + 2 * i)
          next if e < s

          budget -= e - s + 1
          raise InvalidDataError, "font character map is too large" if budget.negative?

          (s..e).each do |c|
            next if c == 0xFFFF

            g = if r.zero?
                  (c + d) & 0xFFFF
                else
                  gi = u16(ranges + 2 * i + r + 2 * (c - s))
                  gi.zero? ? 0 : (gi + d) & 0xFFFF
                end
            map[c] = g unless g.zero?
          end
        end
        map
      end

      def read_cmap12(so)
        n = u32(so + 12)
        map = {}
        budget = 0x110000 # every Unicode code point once
        n.times do |i|
          g = so + 16 + 12 * i
          s = u32(g)
          e = u32(g + 4)
          next if e < s

          budget -= e - s + 1
          raise InvalidDataError, "font character map is too large" if budget.negative?

          start_gid = u32(g + 8)
          (s..e).each { |c| map[c] = start_gid + (c - s) }
        end
        map
      end

      def read_name
        @family = nil
        @post_script_name = nil
        return unless (t = @tables["name"])

        o = t[0]
        count = u16(o + 2)
        strings = o + u16(o + 4)
        count.times do |i|
          r = o + 6 + 12 * i
          pid = u16(r)
          nid = u16(r + 6)
          len = u16(r + 8)
          off = u16(r + 10)
          raw = @data.byteslice(strings + off, len)
          text = pid == 1 ? raw.force_encoding("MacRoman").encode("UTF-8", invalid: :replace, undef: :replace) : raw.force_encoding("UTF-16BE").encode("UTF-8", invalid: :replace, undef: :replace)
          @family ||= text if nid == 1
          @post_script_name ||= text if nid == 6
        end
      end

      def read_post_and_os2
        @italic_angle = 0
        if (t = @tables["post"])
          @italic_angle = s16(t[0] + 4)
        end
        @cap_height = (@ascent * 0.7).round
        if (t = @tables["OS/2"]) && t[1] >= 90 && u16(t[0]) >= 2
          @cap_height = s16(t[0] + 88)
        end
      end

      def glyph_range(gid)
        lo = @tables["loca"][0]
        if @long_loca
          [u32(lo + 4 * gid), u32(lo + 4 * gid + 4)]
        else
          [u16(lo + 2 * gid) * 2, u16(lo + 2 * gid + 2) * 2]
        end
      end

      def read_glyph(gid, depth)
        return [] if gid >= @num_glyphs || depth > 8

        start, stop = glyph_range(gid)
        return [] if stop <= start

        o = @tables["glyf"][0] + start
        n = s16(o)
        n.negative? ? read_composite(o, depth) : read_simple(o, n)
      end

      def read_simple(o, ncont)
        ends = (0...ncont).map { |i| u16(o + 10 + 2 * i) }
        raise InvalidDataError, "glyph contour ends are not increasing" unless ends.each_cons(2).all? { |a, b| b > a }

        npts = ends.last.to_i + 1
        @point_budget -= npts + ncont
        raise InvalidDataError, "glyph is too complex" if @point_budget.negative?
        p = o + 10 + 2 * ncont
        p += 2 + u16(p) # instructions
        flags = []
        while flags.length < npts
          f = @data.getbyte(p)
          p += 1
          flags << f
          next unless (f & 8) != 0

          r = @data.getbyte(p)
          p += 1
          r.times { flags << f }
        end
        xs = []
        x = 0
        flags.each do |f|
          if (f & 2) != 0
            d = @data.getbyte(p)
            p += 1
            x += (f & 16) != 0 ? d : -d
          elsif (f & 16).zero?
            x += s16(p)
            p += 2
          end
          xs << x
        end
        ys = []
        y = 0
        flags.each do |f|
          if (f & 4) != 0
            d = @data.getbyte(p)
            p += 1
            y += (f & 32) != 0 ? d : -d
          elsif (f & 32).zero?
            y += s16(p)
            p += 2
          end
          ys << y
        end
        start = 0
        ends.map do |e|
          c = (start..e).map { |i| [xs[i], ys[i], (flags[i] & 1) != 0] }
          start = e + 1
          c
        end
      end

      def read_composite(o, depth)
        p = o + 10
        out = []
        loop do
          @point_budget -= 64 # each component visited costs work even when it adds no points
          raise InvalidDataError, "glyph is too complex" if @point_budget.negative?

          flags = u16(p)
          gid = u16(p + 2)
          p += 4
          if (flags & 1) != 0
            dx = s16(p)
            dy = s16(p + 2)
            p += 4
          else
            dx = @data.getbyte(p)
            dy = @data.getbyte(p + 1)
            dx -= 256 if dx > 127
            dy -= 256 if dy > 127
            p += 2
          end
          a = 1.0
          b = 0.0
          c = 0.0
          d = 1.0
          f2 = ->(q) { s16(q) / 16_384.0 }
          if (flags & 8) != 0
            a = d = f2.call(p)
            p += 2
          elsif (flags & 0x40) != 0
            a = f2.call(p)
            d = f2.call(p + 2)
            p += 4
          elsif (flags & 0x80) != 0
            a = f2.call(p)
            b = f2.call(p + 2)
            c = f2.call(p + 4)
            d = f2.call(p + 6)
            p += 8
          end
          read_glyph(gid, depth + 1).each do |contour|
            @point_budget -= contour.length # copies at every level count too
            raise InvalidDataError, "glyph is too complex" if @point_budget.negative?

            out << contour.map { |x, y, on| [a * x + c * y + dx, b * x + d * y + dy, on] }
          end
          break if (flags & 0x20).zero?
        end
        out
      end

      def composite_components(rec)
        p = 10
        out = []
        loop do
          flags = rec.byteslice(p, 2).unpack1("n")
          out << rec.byteslice(p + 2, 2).unpack1("n")
          p += 4 + ((flags & 1) != 0 ? 4 : 2)
          p += if (flags & 8) != 0 then 2
               elsif (flags & 0x40) != 0 then 4
               elsif (flags & 0x80) != 0 then 8
               else 0
               end
          break if (flags & 0x20).zero?
        end
        out
      end

      # Quadratic B-spline contour to a polygon.
      def flatten_contour(contour, steps)
        return [] if contour.empty?

        pts = []
        n = contour.length
        start = contour.index { |p| p[2] }
        if start.nil?
          a, b = contour[0], contour[1 % n]
          first = [(a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0, true]
          ring = [first] + contour.rotate(1) + [first]
        else
          ring = contour.rotate(start) + [contour[start]]
        end
        pen = ring[0]
        pts << [pen[0].to_f, pen[1].to_f]
        i = 1
        while i < ring.length
          p = ring[i]
          if p[2]
            pts << [p[0].to_f, p[1].to_f]
            pen = p
            i += 1
          else
            nxt = ring[i + 1] || ring[0]
            target = nxt[2] ? nxt : [(p[0] + nxt[0]) / 2.0, (p[1] + nxt[1]) / 2.0, true]
            (1..steps).each do |k|
              t = k / steps.to_f
              mt = 1 - t
              pts << [mt * mt * pen[0] + 2 * mt * t * p[0] + t * t * target[0],
                      mt * mt * pen[1] + 2 * mt * t * p[1] + t * t * target[1]]
            end
            pen = target
            i += nxt[2] ? 2 : 1
          end
        end
        pts
      end

      def build_font(tables)
        tags = tables.keys.sort
        num = tags.length
        es = (Math.log2(num)).floor
        sr = (2**es) * 16
        out = +[0x00010000, num, sr, es, num * 16 - sr].pack("Nn4").b
        offset = 12 + 16 * num
        body = +"".b
        dir = +"".b
        tags.each do |tag|
          t = tables[tag].b
          padded = t + ("\x00".b * ((4 - t.bytesize % 4) % 4))
          sum = padded.unpack("N*").sum & 0xFFFFFFFF
          dir << [tag.ljust(4)].pack("a4") << [sum, offset + body.bytesize, t.bytesize].pack("N3")
          body << padded
        end
        out << dir << body
      end
    end
  end
end
