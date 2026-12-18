# frozen_string_literal: true

require "json"
require_relative "artist/base"

module Rbplot
  # Map data and projections for choropleths and geographic scatter plots.
  #
  # Bundled boundaries (Natural Earth, public domain, simplified):
  #   :world  - 177 countries (keys: name, ISO A3, ISO A2)
  #   :india  - 36 states and union territories (keys: name, ISO 3166-2)
  #   :usa    - 51 states incl. DC (keys: name, postal code); Alaska and Hawaii are inset
  # Disputed borders follow Natural Earth's default worldview. For an official map, pass
  # your own GeoJSON (Hash, JSON string or file path) with `key:` naming the property.
  module Geo
    DIR = File.expand_path("geo", __dir__)
    BUNDLED = %i[world india usa].freeze
    PROJECTIONS = %i[equal_earth mercator equirectangular].freeze

    Feature = Struct.new(:name, :keys, :rings, keyword_init: true)

    @cache = {}

    module_function

    # Returns an Array of Feature (rings are [[lon, lat], ...] outer rings).
    def features(map, key: nil)
      return @cache[map] if map.is_a?(Symbol) && @cache[map]

      feats = if map.is_a?(Symbol) || (map.is_a?(String) && BUNDLED.include?(map.to_sym) && !File.exist?(map))
                load_bundled(map.to_sym)
              else
                load_geojson(map, key)
              end
      @cache[map] = feats if map.is_a?(Symbol)
      feats
    end

    def load_bundled(name)
      raise InvalidStyleError, "Unknown map #{name.inspect}. Bundled: #{BUNDLED.join(', ')}" unless BUNDLED.include?(name)

      data = JSON.parse(File.read(File.join(DIR, "#{name}.json"), encoding: "UTF-8"))
      data["features"].map do |f|
        rings = f["rings"].map { |flat| flat.each_slice(2).map { |lon, lat| [lon / 100.0, lat / 100.0] } }
        rings = inset_usa(f["code"], rings) if name == :usa
        keys = [f["name"], f["iso_a3"], f["iso_a2"], f["code"]].compact.map { |k| k.to_s.downcase }
        Feature.new(name: f["name"], keys: keys, rings: rings)
      end
    end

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

    def load_geojson(source, key)
      data = case source
             when Hash then source
             when String then JSON.parse(File.exist?(source) ? File.read(source, encoding: "UTF-8") : source)
             else raise InvalidDataError, "map: must be :world, :india, :usa, a GeoJSON Hash, JSON string or path"
             end
      data = deep_stringify(data)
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
      map == :world ? :equal_earth : :mercator
    end
  end

  module Artist
    # Filled regions coloured by value (see Axes#choropleth).
    class ChoroplethSeries < Base
      attr_reader :cmap, :vmin, :vmax, :matched, :unmatched

      def initialize(features, values, projection:, cmap: :viridis, vmin: nil, vmax: nil, missing_color: nil,
                     edgecolor: nil, edgewidth: 0.5, label: nil, zorder: 2, alpha: 1.0, format: :auto)
        super(zorder: zorder, alpha: alpha, label: label)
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

      def colormapped?
        true
      end

      def auto_colorbar?
        true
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
          next unless ring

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
