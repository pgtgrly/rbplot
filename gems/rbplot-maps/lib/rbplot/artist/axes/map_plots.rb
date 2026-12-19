# frozen_string_literal: true

require_relative "../map_layers"

module Rbplot
  class Axes
    # Map plotting (the rbplot-maps gem): choropleths, points at longitude/latitude, hexbin
    # and dot-density maps, cartograms and slippy-map tiles. Layers on the same axes share
    # one projection.
    module MapPlots
      # Choropleth map: regions coloured by value.
      #   ax.choropleth({ "India" => 3.2, "BRA" => 2.1, "us" => 1.4 })          # world, by name or ISO code
      #   ax.choropleth({ "Kerala" => 96, "Bihar" => 70 }, map: :india)
      #   ax.choropleth(values, map: "districts.geojson", key: "district")   # or a .shp path
      #   ax.choropleth(values, map: :india, worldview: :ind)    # India's official boundaries
      #   ax.choropleth(values, detail: :medium)                 # after `rbplot maps install medium`
      def choropleth(values, map: :world, key: nil, projection: :auto, cmap: :viridis, vmin: nil, vmax: nil,
                     missing_color: nil, edgecolor: nil, edgewidth: 0.5, colorbar: true, colorbar_label: nil,
                     format: :auto, label: nil, zorder: 2, worldview: nil, detail: nil)
        proj = projection == :auto ? Geo.default_projection(map) : projection.to_sym
        raise InvalidStyleError, "projection must be one of #{Geo::PROJECTIONS.join(', ')}" unless Geo::PROJECTIONS.include?(proj)

        feats = Geo.features(map, key: key, worldview: worldview, detail: detail)
        artist = Artist::ChoroplethSeries.new(
          feats, values.is_a?(Hash) ? values : Data.to_rows(values).to_h { |r| [r.values[0], r.values[1]] },
          projection: proj, cmap: cmap, vmin: vmin, vmax: vmax, missing_color: missing_color,
          edgecolor: edgecolor, edgewidth: edgewidth, label: label, zorder: zorder, format: format
        )
        @geo_projection = proj
        map_axes!
        @colorbar_config = colorbar ? { visible: true, label: colorbar_label, cmap: artist.cmap, vmin: artist.vmin, vmax: artist.vmax } : { visible: false }
        @series << artist
        artist
      end

      # Points at longitude/latitude, projected to match a choropleth on the same axes
      # (or drawn on their own with a light world basemap when basemap: true).
      def geo_scatter(lons, lats, projection: nil, basemap: false, worldview: nil, detail: nil, **scatter_opts)
        proj = (projection || @geo_projection || :equal_earth).to_sym
        if basemap && @geo_projection.nil?
          choropleth({}, map: basemap == true ? :world : basemap, projection: proj, colorbar: false,
                         missing_color: theme.grid_color, worldview: worldview, detail: detail)
        end
        pts = Data.to_array(lons).zip(Data.to_array(lats)).map { |lon, lat| Geo.project(lon.to_f, lat.to_f, proj) }
        @geo_projection ||= proj
        map_axes!
        scatter(pts.map(&:first), pts.map(&:last), **scatter_opts)
      end

      # Points binned into hexagons on a map.
      #   ax.geo_hexbin(lons, lats)                            # counts, world basemap
      #   ax.geo_hexbin(lons, lats, c: sales, map: :india)     # mean of c per hexagon
      def geo_hexbin(lons, lats, c: nil, gridsize: 40, map: :world, basemap: true, projection: :auto,
                     cmap: :viridis, mincnt: 1, colorbar: true, colorbar_label: nil, worldview: nil, detail: nil,
                     alpha: 0.9)
        proj = map_projection(projection, map)
        draw_basemap(map, proj, worldview, detail) if basemap
        xs, ys = project_points(lons, lats, proj)
        artist = hexbin(xs, ys, c: c, gridsize: gridsize, cmap: cmap, mincnt: mincnt, colorbar: colorbar,
                                colorbar_label: colorbar_label, alpha: alpha, zorder: 3, regular: true)
        map_axes!
        artist
      end

      # One dot per `per` units, scattered at random inside each region (seeded, so the same
      # data draws the same map).
      #   ax.dot_density({ "Maharashtra" => 112_000_000, ... }, map: :india, per: 1_000_000)
      #   ax.dot_density({ "Texas" => { "Urban" => 25e6, "Rural" => 4e6 } }, map: :usa, per: 250_000)
      def dot_density(values, map: :world, per: :auto, key: nil, projection: :auto, colors: nil, size: 2.2,
                      seed: 7, worldview: nil, detail: nil, alpha: 0.75, legend: true)
        proj = map_projection(projection, map)
        feats = Geo.features(map, key: key, worldview: worldview, detail: detail)
        draw_basemap(map, proj, worldview, detail, features: feats)
        rows = values.to_h { |k, v| [k.to_s.downcase, v.is_a?(Hash) ? v.transform_keys(&:to_s) : { nil => v }] }
        cats = rows.values.flat_map(&:keys).uniq
        total = rows.values.sum { |h| h.values.sum(&:to_f) }
        unit = per == :auto ? dot_unit(total) : per.to_f
        raise InvalidDataError, "per: must be positive" unless unit.positive?

        rng = Random.new(seed)
        points = Hash.new { |h, k| h[k] = [] }
        feats.each do |f|
          row = f.keys.lazy.map { |k| rows[k] }.find(&:itself)
          next unless row

          rings = f.rings.map { |r| r.map { |lon, lat| Geo.project(lon, lat, proj) } }
          row.each do |cat, v|
            n = (v.to_f / unit).round
            points[cat].concat(Geo.random_points(rings, n, rng)) if n.positive?
          end
        end
        unit_text = Ticker.format_number(unit, style: :compact)
        artists = cats.each_with_index.map do |cat, i|
          pts = points[cat]
          next if pts.empty?

          color = colors.is_a?(Hash) ? colors[cat] : (colors || theme.color_at(i))
          name = cat ? "#{cat} (1 dot = #{unit_text})" : "1 dot = #{unit_text}"
          scatter(pts.map(&:first), pts.map(&:last), s: size, color: color, alpha: alpha, label: legend ? name : nil,
                                                     edgecolor: "none", zorder: 3)
        end.compact
        map_axes!
        legend(loc: :lower_left) if legend && !artists.empty?
        artists
      end

      # Regions resized by value.
      #   ax.cartogram(population, map: :world)                          # Dorling: packed circles
      #   ax.cartogram(population, map: :india, kind: :noncontiguous)    # each state shrunk in place
      #   ax.cartogram(gdp, color: growth, cmap: :rdbu)                  # size by one value, colour by another
      def cartogram(values, map: :world, kind: :dorling, color: nil, key: nil, projection: :auto, cmap: :viridis,
                    colorbar: true, colorbar_label: nil, labels: true, format: :auto, fill: 0.55, worldview: nil,
                    detail: nil)
        proj = map_projection(projection, map, prefer_equal_area: true)
        feats = Geo.features(map, key: key, worldview: worldview, detail: detail)
        artist = Artist::CartogramSeries.new(
          feats, values.is_a?(Hash) ? values : Data.to_rows(values).to_h { |r| [r.values[0], r.values[1]] },
          projection: proj, kind: kind, color_values: color, cmap: cmap, labels: labels, format: format, fill: fill
        )
        @geo_projection = proj
        map_axes!
        if colorbar
          @colorbar_config = { visible: true, label: colorbar_label, cmap: artist.cmap, vmin: artist.vmin, vmax: artist.vmax }
        end
        @series << artist
        artist
      end

      # Slippy-map tiles under the map, in web mercator (switches the axes to :mercator).
      #   ax.tiles                                   # OpenStreetMap
      #   ax.tiles(:carto_light)
      #   ax.tiles("https://tiles.example.com/{z}/{x}/{y}.png", attribution: "© Example")
      # Tiles show in SVG and in the HTML/WebGL widgets (to_webgl_html re-tiles as you zoom);
      # PNG and PDF leave them out. Follow the tile provider's usage policy, and allow its
      # host in img-src if your page sets a Content-Security-Policy.
      def tiles(source = :osm, attribution: nil, maxzoom: nil, subdomains: nil, opacity: 1.0)
        if @geo_projection && @geo_projection != :mercator
          raise InvalidStyleError, "map tiles need projection: :mercator (this map uses :#{@geo_projection}); add tiles first or pass projection: :mercator"
        end

        preset = source.is_a?(Symbol) ? Geo::TILE_PROVIDERS.fetch(source) { raise InvalidStyleError, "unknown tile provider :#{source}; use #{Geo::TILE_PROVIDERS.keys.join(', ')} or a URL template" } : {}
        url = preset[:url] || source.to_s
        unless url.match?(%r{\Ahttps?://[^\s"'<>]+\z}) && url.include?("{z}") && url.include?("{x}") && url.include?("{y}")
          raise InvalidStyleError, "tile URL must be an http(s) template with {z}, {x} and {y}"
        end

        layer = Artist::TileLayer.new(url, attribution: attribution || preset[:attribution].to_s,
                                           maxzoom: maxzoom || preset[:maxzoom] || 19,
                                           subdomains: subdomains || preset[:subdomains], opacity: opacity)
        @geo_projection = :mercator
        map_axes!
        @series << layer
        layer
      end

      private

      def map_projection(projection, map, prefer_equal_area: false)
        return @geo_projection if @geo_projection && projection == :auto
        return projection.to_sym unless projection == :auto

        prefer_equal_area && Geo.bundled_name(map) == :world ? :equal_earth : Geo.default_projection(map)
      end

      def project_points(lons, lats, proj)
        pts = Data.to_array(lons).zip(Data.to_array(lats)).map { |lon, lat| Geo.project(lon.to_f, lat.to_f, proj) }
        @geo_projection ||= proj
        [pts.map(&:first), pts.map(&:last)]
      end

      def draw_basemap(map, proj, worldview, detail, features: nil)
        return if @series.any? { |s| s.is_a?(Artist::ChoroplethSeries) }

        feats = features || Geo.features(map, worldview: worldview, detail: detail)
        artist = Artist::ChoroplethSeries.new(feats, {}, projection: proj, missing_color: theme.grid_color,
                                                         edgecolor: theme.figure_facecolor, edgewidth: 0.6, zorder: 1,
                                                         basemap: true)
        @geo_projection = proj
        @series << artist
      end

      # A round number of units per dot giving roughly 2,500 dots.
      def dot_unit(total)
        return 1.0 if total <= 0

        raw = total / 2500.0
        mag = 10**Math.log10(raw).floor
        [1, 2, 5, 10].map { |m| m * mag }.find { |v| v >= raw }.to_f
      end
    end
  end
end
