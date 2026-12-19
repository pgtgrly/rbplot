# frozen_string_literal: true

require_relative "test_helper"
require "socket"
require "json"

# Rbplot::Sources::OpenSearch against a local stub of the REST API (no network).
class TestSourcesOpenSearch < Minitest::Test
  OS = Rbplot::Sources::OpenSearch
  DAY0 = Time.utc(2026, 3, 1)

  # Serves each request with the block's [status, body Hash] and records path, headers and body.
  def with_stub(handler)
    server = TCPServer.new("127.0.0.1", 0)
    requests = []
    thread = Thread.new do
      loop do
        sock = server.accept
        head = +""
        while (line = sock.gets)
          head << line
          break if line == "\r\n"
        end
        len = head[/content-length: *(\d+)/i, 1].to_i
        body = len.positive? ? JSON.parse(sock.read(len)) : nil
        req = { line: head.lines.first.strip, path: head.lines.first.split[1], head: head, body: body }
        requests << req
        status, reply = handler.call(req)
        text = reply.is_a?(String) ? reply : JSON.generate(reply)
        sock.write("HTTP/1.1 #{status} X\r\ncontent-type: application/json\r\ncontent-length: #{text.bytesize}\r\n" \
                   "connection: close\r\n\r\n#{text}")
        sock.close
      end
    end
    yield "http://127.0.0.1:#{server.addr[1]}", requests
  ensure
    thread&.kill
    server&.close
  end

  # A date_histogram reply built from the request: every bucket holds docs_per_bucket documents,
  # with the value 50 except a one-document spike of 900 in bucket `spike`.
  def histogram_reply(body, docs_per_bucket: 10, spike: 7, gaps: [])
    hist = body.dig("aggs", "over_time") || body.dig("aggs", "split", "aggs", "over_time")
    dh = hist["date_histogram"]
    step = OS.allocate.send(:interval_ms, dh["fixed_interval"])
    lo = dh.dig("extended_bounds", "min")
    hi = dh.dig("extended_bounds", "max")
    first = (lo / step) * step
    buckets = []
    key = first
    i = 0
    while key <= hi
      n = gaps.include?(i) ? 0 : docs_per_bucket
      b = { "key" => key, "key_as_string" => key.to_s, "doc_count" => n }
      if hist["aggs"]
        avg = n.zero? ? nil : (i == spike ? 50 + 850.0 / n : 50.0)
        if hist.dig("aggs", "value", "percentiles")
          b["value"] = { "values" => { "95.0" => n.zero? ? nil : 70.0 } }
        else
          b["value"] = { "value" => hist.dig("aggs", "value", "sum") ? 50.0 * n : avg }
        end
        b["low"] = { "value" => n.zero? ? nil : 50.0 } if hist.dig("aggs", "low")
        b["high"] = { "value" => n.zero? ? nil : (i == spike ? 900.0 : 50.0) } if hist.dig("aggs", "high")
      end
      buckets << b
      key += step
      i += 1
    end
    { "took" => 3, "aggregations" => { "over_time" => { "buckets" => buckets } } }
  end

  def test_line_request_interval_envelope_and_auth_header
    with_stub(->(req) { [200, histogram_reply(req[:body])] }) do |url, reqs|
      os = OS.new(url, api_key: "s3cr3t-key")
      s = os.line(index: "metrics-*", time_field: "@timestamp", value_field: "cpu.pct",
                  from: DAY0, to: DAY0 + 86_400, pixels: 1000, query: { "term" => { "host" => "db-1" } })
      req = reqs.first
      assert_equal "POST /metrics-*/_search HTTP/1.1", req[:line]
      assert_match(/^Authorization: ApiKey s3cr3t-key\r$/i, req[:head])
      body = req[:body]
      assert_equal 0, body["size"]
      dh = body.dig("aggs", "over_time", "date_histogram")
      # 86,400 s over 1000 pixels = 86.4 s raw; the next nice interval is 2 minutes.
      assert_equal "2m", dh["fixed_interval"]
      assert_equal 0, dh["min_doc_count"]
      t0 = DAY0.to_i * 1000
      assert_equal({ "min" => t0, "max" => t0 + 86_400_000 - 1 }, dh["extended_bounds"].slice("min", "max"))
      assert_equal({ "avg" => { "field" => "cpu.pct" } }, body.dig("aggs", "over_time", "aggs", "value"))
      assert_equal({ "min" => { "field" => "cpu.pct" } }, body.dig("aggs", "over_time", "aggs", "low"))
      assert_equal({ "max" => { "field" => "cpu.pct" } }, body.dig("aggs", "over_time", "aggs", "high"))
      filters = body.dig("query", "bool", "filter")
      assert_equal({ "gte" => t0, "lt" => t0 + 86_400_000, "format" => "epoch_millis" }, filters[0].dig("range", "@timestamp"))
      assert_equal({ "term" => { "host" => "db-1" } }, filters[1])

      assert_equal 720, s.length
      assert_operator s.length, :<=, 1000
      assert_equal DAY0, s.x.first
      assert_equal 120_000, s.interval
      assert s.envelope?
      # The spike moves the average a little but the envelope keeps its full height.
      assert_in_delta 135.0, s.y[7], 1e-9
      assert_equal 900.0, s.high[7]
      assert_equal 7200, s.rows

      fig, ax = Rbplot.subplots
      ax.plot_source(s)
      assert_equal 2, ax.series.length
      assert_kind_of Rbplot::Artist::AreaSeries, ax.series.last
      assert_valid_svg(fig.to_svg)
    end
  end

  def test_empty_buckets_are_gaps_and_counts_are_zero
    with_stub(->(req) { [200, histogram_reply(req[:body], gaps: [3])] }) do |url, _|
      os = OS.new(url)
      s = os.line(index: "logs", time_field: "ts", value_field: "ms", from: DAY0, to: DAY0 + 3600, pixels: 60)
      assert_equal 60, s.length
      assert s.y[3].nan?
      c = os.line(index: "logs", time_field: "ts", from: DAY0, to: DAY0 + 3600, pixels: 60, agg: :count)
      assert_equal 0.0, c.y[3]
      assert_equal 10.0, c.y[4]
      refute c.envelope?
    end
  end

  def test_count_sum_and_percentile_aggregations
    with_stub(->(req) { [200, histogram_reply(req[:body])] }) do |url, reqs|
      os = OS.new(url)
      os.line(index: "logs", time_field: "ts", from: DAY0, to: DAY0 + 600, pixels: 100, agg: :count)
      refute reqs.last[:body].dig("aggs", "over_time").key?("aggs"), "count needs no sub-aggregation"
      sum = os.line(index: "logs", time_field: "ts", value_field: "bytes", from: DAY0, to: DAY0 + 600, pixels: 100, agg: :sum)
      assert_equal ["value"], reqs.last[:body].dig("aggs", "over_time", "aggs").keys
      refute sum.envelope?
      assert_equal 500.0, sum.y.first
      p95 = os.line(index: "logs", time_field: "ts", value_field: "latency_ms", from: DAY0, to: DAY0 + 600,
                    pixels: 100, agg: :p95, query: "status:>=500 AND service:checkout")
      assert_equal({ "percentiles" => { "field" => "latency_ms", "percents" => [95.0] } },
                   reqs.last[:body].dig("aggs", "over_time", "aggs", "value"))
      assert_equal({ "query_string" => { "query" => "status:>=500 AND service:checkout" } },
                   reqs.last[:body].dig("query", "bool", "filter", 1))
      assert_equal 70.0, p95.y.first
      assert_equal "10s", reqs.last[:body].dig("aggs", "over_time", "date_histogram", "fixed_interval")
    end
  end

  def test_split_by_returns_one_series_per_term
    reply = lambda do |req|
      inner = histogram_reply(req[:body])["aggregations"]["over_time"]
      [200, { "aggregations" => { "split" => { "buckets" => [
        { "key" => "eu-west-1", "doc_count" => 100, "over_time" => inner },
        { "key" => "ap-south-1", "doc_count" => 80, "over_time" => inner }
      ] } } }]
    end
    with_stub(reply) do |url, reqs|
      os = OS.new(url)
      list = os.line(index: "metrics", time_field: "t", value_field: "rps", from: DAY0, to: DAY0 + 3600,
                     pixels: 300, agg: :max, split_by: "cloud.region", series: 5)
      terms = reqs.last[:body].dig("aggs", "split", "terms")
      assert_equal({ "field" => "cloud.region", "size" => 5, "order" => { "_count" => "desc" } }, terms)
      assert_equal({ "max" => { "field" => "rps" } }, reqs.last[:body].dig("aggs", "split", "aggs", "over_time", "aggs", "value"))
      assert_equal %w[eu-west-1 ap-south-1], list.map(&:label)
      fig, ax = Rbplot.subplots
      ax.plot_source(list, envelope: false)
      assert_equal 2, ax.series.length
      assert_includes fig.to_svg, "eu-west-1"
    end
  end

  def test_bucket_budget_and_interval_ladder
    assert_equal 1000, OS.nice_interval(1000 * 1000, 1000)
    assert_equal 5000, OS.nice_interval(3_000_000, 1000)
    assert_equal 86_400_000, OS.nice_interval(30 * 86_400_000, 30)
    assert_equal 1100 * 86_400_000, OS.nice_interval(1100 * 86_400_000 * 100, 100) # beyond the ladder: whole days
    assert_equal "90s", OS.interval_string(90_000)
    assert_equal "250ms", OS.interval_string(250)
    os = OS.new("http://127.0.0.1:1")
    err = assert_raises(Rbplot::InvalidDataError) do
      os.line(index: "m", time_field: "t", value_field: "v", from: DAY0, to: DAY0 + 86_400, pixels: 10_000,
              split_by: "host", series: 50)
    end
    assert_match(/max_buckets/, err.message)
    assert_raises(Rbplot::InvalidDataError) { os.line(index: "m", time_field: "t", value_field: "v", from: DAY0, to: DAY0 + 1, pixels: 10_001) }
    assert_raises(Rbplot::InvalidDataError) { os.line(index: "m", time_field: "t", from: DAY0, to: DAY0 + 1) }
    assert_raises(Rbplot::InvalidDataError) { os.line(index: "m", time_field: "t", from: DAY0 + 1, to: DAY0, agg: :count) }
  end

  def test_rendering_cost_depends_on_pixels_not_documents
    results = [1, 1_000_000].map do |per_bucket|
      with_stub(->(req) { [200, histogram_reply(req[:body], docs_per_bucket: per_bucket)] }) do |url, reqs|
        os = OS.new(url)
        s = os.line(index: "logs-*", time_field: "@timestamp", value_field: "latency_ms",
                    from: DAY0, to: DAY0 + 30 * 86_400, pixels: 1000)
        fig, ax = Rbplot.subplots(width: 1000, height: 400)
        ax.plot_source(s)
        sg = Rbplot::Backends::SceneGraphBackend.new(fig)
        fig.render_to(sg)
        { requests: reqs.length, rows: s.rows, points: s.length, elements: sg.elements.length }
      end
    end
    small, huge = results
    assert_operator huge[:rows], :>=, 720_000_000, "about a billion documents behind the chart"
    assert_equal 720, small[:rows]
    assert_equal small[:requests], huge[:requests]
    assert_equal 1, huge[:requests]
    assert_equal small[:points], huge[:points]
    assert_equal small[:elements], huge[:elements]
  end

  # Composite pages of x/y histogram keys over random points, compared with the pixel grid
  # Rbplot::SQL.bin2d would produce for the same points.
  def test_density_pages_composite_aggregation_into_the_datashade_grid
    rng = Random.new(4)
    pts = Array.new(3000) { [rng.rand * 100, rng.rand * 50] }
    width = 50
    height = 25
    expected = Array.new(width * height, 0)
    pts.each { |x, y| expected[((50 - y) / 2.0).floor * width + (x / 2.0).floor] += 1 }

    reply = lambda do |req|
      comp = req[:body].dig("aggs", "cells", "composite")
      dx = comp["sources"][0]["x"]["histogram"]["interval"]
      dy = comp["sources"][1]["y"]["histogram"]["interval"]
      cells = Hash.new(0)
      pts.each { |x, y| cells[[(x / dx).floor * dx, (y / dy).floor * dy]] += 1 }
      keys = cells.keys.sort
      start = comp["after"] ? keys.index([comp["after"]["x"], comp["after"]["y"]]) + 1 : 0
      page = keys[start, comp["size"]] || []
      body = { "buckets" => page.map { |k| { "key" => { "x" => k[0], "y" => k[1] }, "doc_count" => cells[k] } } }
      body["after_key"] = { "x" => page.last[0], "y" => page.last[1] } unless page.empty?
      [200, { "aggregations" => { "cells" => body } }]
    end
    with_stub(reply) do |url, reqs|
      os = OS.new(url)
      g = os.density(index: "points", x_field: "x", y_field: "y", width: width, height: height,
                     xlim: [0, 100], ylim: [0, 50], page_size: 500)
      assert_equal expected, g.counts
      assert_equal 3000, g.total
      assert_operator reqs.length, :>, 1, "pages through the composite aggregation"
      assert_operator reqs.length, :<=, (width * height / 500) + 2
      filters = reqs.first[:body].dig("query", "bool", "filter")
      assert_equal({ "gte" => 0.0, "lt" => 100.0 }, filters[0].dig("range", "x"))
      assert_equal({ "gt" => 0.0, "lte" => 50.0 }, filters[1].dig("range", "y"))
      refute reqs.first[:body].dig("aggs", "cells", "composite").key?("after")
      assert_equal %w[x y], reqs[1][:body].dig("aggs", "cells", "composite", "after").keys

      # Grid resamples to another pixel size, and datashade draws grids and lazy sources.
      half = g.datashade_counts(xlim: [0, 100], ylim: [0, 50], width: 25, height: 25)
      assert_equal 625, half.length
      assert_equal g[0, 0], half[0]
      fig, ax = Rbplot.subplots(width: 400, height: 300)
      ax.datashade(g)
      assert_equal "X", ax.xlabel
      assert_kind_of String, fig.to_png
    end
  end

  def test_points_source_feeds_datashade_at_draw_time
    reply = lambda do |req|
      aggs = req[:body]["aggs"]
      if aggs["s"]
        field = aggs.dig("s", "stats", "field")
        [200, { "aggregations" => { "s" => { "count" => 9, "min" => 0.0, "max" => field == "lng" ? 10.0 : 5.0 } } }]
      else
        comp = aggs.dig("cells", "composite")
        dx = comp["sources"][0]["x"]["histogram"]["interval"]
        [200, { "aggregations" => { "cells" => { "buckets" => [
          { "key" => { "x" => 0.0, "y" => 0.0 }, "doc_count" => 5 }, { "key" => { "x" => 5 * dx, "y" => 2.5 }, "doc_count" => 1 }
        ] } } }]
      end
    end
    with_stub(reply) do |url, reqs|
      os = OS.new(url)
      fig, ax = Rbplot.subplots(width: 300, height: 200)
      series = ax.datashade(os.points(index: "rides", x_field: "lng", y_field: "lat"))
      png = fig.to_png
      assert png.start_with?("\x89PNG".b)
      comp = reqs.last[:body].dig("aggs", "cells", "composite")
      plot_w = (comp["sources"][0]["x"]["histogram"]["interval"])
      assert_operator plot_w, :<, 10.0 / 100, "one histogram bucket per pixel"
      assert_equal 5, series.counts_max
      assert_equal "Lng", ax.xlabel
    end
  end

  def test_geo_density_uses_geotile_grid
    reply = lambda do |_req|
      [200, { "aggregations" => { "cells" => { "buckets" => [
        { "key" => { "tile" => "8/182/106" }, "doc_count" => 42 }, # Delhi
        { "key" => { "tile" => "8/127/85" }, "doc_count" => 7 }    # London
      ] } } }]
    end
    with_stub(reply) do |url, reqs|
      os = OS.new(url)
      g = os.density(index: "trips", geo_field: "pickup.location", width: 360, height: 180,
                     xlim: [-180, 180], ylim: [-90, 90])
      src = reqs.first[:body].dig("aggs", "cells", "composite", "sources", 0, "tile", "geotile_grid")
      assert_equal({ "field" => "pickup.location", "precision" => 0 + Math.log2(360).ceil }, src)
      bbox = reqs.first[:body].dig("query", "bool", "filter", 0, "geo_bounding_box", "pickup.location")
      assert_equal({ "top_left" => { "lat" => 90.0, "lon" => -180.0 }, "bottom_right" => { "lat" => -90.0, "lon" => 180.0 } }, bbox)
      assert_equal 49, g.total
      lon, lat = OS.allocate.send(:tile_center, "8/182/106")
      assert_in_delta 77.2, lon, 1.0
      assert_in_delta 28.6, lat, 1.0
      assert_equal 42, g[(lon + 180).floor, (90 - lat).floor]
      assert_equal "Longitude", g.x_label
    end
  end

  def test_histogram_matches_in_memory_binning
    rng = Random.new(11)
    values = Array.new(2000) { (rng.rand**2) * 900 }
    reply = lambda do |req|
      aggs = req[:body]["aggs"]
      if aggs["s"]
        [200, { "aggregations" => { "s" => { "count" => values.length, "min" => values.min, "max" => values.max } } }]
      else
        h = aggs.dig("bins", "histogram")
        counts = Hash.new(0)
        values.each { |v| counts[((v - h["offset"]) / h["interval"]).floor * h["interval"] + h["offset"]] += 1 }
        [200, { "aggregations" => { "bins" => { "buckets" => counts.sort.map { |k, n| { "key" => k, "doc_count" => n } } } } }]
      end
    end
    with_stub(reply) do |url, reqs|
      os = OS.new(url)
      h = os.histogram(index: "orders", field: "total", bins: 25)
      ref = Rbplot::Artist::HistogramSeries.new(values, color: "#000", bins: 25)
      assert_equal ref.edges, h.edges
      # Rbplot::SQL.histogram's rule: the maximum goes in the last bin.
      lo = values.min
      w = (values.max - lo) / 25
      expected = Array.new(25, 0)
      values.each { |v| expected[v >= values.max ? 24 : ((v - lo) / w).floor.clamp(0, 24)] += 1 }
      assert_equal expected, h.counts
      assert_equal 2000, h.total
      assert_equal 2, reqs.length
      hist = reqs.last[:body].dig("aggs", "bins", "histogram")
      assert_equal values.min, hist["offset"]
      assert_equal 0, hist["min_doc_count"]
      _fig, ax = Rbplot.subplots
      s = ax.hist(h)
      assert_equal 2000, s.counts.sum
      assert_kind_of Rbplot::Artist::HistogramSeries, Rbplot.subplots.last.plot_source(h)
      assert_raises(Rbplot::InvalidDataError) { os.histogram(index: "orders", field: "total", bins: 0) }
    end
  end

  def test_terms_for_bars
    reply = ->(_req) { [200, { "aggregations" => { "top" => { "sum_other_doc_count" => 120, "buckets" => [
      { "key" => "São Paulo", "doc_count" => 900 }, { "key" => "Lagos", "doc_count" => 700 }, { "key" => "Jakarta", "doc_count" => 650 }
    ] } } }] }
    with_stub(reply) do |url, reqs|
      os = OS.new(url)
      bars = os.terms(index: "orders", field: "city.keyword", size: 3)
      assert_equal({ "field" => "city.keyword", "size" => 3 }, reqs.last[:body].dig("aggs", "top", "terms"))
      assert_equal ["São Paulo", "Lagos", "Jakarta"], bars.labels
      assert_equal [900, 700, 650], bars.values
      assert_equal 120, bars.other
      os.terms(index: "orders", field: "city.keyword", value_field: "amount", agg: :sum)
      assert_equal({ "value" => "desc" }, reqs.last[:body].dig("aggs", "top", "terms", "order"))
      assert_equal({ "sum" => { "field" => "amount" } }, reqs.last[:body].dig("aggs", "top", "aggs", "value"))
      fig, ax = Rbplot.subplots
      ax.plot_source(bars)
      assert_includes fig.to_svg, "Lagos"
      assert_raises(Rbplot::InvalidDataError) { os.terms(index: "orders", field: "city", size: 5000) }
    end
  end

  def test_errors_are_clear_and_never_leak_credentials
    reply = ->(_req) { [401, { "error" => { "root_cause" => [{ "type" => "security_exception", "reason" => "unable to authenticate user [ops]" }] }, "status" => 401 }] }
    with_stub(reply) do |url, reqs|
      os = OS.new(url.sub("http://", "http://ops:hunter2@"))
      refute_includes os.inspect, "hunter2"
      refute_includes os.url, "hunter2"
      err = assert_raises(Rbplot::SourceError) { os.terms(index: "orders", field: "city") }
      assert_match(/401.*security_exception: unable to authenticate/, err.message)
      refute_includes err.message, "hunter2"
      assert_match(/^Authorization: Basic #{["ops:hunter2"].pack('m0')}\r$/i, reqs.last[:head])
    end
    with_stub(->(_req) { [500, "<html>proxy error</html>"] }) do |url, _|
      err = assert_raises(Rbplot::SourceError) { OS.new(url, bearer: "tok").count("logs") }
      assert_match(/500/, err.message)
    end
    err = assert_raises(Rbplot::SourceError) { OS.new("http://search.example.com:9200", user: "a", password: "b") }
    assert_match(/https/, err.message)
    assert_raises(Rbplot::InvalidDataError) { OS.new("ftp://x") }
    assert_raises(Rbplot::InvalidDataError) { OS.new("https://x", api_key: "a\r\nX-Evil: 1") }
    assert_match(/auth=apikey/, OS.new("https://search.example.com", api_key: "k").inspect)
  end

  def test_field_index_and_query_validation
    os = OS.new("http://127.0.0.1:1")
    bad_fields = ["", "a b", "x\"}", "a\nb", "*"]
    bad_fields.each do |f|
      assert_raises(Rbplot::InvalidDataError, f.inspect) { os.terms(index: "i", field: f) }
    end
    ["../_cluster", "..", "a/b", "a b", "_cat", ""].each do |ix|
      assert_raises(Rbplot::InvalidDataError, ix.inspect) { os.terms(index: ix, field: "f") }
    end
    assert_raises(Rbplot::InvalidDataError) { os.terms(index: "i", field: "f", query: 42) }
    assert_raises(Rbplot::InvalidDataError) { os.search("i", "{\"query\":{}}") }
    assert_raises(Rbplot::InvalidDataError) { os.density(index: "i", x_field: "x", y_field: "y", width: 10, height: 10, xlim: [1, 0], ylim: [0, 1]) }
  end

  def test_timeouts_and_unreachable_hosts
    server = TCPServer.new("127.0.0.1", 0)
    hang = Thread.new { server.accept.then { sleep 5 } }
    os = OS.new("http://127.0.0.1:#{server.addr[1]}", read_timeout: 0.3)
    err = assert_raises(Rbplot::SourceError) { os.count("logs") }
    assert_match(/timed out/, err.message)
  ensure
    hang&.kill
    server&.close
  end

  def test_unreachable_host
    port = TCPServer.new("127.0.0.1", 0).then { |s| s.addr[1].tap { s.close } }
    err = assert_raises(Rbplot::SourceError) { OS.new("http://127.0.0.1:#{port}").count("logs") }
    assert_match(/Cannot reach/, err.message)
  end

  def test_response_size_limit
    with_stub(->(_req) { [200, { "count" => 1, "pad" => "x" * 5000 }] }) do |url, _|
      err = assert_raises(Rbplot::SourceError) { OS.new(url, max_response_bytes: 1000).count("logs") }
      assert_match(/over 1000 bytes/, err.message)
    end
  end
end
