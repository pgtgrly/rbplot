# frozen_string_literal: true

require "json"
require_relative "artist/base"

require_relative "geo/shapefile"

module Rbplot
  # Map data and projections for choropleths and geographic scatter plots.
  #
  # Bundled boundaries (Natural Earth 10m, public domain, simplified):
  #   :world  - countries (keys: name, ISO A3, ISO A2, Natural Earth ADM0_A3)
  #   :india  - 36 states and union territories (keys: name, ISO 3166-2)
  #   :usa    - 51 states incl. DC (keys: name, postal code); Alaska and Hawaii are inset
  #
  # Disputed borders follow Natural Earth's default (de facto) view unless you pick a
  # worldview: each country's own legal view, as published by Natural Earth.
  #
  #   ax.choropleth(data, map: :india, worldview: :ind)    # India's official map
  #   Rbplot.configure { |c| c.worldview = :ind }           # ... for every map
  #   Rbplot::Geo.worldviews                                # => { "ARG" => "Argentina", ... }
  #
  # More detail is an optional download (about 1.3 MB): `rbplot maps install medium`, then
  # `detail: :medium` (or c.map_detail = :medium). Your own boundaries work too: a GeoJSON
  # Hash, string or path, or an ESRI shapefile path, or a name registered with Geo.register.
  module Geo
    DIR = File.expand_path("geo", __dir__)
    BUNDLED = %i[world india usa].freeze
    DETAILS = %i[low medium].freeze
    PROJECTIONS = %i[equal_earth mercator equirectangular].freeze
    DEFAULT_PACK_URL = "https://pranavgarg.in/rbplot/maps"

    Feature = Struct.new(:name, :keys, :rings, keyword_init: true)

    @cache = {}
    @registry = {}

    module_function

    # Runs the block with map sources limited to bundled maps, registered names and inline
    # GeoJSON: no file paths (Chart Specs from people or models must not read local files).
    def restrict_sources
      previous = Thread.current[:rbplot_restricted_maps]
      Thread.current[:rbplot_restricted_maps] = true
      yield
    ensure
      Thread.current[:rbplot_restricted_maps] = previous
    end

    def unrestricted
      previous = Thread.current[:rbplot_restricted_maps]
      Thread.current[:rbplot_restricted_maps] = false
      yield
    ensure
      Thread.current[:rbplot_restricted_maps] = previous
    end

    def restricted_sources?
      Thread.current[:rbplot_restricted_maps] == true
    end

    # Returns an Array of Feature (rings are [[lon, lat], ...] outer rings).
    def features(map, key: nil, worldview: nil, detail: nil)
      map = map.scrub("\uFFFD") if map.is_a?(String) && !map.valid_encoding?
      name = bundled_name(map)
      if name
        view = normalize_worldview(worldview.nil? ? Rbplot.config.worldview : worldview)
        level = normalize_detail(detail || Rbplot.config.map_detail)
        return @cache[[name, view, level]] ||= build_bundled(name, view, level)
      end
      if (reg = map.respond_to?(:to_sym) && @registry[map.to_sym])
        # The app registered this source, so it may be a file even while specs are restricted.
        return @cache[[:registered, map.to_sym]] ||= unrestricted { load_source(reg[:source], key || reg[:key]) }
      end
      if restricted_sources? && map.is_a?(String) && !map.lstrip.start_with?("{")
        raise InvalidDataError, "map: #{map[0, 60].inspect} is not a bundled or registered map. Chart specs cannot " \
                                "read files: register it in Ruby with Rbplot::Geo.register(:name, path) and use " \
                                "map: \"name\", or pass inline GeoJSON"
      end

      load_source(map, key)
    end

    def bundled_name(map)
      return map if map.is_a?(Symbol) && BUNDLED.include?(map)
      return map.to_sym if map.is_a?(String) && BUNDLED.include?(map.to_sym) && (restricted_sources? || !File.exist?(map))

      nil
    end

    # Makes your own boundaries available by name:
    #   Rbplot::Geo.register(:districts, "data/districts.shp", key: "DISTRICT")
    #   ax.choropleth(values, map: :districts)
    def register(name, source, key: nil)
      raise InvalidStyleError, "#{name.inspect} is a bundled map name" if BUNDLED.include?(name.to_sym)

      @registry[name.to_sym] = { source: source, key: key }
      @cache.delete([:registered, name.to_sym])
      name.to_sym
    end

    def registered
      @registry.keys
    end

    # Worldviews published by Natural Earth: { "IND" => "India", ... }.
    def worldviews
      worldview_table(:low).to_h { |code, v| [code, v["title"]] }
    end

    def normalize_worldview(view)
      return nil if view.nil? || view.to_s.empty? || %w[default de_facto].include?(view.to_s.downcase)

      code = view.to_s.upcase
      return code if worldview_table(:low).key?(code)

      raise InvalidStyleError, "Unknown worldview #{view.inspect}. Available: default, #{worldview_table(:low).keys.map(&:downcase).join(', ')}"
    end

    def normalize_detail(detail)
      level = (detail || :low).to_sym
      raise InvalidStyleError, "detail must be one of #{DETAILS.join(', ')}" unless DETAILS.include?(level)

      level
    end

    def build_bundled(name, view, level)
      data = map_table(name, level)
      feats = data["features"]
      if view
        change = worldview_table(level).dig(view, "maps", name.to_s)
        feats = apply_worldview(feats, change) if change
      end
      feats.map do |f|
        rings = f["rings"].map { |flat| flat.each_slice(2).map { |lon, lat| [lon / 100.0, lat / 100.0] } }
        rings = inset_usa(f["code"], rings) if name == :usa
        keys = [f["name"], f["iso_a3"], f["iso_a2"], f["code"], f["id"]].compact.map { |k| k.to_s.downcase }.uniq
        Feature.new(name: f["name"], keys: keys, rings: rings)
      end
    end

    # Applies a worldview delta: features removed, rings kept by index, rings added.
    def apply_worldview(features, change)
      removed = (change["remove"] || []).to_h { |id| [id, true] }
      edits = (change["change"] || []).to_h { |c| [c["id"], c] }
      out = features.filter_map do |f|
        next if removed[f["id"]]

        c = edits.delete(f["id"])
        next f unless c

        f.merge("name" => c["name"] || f["name"], "rings" => c.fetch("keep", []).map { |i| f["rings"][i] } + c.fetch("rings", []))
      end
      out + edits.values # features that only exist in this worldview
    end

    def map_table(name, level)
      return pack_data(level).fetch("maps").fetch(name.to_s) unless level == :low

      @tables ||= {}
      @tables[name] ||= load_bundled_json(name)
    end

    def worldview_table(level)
      return pack_data(level).fetch("worldviews") unless level == :low

      @tables ||= {}
      @tables[:worldviews] ||= load_bundled_json(:worldviews).fetch("worldviews")
    end

    def load_bundled_json(name)
      JSON.parse(File.read(File.join(DIR, "#{name}.json"), encoding: "UTF-8"))
    end

    # Kept for callers of the 0.5 API (and the browser bundle, which embeds the data).
    def load_bundled(name)
      raise InvalidStyleError, "Unknown map #{name.inspect}. Bundled: #{BUNDLED.join(', ')}" unless BUNDLED.include?(name)

      build_bundled(name, nil, :low)
    end

    # ------------------------------------------------------------------ optional packs

    def pack_dir
      return ENV["RBPLOT_MAPS_PATH"] if ENV["RBPLOT_MAPS_PATH"] && !ENV["RBPLOT_MAPS_PATH"].empty?

      base = ENV["XDG_DATA_HOME"].to_s.empty? ? File.join(Dir.home, ".local", "share") : ENV["XDG_DATA_HOME"]
      File.join(base, "rbplot", "maps")
    rescue ArgumentError # no home directory
      File.join(Dir.tmpdir, "rbplot-maps")
    end

    def pack_manifest
      @pack_manifest ||= load_bundled_json(:packs)
    end

    def pack_path(level)
      entry = pack_manifest.fetch("packs")[level.to_s] or raise InvalidStyleError, "No map pack named #{level.inspect}"
      File.join(pack_dir, entry["file"])
    end

    def pack_installed?(level)
      File.exist?(pack_path(level))
    end

    def pack_data(level)
      @packs ||= {}
      @packs[level] ||= begin
        path = pack_path(level)
        unless File.exist?(path)
          size = pack_manifest.dig("packs", level.to_s, "bytes").to_i / 1_048_576.0
          raise InvalidStyleError, "detail: :#{level} needs the optional map pack (#{format('%.1f', size)} MB). " \
                                   "Install it once with `rbplot maps install #{level}` or Rbplot::Geo.install_pack(:#{level})."
        end
        data = JSON.parse(File.read(path, encoding: "UTF-8"))
        raise InvalidDataError, "#{path} is not an rbplot map pack" unless data["format"] == "rbplot-mappack/1"

        data
      end
    end

    # Downloads a map pack and checks its SHA-256 against the manifest shipped in the gem.
    # url: overrides the location (a mirror, or a file:// path for air-gapped installs).
    def install_pack(level = :medium, url: nil, io: nil)
      require "digest"
      require "fileutils"
      entry = pack_manifest.fetch("packs")[level.to_s] or raise InvalidStyleError, "No map pack named #{level.inspect}. Packs: #{pack_manifest['packs'].keys.join(', ')}"
      base = url || ENV["RBPLOT_MAPS_URL"] || pack_manifest["base_url"] || DEFAULT_PACK_URL
      src = base.end_with?(".json") ? base : "#{base.chomp('/')}/#{entry['file']}"
      io&.puts("Downloading #{src} (#{format('%.1f', entry['bytes'] / 1_048_576.0)} MB)")
      body = read_url(src)
      digest = Digest::SHA256.hexdigest(body)
      raise InvalidDataError, "Map pack checksum mismatch for #{src} (got #{digest}, expected #{entry['sha256']})" unless digest == entry["sha256"]

      dest = pack_path(level)
      FileUtils.mkdir_p(File.dirname(dest))
      tmp = "#{dest}.#{Process.pid}.tmp"
      File.binwrite(tmp, body)
      File.rename(tmp, dest)
      (@packs ||= {}).delete(level.to_sym)
      @cache.delete_if { |k, _| k[2] == level.to_sym }
      io&.puts("Installed #{dest}")
      dest
    end

    def read_url(src, limit: 5)
      if src.start_with?("file://") || !src.include?("://")
        return File.binread(src.delete_prefix("file://"))
      end

      require "net/http"
      uri = URI(src)
      res = Net::HTTP.get_response(uri)
      if res.is_a?(Net::HTTPRedirection) && limit.positive?
        return read_url(URI.join(src, res["location"]).to_s, limit: limit - 1)
      end
      raise InvalidDataError, "Could not download #{src}: HTTP #{res.code}" unless res.is_a?(Net::HTTPSuccess)

      res.body.b
    end

    # ------------------------------------------------------------------ custom sources

    # Moves Alaska and Hawaii below the lower 48 (like d3's albersUsa).
    def inset_usa(code, rings)
      case code
      when "AK"
        rings.map { |r| r.map { |lon, lat| [-117.0 + ((lon + 360) % 360 - 210) * 0.38, 23.0 + (lat - 60) * 0.38] } }
      when "HI"
        rings.map { |r| r.map { |lon, lat| [-106.0 + (lon + 157) * 1.0, 24.5 + (lat - 20.5)] } }
      else rings
      end
    end

    def load_source(source, key)
      if source.is_a?(String) && source.match?(/\.shp\z/i) && File.exist?(source)
        load_shapefile(source, key)
      else
        load_geojson(source, key)
      end
    end

    # Features from an ESRI shapefile (see Geo::Shapefile).
    def load_shapefile(path, key)
      Shapefile.read(path).map do |rec|
        a = rec.attributes
        name = (key && a[key.to_s]) || a["name"] || a["NAME"] || a["Name"] || a["NAME_1"] || a["ADMIN"]
        keys = ([name] + a.values_at("iso_a3", "ISO_A3", "iso_a2", "ISO_A2", "code", "CODE", "iso_3166_2"))
               .compact.map { |k| k.to_s.downcase }.reject(&:empty?).uniq
        Feature.new(name: name.to_s, keys: keys, rings: rec.polygons.map(&:first))
      end
    end

    # GeoJSON FeatureCollection Hash from a shapefile (all attributes kept as properties).
    def shapefile_to_geojson(path, key: nil)
      features = Shapefile.read(path).map do |rec|
        props = rec.attributes.dup
        props["name"] ||= props[key.to_s] if key
        geometry = if rec.polygons.length == 1
                     { "type" => "Polygon", "coordinates" => rec.polygons.first }
                   else
                     { "type" => "MultiPolygon", "coordinates" => rec.polygons }
                   end
        { "type" => "Feature", "properties" => props, "geometry" => geometry }
      end
      { "type" => "FeatureCollection", "features" => features }
    end

    def load_geojson(source, key)
      data = case source
             when Hash then source
             when String
               begin
                 JSON.parse(!restricted_sources? && File.exist?(source) ? File.read(source, encoding: "UTF-8") : source)
               rescue JSON::ParserError
                 # Never echo the input: it may be the contents of a file.
                 raise InvalidDataError, "map: is not valid GeoJSON"
               end
             else raise InvalidDataError, "map: must be :world, :india, :usa, a registered name, a GeoJSON Hash, JSON string or path, or a .shp path"
             end
      data = deep_stringify(data)
      return pack_features(data, key) if data["format"] == "rbplot-map/1"

      list = data["type"] == "FeatureCollection" ? data["features"] : [data]
      list.filter_map do |f|
        geom = f["geometry"] || next
        polys = case geom["type"]
                when "Polygon" then [geom["coordinates"]]
                when "MultiPolygon" then geom["coordinates"]
                else next
                end
        props = f["properties"] || {}
        name = (key && props[key.to_s]) || props["name"] || props["NAME"] || props["admin"] || f["id"]
        keys = ([name, f["id"]] + props.values_at("iso_a3", "ISO_A3", "iso_a2", "ISO_A2", "code"))
               .compact.map { |k| k.to_s.downcase }.uniq
        Feature.new(name: name.to_s, keys: keys, rings: polys.map { |p| p.first.map { |lon, lat| [lon.to_f, lat.to_f] } })
      end
    rescue NoMethodError, TypeError, ArgumentError, FloatDomainError, RangeError => e
      raise InvalidDataError, "map: GeoJSON is malformed (#{e.class})"
    end

    # A single map in rbplot's own compact format (as written by script/build_map_packs.rb).
    def pack_features(data, key)
      data["features"].map do |f|
        rings = f["rings"].map { |flat| flat.each_slice(2).map { |lon, lat| [lon / 100.0, lat / 100.0] } }
        name = (key && f[key.to_s]) || f["name"]
        keys = [name, f["iso_a3"], f["iso_a2"], f["code"], f["id"]].compact.map { |k| k.to_s.downcase }.uniq
        Feature.new(name: name.to_s, keys: keys, rings: rings)
      end
    end

    def deep_stringify(obj)
      case obj
      when Hash then obj.to_h { |k, v| [k.to_s, deep_stringify(v)] }
      when Array then obj.map { |v| deep_stringify(v) }
      else obj
      end
    end

    # Projects (lon, lat) in degrees to plane coordinates (y up).
    def project(lon, lat, projection)
      case projection
      when :mercator
        phi = lat.clamp(-85.0, 85.0) * Math::PI / 180
        [lon, Math.log(Math.tan(Math::PI / 4 + phi / 2)) * 180 / Math::PI]
      when :equirectangular then [lon, lat]
      else equal_earth(lon, lat)
      end
    end

    # Equal Earth (Šavrič, Patterson, Jenny 2018): equal-area, pleasant shapes.
    A1 = 1.340264
    A2 = -0.081106
    A3 = 0.000893
    A4 = 0.003796
    M = Math.sqrt(3) / 2

    def equal_earth(lon, lat)
      lam = lon * Math::PI / 180
      phi = lat * Math::PI / 180
      th = Math.asin(M * Math.sin(phi))
      t2 = th * th
      t6 = t2 * t2 * t2
      x = 2 * Math.sqrt(3) * lam * Math.cos(th) / (3 * (9 * A4 * t6 * t2 + 7 * A3 * t6 + 3 * A2 * t2 + A1))
      y = th * (A4 * t6 * t2 + A3 * t6 + A2 * t2 + A1)
      [x * 180 / Math::PI, y * 180 / Math::PI]
    end

    def default_projection(map)
      map = map.scrub("\uFFFD") if map.is_a?(String) && !map.valid_encoding?
      bundled_name(map) == :world ? :equal_earth : :mercator
    end
  end

  module Artist
    # Filled regions coloured by value (see Axes#choropleth).
    class ChoroplethSeries < Base
      attr_reader :cmap, :vmin, :vmax, :matched, :unmatched

      def initialize(features, values, projection:, cmap: :viridis, vmin: nil, vmax: nil, missing_color: nil,
                     edgecolor: nil, edgewidth: 0.5, label: nil, zorder: 2, alpha: 1.0, format: :auto, basemap: false)
        super(zorder: zorder, alpha: alpha, label: label)
        @basemap = basemap
        @projection = projection
        @cmap = cmap.to_sym
        @missing_color = missing_color
        @edgecolor = edgecolor
        @edgewidth = edgewidth.to_f
        @format = format
        lookup = values.to_h { |k, v| [k.to_s.downcase, v.nil? ? nil : v.to_f] }
        @features = features.map do |f|
          key = f.keys.find { |k| lookup.key?(k) }
          { name: f.name, value: key ? lookup[key] : nil,
            rings: f.rings.map { |r| r.map { |lon, lat| Geo.project(lon, lat, projection) } } }
        end
        found = @features.filter_map { |f| f[:value] }.select(&:finite?)
        @matched = found.length
        known = features.flat_map(&:keys)
        @unmatched = lookup.keys.reject { |k| known.include?(k) }
        @vmin = (vmin || found.min || 0.0).to_f
        @vmax = (vmax || found.max || 1.0).to_f
      end

      # A basemap (regions drawn under other map layers) has no colour scale.
      def colormapped?
        !@basemap
      end

      def auto_colorbar?
        !@basemap
      end

      def data_bounds
        pts = @features.flat_map { |f| f[:rings].flatten(1) }
        xmin, xmax = Data.finite_minmax(pts.map(&:first))
        ymin, ymax = Data.finite_minmax(pts.map(&:last))
        return nil unless xmin && ymin

        { xmin: xmin, xmax: xmax, ymin: ymin, ymax: ymax }
      end

      def legend_entries
        []
      end

      # Region centroids for tooltips in interactive HTML.
      def interactive_points(transform)
        @features.filter_map do |f|
          ring = f[:rings].max_by(&:length)
          next if ring.nil? || ring.empty?

          cx = ring.sum(&:first) / ring.length
          cy = ring.sum(&:last) / ring.length
          px, py = transform.data_to_px(cx, cy)
          value = f[:value] ? Ticker.format_number(f[:value], style: @format) : "no data"
          [px.round(1), py.round(1), f[:name], value]
        end
      end

      def draw(renderer, transform)
        return unless @visible

        theme_edge = @edgecolor || renderer.figure&.theme&.figure_facecolor || "#ffffff"
        missing = @missing_color || renderer.figure&.theme&.grid_color || "#e4e2dc"
        span = (@vmax - @vmin).abs < 1e-12 ? 1.0 : @vmax - @vmin
        @features.each do |f|
          color = if f[:value]&.finite?
                    # Start the scale a little in, so the lowest value never fades into the background.
                    Color.colormap(@cmap, 0.12 + 0.88 * ((f[:value] - @vmin) / span).clamp(0.0, 1.0))
                  else
                    missing
                  end
          f[:rings].each do |ring|
            pts = ring.map { |x, y| transform.data_to_px(x, y) }
            renderer.draw_polygon(pts, fill: color, stroke: theme_edge, stroke_width: @edgewidth, alpha: @alpha)
          end
        end
      end
    end
  end
end
