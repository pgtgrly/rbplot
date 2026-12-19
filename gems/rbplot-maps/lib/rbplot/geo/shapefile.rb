# frozen_string_literal: true

module Rbplot
  module Geo
    # Minimal ESRI Shapefile reader (polygons and multipolygons with their .dbf attributes),
    # enough to load official boundary files straight into a choropleth:
    #
    #   ax.choropleth(data, map: "boundaries/states.shp", key: "STATE_NAME")
    #
    # Reads shape types 5 (Polygon), 15 (PolygonZ) and 25 (PolygonM); other records are
    # skipped. Coordinates must already be longitude/latitude (WGS84): reprojecting from a
    # national grid is out of scope, so convert with ogr2ogr first if the .prj says otherwise.
    module Shapefile
      POLYGON_TYPES = [5, 15, 25].freeze

      Record = Struct.new(:attributes, :polygons, keyword_init: true)

      module_function

      # Returns an Array of Record. polygons is [[outer_ring, hole, ...], ...]; rings are
      # [[lon, lat], ...].
      def read(path)
        shp = File.binread(path)
        raise InvalidDataError, "#{path} is not a shapefile" unless shp.bytesize >= 100 && shp[0, 4].unpack1("N") == 9994

        dbf_path = sibling(path, "dbf")
        attrs = dbf_path ? read_dbf(dbf_path, encoding: dbf_encoding(path)) : []
        records = []
        pos = 100
        idx = 0
        while pos + 8 <= shp.bytesize
          len = shp[pos + 4, 4].unpack1("N") * 2
          content = shp.byteslice(pos + 8, len)
          pos += 8 + len
          polys = parse_polygon(content)
          records << Record.new(attributes: attrs[idx] || {}, polygons: polys) if polys
          idx += 1
        end
        records
      rescue NoMethodError, TypeError, ArgumentError, RangeError, FloatDomainError => e
        raise InvalidDataError, "#{File.basename(path.to_s)} is not a valid shapefile (#{e.class})"
      end

      def sibling(path, ext)
        base = path.sub(/\.shp\z/i, "")
        [".#{ext}", ".#{ext.upcase}"].map { |e| base + e }.find { |p| File.exist?(p) }
      end

      def dbf_encoding(path)
        cpg = sibling(path, "cpg")
        name = cpg ? File.read(cpg).strip : "UTF-8"
        Encoding.find(name.sub(/\A(?:ANSI\s*)?1252\z/, "Windows-1252"))
      rescue ArgumentError
        Encoding::UTF_8
      end

      def parse_polygon(content)
        return nil if content.nil? || content.bytesize < 44

        type = content[0, 4].unpack1("V")
        return nil unless POLYGON_TYPES.include?(type)

        num_parts, num_points = content[36, 8].unpack("VV")
        if num_parts.nil? || num_points.nil? || 44 + 4 * num_parts + 16 * num_points > content.bytesize
          raise InvalidDataError, "shapefile record is truncated"
        end
        parts = content[44, 4 * num_parts].unpack("V*")
        unless parts.each_cons(2).all? { |a, b| a <= b } && parts.all? { |q| q < num_points }
          raise InvalidDataError, "shapefile record has invalid part offsets"
        end
        coords = content[44 + 4 * num_parts, 16 * num_points].unpack("E*")
        rings = parts.each_with_index.map do |start, i|
          stop = i + 1 < parts.length ? parts[i + 1] : num_points
          (start...stop).map { |k| [coords[2 * k], coords[2 * k + 1]] }
        end
        group_rings(rings)
      end

      # Shapefiles store outer rings clockwise and holes counter-clockwise; a hole belongs
      # to the polygon that precedes it.
      def group_rings(rings)
        polys = []
        rings.each do |ring|
          next if ring.length < 4

          if signed_area(ring) <= 0 || polys.empty?
            polys << [ring]
          else
            polys.last << ring
          end
        end
        polys
      end

      def signed_area(ring)
        s = 0.0
        (0...(ring.length - 1)).each { |i| s += ring[i][0] * ring[i + 1][1] - ring[i + 1][0] * ring[i][1] }
        s / 2.0
      end

      def read_dbf(path, encoding: Encoding::UTF_8)
        data = File.binread(path)
        count = data[4, 4].unpack1("V")
        header_len, record_len = data[8, 4].unpack("vv")
        fields = []
        off = 32
        while off < header_len - 1 && data.getbyte(off) != 0x0D
          name = data[off, 11].delete("\x00").strip
          type = data[off + 11]
          size = data.getbyte(off + 16)
          fields << [name, type, size]
          off += 32
        end
        count = [count, record_len.positive? ? (data.bytesize - header_len) / record_len : 0].min.clamp(0, 10_000_000)
        Array.new(count) do |i|
          rec = data.byteslice(header_len + i * record_len, record_len)
          next {} if rec.nil? || rec.empty?

          col = 1
          fields.to_h do |name, type, size|
            raw = rec.byteslice(col, size).to_s
            col += size
            [name, dbf_value(raw, type, encoding)]
          end
        end
      rescue NoMethodError, TypeError, ArgumentError, RangeError, EncodingError => e
        raise InvalidDataError, "#{File.basename(path.to_s)} is not a valid dBASE file (#{e.class})"
      end

      def dbf_value(raw, type, encoding)
        case type
        when "N", "F"
          s = raw.strip
          return nil if s.empty? || s.start_with?("*")

          s.include?(".") || s.match?(/e/i) ? s.to_f : s.to_i
        when "L" then %w[T t Y y].include?(raw.strip)
        else
          raw.dup.force_encoding(encoding).encode("UTF-8", invalid: :replace, undef: :replace).strip
        end
      end
    end
  end
end
