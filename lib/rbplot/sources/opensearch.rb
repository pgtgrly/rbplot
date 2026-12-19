# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "uri"

module Rbplot
  module Sources
    # OpenSearch (and Elasticsearch-compatible) aggregations sized to the chart. The cluster
    # does the aggregation; Ruby receives about one bucket per pixel, whether the index holds
    # a thousand documents or a billion.
    #
    #   os = Rbplot::Sources::OpenSearch.new("https://search.internal:9200", api_key: ENV["OS_API_KEY"])
    #   cpu = os.line(index: "metrics-*", time_field: "@timestamp", value_field: "system.cpu.pct",
    #                 from: Time.now - 6 * 3600, to: Time.now, agg: :max, split_by: "host.name")
    #   fig, ax = Rbplot.subplots
    #   ax.plot_source(cpu)                         # a line per host, with its min/max band
    #   ax.datashade(os.points(index: "rides", geo_field: "pickup"))   # density at pixel size
    #
    # Auth: user:/password: (basic), api_key: (sent as "Authorization: ApiKey ..."), or bearer:.
    # TLS certificates are always verified (pass ca_file: for a private CA). Credentials are
    # never included in errors or #inspect, and are refused over plain http to a remote host.
    class OpenSearch
      AGGS = %i[avg max min sum count p50 p90 p95 p99].freeze
      MAX_PIXELS = 10_000
      FIELD_RE = /\A[\p{L}\p{N}_@.\-]{1,255}\z/
      INDEX_RE = /\A[A-Za-z0-9_.\-*,:+]{1,255}\z/
      # Nice bucket widths in milliseconds: 1-2-5 ms, then seconds, minutes, hours, days.
      INTERVALS = ([1, 2, 5, 10, 20, 50, 100, 200, 500] +
                   [1, 2, 5, 10, 15, 30].map { |s| s * 1000 } +
                   [1, 2, 5, 10, 15, 30].map { |m| m * 60_000 } +
                   [1, 2, 3, 6, 12].map { |h| h * 3_600_000 } +
                   [1, 2, 7, 14, 30, 60, 90, 180, 365].map { |d| d * 86_400_000 }).freeze

      attr_reader :url, :max_buckets

      def initialize(url, user: nil, password: nil, api_key: nil, bearer: nil, ca_file: nil,
                     open_timeout: 5, read_timeout: 60, headers: {}, max_buckets: 65_535,
                     max_response_bytes: 64 * 1024 * 1024)
        uri = URI.parse(url.to_s)
        raise InvalidDataError, "OpenSearch url must be http:// or https://" unless %w[http https].include?(uri.scheme) && uri.host

        if uri.userinfo
          user ||= URI.decode_www_form_component(uri.user.to_s)
          password ||= URI.decode_www_form_component(uri.password.to_s)
          uri = URI.parse("#{uri.scheme}://#{uri.host}:#{uri.port}#{uri.path}")
        end
        @uri = uri
        @url = uri.to_s.chomp("/")
        @auth = if api_key then "ApiKey #{api_key}"
                elsif bearer then "Bearer #{bearer}"
                elsif user then "Basic #{["#{user}:#{password}"].pack('m0')}"
                end
        raise InvalidDataError, "credentials must not contain control characters" if @auth&.match?(/[[:cntrl:]]/)
        if @auth && uri.scheme == "http" && !loopback?(uri.host)
          raise SourceError, "Refusing to send OpenSearch credentials over plain http to #{uri.host}; use https"
        end

        @ca_file = ca_file
        @open_timeout = open_timeout
        @read_timeout = read_timeout
        @headers = headers.to_h { |k, v| [k.to_s, v.to_s] }
        @max_buckets = max_buckets.to_i
        @max_response_bytes = max_response_bytes.to_i
        @requests = 0
      end

      # Number of HTTP requests made so far (each chart is a handful, independent of data size).
      attr_reader :requests

      def inspect
        kind = @auth&.split(" ", 2)&.first&.downcase || "none"
        "#<#{self.class.name} #{@url} auth=#{kind}>"
      end
      alias to_s inspect

      # A time series with one bucket per ~pixel: date_histogram over [from, to) with a nice
      # fixed interval (at most `pixels` buckets) and the aggregate per bucket. For avg, max,
      # min and percentiles each bucket also carries min and max (the envelope), so a spike
      # one sample wide still reaches the chart. split_by: a field to draw one line per value
      # (terms aggregation, top `series` values by document count).
      #
      # Returns a Series, or an Array of Series with split_by:.
      def line(index:, time_field:, from:, to:, value_field: nil, pixels: 1000, agg: :avg, query: nil,
               split_by: nil, series: 10, interval: :auto)
        agg = agg.to_sym
        raise InvalidDataError, "agg must be one of #{AGGS.join(', ')}" unless AGGS.include?(agg)
        raise InvalidDataError, "agg #{agg} needs value_field:" if value_field.nil? && agg != :count

        t0 = Sources.epoch_ms(from)
        t1 = Sources.epoch_ms(to)
        raise InvalidDataError, "from must be before to" unless t0 < t1

        pixels = Sources.check_count!("pixels", pixels, MAX_PIXELS)
        step = interval == :auto ? self.class.nice_interval(t1 - t0, pixels) : interval_ms(interval)
        nbuckets = ((t1 - t0).to_f / step).ceil + 1
        series = split_by ? Sources.check_count!("series", series, 100) : 1
        if nbuckets * series > @max_buckets
          raise InvalidDataError, "#{nbuckets} buckets x #{series} series exceeds max_buckets (#{@max_buckets}); " \
                                  "lower pixels: or series:"
        end

        tf = field!(time_field)
        hist = {
          "date_histogram" => {
            "field" => tf, "fixed_interval" => self.class.interval_string(step), "min_doc_count" => 0,
            "extended_bounds" => { "min" => t0, "max" => t1 - 1 }, "format" => "epoch_millis"
          },
          "aggs" => metric_aggs(agg, value_field)
        }.tap { |h| h.delete("aggs") if h["aggs"].empty? }
        aggs = if split_by
                 { "split" => { "terms" => { "field" => field!(split_by), "size" => series,
                                             "order" => { "_count" => "desc" } },
                                "aggs" => { "over_time" => hist } } }
               else
                 { "over_time" => hist }
               end
        body = { "size" => 0, "track_total_hits" => false,
                 "query" => filter_query([range(tf, "gte" => t0, "lt" => t1, "format" => "epoch_millis")], query),
                 "aggs" => aggs }
        res = search(index, body)
        if split_by
          bucket_list(res, "split").map { |b| parse_series(b.dig("over_time", "buckets"), agg, step, b["key_as_string"] || b["key"]) }
        else
          parse_series(res.dig("aggregations", "over_time", "buckets"), agg, step, value_field&.to_s || "count")
        end
      end

      # Document counts on a width x height pixel grid over xlim/ylim (row 0 at the top), the
      # same layout Rbplot::SQL.bin2d returns. Numeric fields use a composite aggregation of two
      # histograms (paged, so it never trips max_buckets); a geo_point field (geo_field:) uses
      # geotile_grid at the zoom where a tile is about a pixel, with x = longitude, y = latitude.
      def density(index:, width:, height:, xlim:, ylim:, x_field: nil, y_field: nil, geo_field: nil, query: nil,
                  page_size: 10_000)
        width = Sources.check_count!("width", width, 4096)
        height = Sources.check_count!("height", height, 4096)
        xlim = Sources.check_limits!("xlim", xlim)
        ylim = Sources.check_limits!("ylim", ylim)
        page_size = Sources.check_count!("page_size", page_size, 65_535)
        counts = Array.new(width * height, 0)
        dx = (xlim[1] - xlim[0]) / width
        dy = (ylim[1] - ylim[0]) / height

        if geo_field
          gf = field!(geo_field)
          zoom = Math.log2(360.0 * width / (xlim[1] - xlim[0])).ceil.clamp(0, 29)
          sources = [{ "tile" => { "geotile_grid" => { "field" => gf, "precision" => zoom } } }]
          filters = [{ "geo_bounding_box" => { gf => { "top_left" => { "lat" => ylim[1], "lon" => xlim[0] },
                                                         "bottom_right" => { "lat" => ylim[0], "lon" => xlim[1] } } } }]
        else
          raise InvalidDataError, "density needs x_field: and y_field: (or geo_field:)" unless x_field && y_field

          xf = field!(x_field)
          yf = field!(y_field)
          sources = [{ "x" => { "histogram" => { "field" => xf, "interval" => dx } } },
                     { "y" => { "histogram" => { "field" => yf, "interval" => dy } } }]
          filters = [range(xf, "gte" => xlim[0], "lt" => xlim[1]), range(yf, "gt" => ylim[0], "lte" => ylim[1])]
        end

        after = nil
        pages = 0
        max_pages = (width * height / page_size) + 2
        loop do
          composite = { "size" => page_size, "sources" => sources }
          composite["after"] = after if after
          body = { "size" => 0, "track_total_hits" => false, "query" => filter_query(filters, query),
                   "aggs" => { "cells" => { "composite" => composite } } }
          agg = search(index, body).dig("aggregations", "cells") || {}
          buckets = agg["buckets"] || []
          buckets.each do |b|
            cx, cy = geo_field ? tile_center(b.dig("key", "tile")) : [b.dig("key", "x").to_f + dx / 2, b.dig("key", "y").to_f + dy / 2]
            i = ((cx - xlim[0]) / dx).floor
            j = ((ylim[1] - cy) / dy).floor
            counts[j * width + i] += b["doc_count"].to_i if i >= 0 && j >= 0 && i < width && j < height
          end
          after = agg["after_key"]
          pages += 1
          break if after.nil? || buckets.length < page_size
          raise SourceError, "composite aggregation did not finish after #{pages} pages" if pages >= max_pages
        end
        Grid.new(counts, width: width, height: height, xlim: xlim, ylim: ylim,
                         x_label: (geo_field ? "Longitude" : x_field.to_s), y_label: (geo_field ? "Latitude" : y_field.to_s))
      end

      # A lazy density source for ax.datashade: bounds come from a stats (or geo_bounds)
      # aggregation, counts from #density at the plot's exact pixel size when it draws.
      def points(index:, x_field: nil, y_field: nil, geo_field: nil, query: nil, xlim: nil, ylim: nil)
        Points.new(self, index: index, x_field: x_field, y_field: y_field, geo_field: geo_field,
                         query: query, xlim: xlim, ylim: ylim)
      end

      # Equal-width histogram of a numeric field; bins: :auto picks the count the way
      # Rbplot::SQL.histogram does. Returns a Histogram (ax.hist(result) draws it).
      def histogram(index:, field:, bins: :auto, range: nil, query: nil)
        f = field!(field)
        lo, hi, n = range ? [*Sources.check_limits!("range", range), nil] : field_stats(index, f, query)
        raise InvalidDataError, "Histogram requires at least one value in #{field}" if lo.nil?

        if (hi - lo).abs < 1e-12
          lo -= 0.5
          hi += 0.5
        end
        n ||= count(index, filter_query([range(f, "gte" => lo, "lte" => hi)], query)) if bins == :auto
        nbins = bins == :auto ? Sources.auto_bins(n) : Sources.check_count!("bins", bins, 1000)
        width = (hi - lo) / nbins.to_f
        body = { "size" => 0, "track_total_hits" => false,
                 "query" => filter_query([range(f, "gte" => lo, "lte" => hi)], query),
                 "aggs" => { "bins" => { "histogram" => { "field" => f, "interval" => width, "offset" => lo,
                                                          "min_doc_count" => 0,
                                                          "extended_bounds" => { "min" => lo, "max" => hi } } } } }
        counts = Array.new(nbins, 0)
        bucket_list(search(index, body), "bins").each do |b|
          i = ((b["key"].to_f - lo) / width).round.clamp(0, nbins - 1)
          counts[i] += b["doc_count"].to_i
        end
        Histogram.new(edges: (0..nbins).map { |i| i == nbins ? hi : lo + i * width }, counts: counts, total: counts.sum)
      end

      # Top values of a field by document count, or by agg of value_field (e.g. bytes per host).
      def terms(index:, field:, size: 10, value_field: nil, agg: :sum, query: nil)
        size = Sources.check_count!("size", size, 1000)
        terms = { "field" => field!(field), "size" => size }
        sub = {}
        if value_field
          agg = agg.to_sym
          raise InvalidDataError, "agg must be sum, avg, max or min" unless %i[sum avg max min].include?(agg)

          sub = { "value" => { agg.to_s => { "field" => field!(value_field) } } }
          terms["order"] = { "value" => "desc" }
        end
        body = { "size" => 0, "track_total_hits" => false, "query" => filter_query([], query),
                 "aggs" => { "top" => { "terms" => terms }.merge(sub.empty? ? {} : { "aggs" => sub }) } }
        res = search(index, body)
        buckets = bucket_list(res, "top")
        Bars.new(labels: buckets.map { |b| (b["key_as_string"] || b["key"]).to_s },
                 values: buckets.map { |b| value_field ? b.dig("value", "value").to_f : b["doc_count"].to_i },
                 other: res.dig("aggregations", "top", "sum_other_doc_count").to_i)
      end

      # Number of matching documents (a _count request).
      def count(index, query = nil)
        post("#{index_path(index)}/_count", { "query" => filter_query([], query) })["count"].to_i
      end

      # POST <index>/_search with a body you built (a Hash; it is sent as JSON).
      def search(index, body)
        raise InvalidDataError, "search body must be a Hash" unless body.is_a?(Hash)

        post("#{index_path(index)}/_search", body)
      end

      # Smallest nice interval (ms) that keeps the span within `pixels` buckets.
      def self.nice_interval(span_ms, pixels)
        raw = span_ms.to_f / pixels
        INTERVALS.find { |ms| ms >= raw } || ((raw / 86_400_000).ceil * 86_400_000)
      end

      def self.interval_string(ms)
        [[86_400_000, "d"], [3_600_000, "h"], [60_000, "m"], [1000, "s"]].each do |unit, suffix|
          return "#{ms / unit}#{suffix}" if (ms % unit).zero?
        end
        "#{ms}ms"
      end

      # Lazy density source (see OpenSearch#points).
      class Points
        def initialize(client, index:, x_field:, y_field:, geo_field:, query:, xlim:, ylim:)
          raise InvalidDataError, "points needs x_field: and y_field: (or geo_field:)" unless geo_field || (x_field && y_field)

          @client = client
          @args = { index: index, x_field: x_field, y_field: y_field, geo_field: geo_field, query: query }.compact
          @xlim = xlim && Sources.check_limits!("xlim", xlim)
          @ylim = ylim && Sources.check_limits!("ylim", ylim)
        end

        def x_label
          @args[:geo_field] ? "Longitude" : @args[:x_field].to_s
        end

        def y_label
          @args[:geo_field] ? "Latitude" : @args[:y_field].to_s
        end

        def datashade_bounds
          unless @xlim && @ylim
            b = @client.send(:bounds, @args)
            return nil unless b

            @xlim ||= b[0]
            @ylim ||= b[1]
          end
          { xmin: @xlim[0], xmax: @xlim[1], ymin: @ylim[0], ymax: @ylim[1] }
        end

        def datashade_counts(xlim:, ylim:, width:, height:)
          @client.density(**@args, xlim: xlim, ylim: ylim, width: width, height: height).counts
        end
      end

      private

      def loopback?(host)
        %w[localhost 127.0.0.1 ::1 [::1]].include?(host.to_s.downcase)
      end

      def field!(name)
        s = name.to_s
        raise InvalidDataError, "invalid field name #{s[0, 80].inspect}" unless s.match?(FIELD_RE)

        s
      end

      def index_path(index)
        list = Array(index).map(&:to_s)
        list.each do |s|
          ok = s.match?(INDEX_RE) && !s.match?(/\A\.+\z/) && (!s.start_with?("_") || s == "_all")
          raise InvalidDataError, "invalid index name #{s[0, 80].inspect}" unless ok
        end
        raise InvalidDataError, "index: is required" if list.empty?
        "/#{list.join(',')}"
      end

      def interval_ms(value)
        return value.to_i if value.is_a?(Integer) && value.positive?

        m = value.to_s.match(/\A(\d+)(ms|s|m|h|d)\z/) or raise InvalidDataError, "interval must look like 30s, 5m, 1h or 1d"
        m[1].to_i * { "ms" => 1, "s" => 1000, "m" => 60_000, "h" => 3_600_000, "d" => 86_400_000 }.fetch(m[2])
      end

      def range(field, bounds)
        { "range" => { field => bounds } }
      end

      # The caller's query (a Query DSL Hash, or a query_string String such as "status:500")
      # goes in a bool filter next to ours; it is sent as JSON, never spliced into text.
      def filter_query(filters, query)
        filters = filters.dup
        case query
        when nil then nil
        when Hash then filters << query
        when String then filters << { "query_string" => { "query" => query } }
        else raise InvalidDataError, "query must be a Query DSL Hash or a query_string String"
        end
        filters.empty? ? { "match_all" => {} } : { "bool" => { "filter" => filters } }
      end

      def metric_aggs(agg, value_field)
        return {} if agg == :count

        f = field!(value_field)
        value = case agg
                when :avg, :max, :min, :sum then { agg.to_s => { "field" => f } }
                else { "percentiles" => { "field" => f, "percents" => [agg.to_s.delete_prefix("p").to_f] } }
                end
        aggs = { "value" => value }
        return aggs if agg == :sum

        aggs.merge("low" => { "min" => { "field" => f } }, "high" => { "max" => { "field" => f } })
      end

      def parse_series(buckets, agg, step, label)
        buckets ||= []
        x = []
        y = []
        count = []
        low = agg == :count || agg == :sum ? nil : []
        high = low && []
        buckets.each do |b|
          x << Sources.time_at_ms(b["key"])
          n = b["doc_count"].to_i
          count << n
          y << case agg
               when :count then n.to_f
               when :sum then b.dig("value", "value").to_f
               else number(agg.to_s.start_with?("p") ? b.dig("value", "values")&.values&.first : b.dig("value", "value"))
               end
          next unless low

          low << number(b.dig("low", "value"))
          high << number(b.dig("high", "value"))
        end
        Series.new(label: label.to_s, x: x, y: y, low: low, high: high, count: count, interval: step)
      end

      def number(v)
        v.nil? ? Float::NAN : v.to_f
      end

      def bucket_list(res, name)
        res.dig("aggregations", name, "buckets") || []
      end

      def tile_center(key)
        z, x, y = key.to_s.split("/").map(&:to_i)
        n = 2.0**z
        lon = (x + 0.5) / n * 360.0 - 180.0
        lat = Math.atan(Math.sinh(Math::PI * (1 - 2 * (y + 0.5) / n))) * 180.0 / Math::PI
        [lon, lat]
      end

      def field_stats(index, field, query)
        body = { "size" => 0, "track_total_hits" => false, "query" => filter_query([], query),
                 "aggs" => { "s" => { "stats" => { "field" => field } } } }
        s = search(index, body).dig("aggregations", "s") || {}
        return [nil, nil, 0] if s["count"].to_i.zero? || s["min"].nil?

        [s["min"].to_f, s["max"].to_f, s["count"].to_i]
      end

      def bounds(args)
        if args[:geo_field]
          gf = field!(args[:geo_field])
          body = { "size" => 0, "track_total_hits" => false, "query" => filter_query([], args[:query]),
                   "aggs" => { "b" => { "geo_bounds" => { "field" => gf } } } }
          b = search(args[:index], body).dig("aggregations", "b", "bounds") or return nil
          [[b.dig("top_left", "lon").to_f, b.dig("bottom_right", "lon").to_f],
           [b.dig("bottom_right", "lat").to_f, b.dig("top_left", "lat").to_f]]
        else
          x = field_stats(args[:index], field!(args[:x_field]), args[:query])
          y = field_stats(args[:index], field!(args[:y_field]), args[:query])
          return nil if x[0].nil? || y[0].nil?

          [pad(x[0], x[1]), pad(y[0], y[1])]
        end
      end

      # The max value sits on the upper edge; widen by a hair so it lands in the last pixel.
      def pad(lo, hi)
        hi == lo ? [lo - 0.5, hi + 0.5] : [lo, hi + (hi - lo) * 1e-9]
      end

      def post(path, body)
        uri = @uri.dup
        uri.path = "#{@uri.path.chomp('/')}#{path}"
        req = Net::HTTP::Post.new(uri)
        req["Content-Type"] = "application/json"
        req["Accept"] = "application/json"
        @headers.each { |k, v| req[k] = v }
        req["Authorization"] = @auth if @auth
        req.body = JSON.generate(body)

        http = Net::HTTP.new(uri.host, uri.port)
        http.open_timeout = @open_timeout
        http.read_timeout = @read_timeout
        http.write_timeout = @read_timeout if http.respond_to?(:write_timeout=)
        if uri.scheme == "https"
          http.use_ssl = true
          http.verify_mode = OpenSSL::SSL::VERIFY_PEER
          http.ca_file = @ca_file if @ca_file
        end
        @requests += 1
        text = +""
        res = begin
          http.start do |h|
            h.request(req) do |r|
              r.read_body do |chunk|
                text << chunk
                raise SourceError, "OpenSearch response over #{@max_response_bytes} bytes" if text.bytesize > @max_response_bytes
              end
            end
          end
        rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout => e
          raise SourceError, "OpenSearch at #{@url} timed out (#{e.class.name.split('::').last})"
        rescue OpenSSL::SSL::SSLError => e
          raise SourceError, "TLS error talking to #{@url}: #{e.message} (pass ca_file: for a private CA)"
        rescue SystemCallError, IOError, SocketError => e
          raise SourceError, "Cannot reach OpenSearch at #{@url}: #{e.message}"
        end
        data = begin
          JSON.parse(text.force_encoding(Encoding::UTF_8))
        rescue JSON::ParserError
          nil
        end
        unless res.is_a?(Net::HTTPSuccess) && data.is_a?(Hash)
          raise SourceError, "OpenSearch #{res.code} on #{path}: #{error_reason(data) || text[0, 200]}"
        end

        data
      end

      def error_reason(data)
        return nil unless data.is_a?(Hash)

        err = data["error"]
        return err.to_s[0, 300] unless err.is_a?(Hash)

        root = (err["root_cause"] || []).first || err
        [root["type"], root["reason"]].compact.join(": ")[0, 300]
      end
    end
  end
end
