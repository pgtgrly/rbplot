# frozen_string_literal: true

require_relative "test_helper"

# Rbplot::Sources::DuckDB. The first tests use a recording fake connection and always run;
# the rest need the duckdb gem (and libduckdb) and skip without it.
class TestSourcesDuckDB < Minitest::Test
  DuckSource = Rbplot::Sources::DuckDB

  # Records SQL and binds; replies with canned rows.
  class FakeConnection
    attr_reader :calls

    def initialize(*replies)
      @replies = replies
      @calls = []
    end

    def query(sql, *binds)
      @calls << [sql, binds]
      @replies.shift || []
    end
  end

  def test_values_are_bound_and_names_quoted
    con = FakeConnection.new([[0, nil, 3, 1.5, 1.0, 2.0], [2, nil, 1, 4.0, 4.0, 4.0]])
    duck = DuckSource.new(con)
    path = "/data/o'brien/trips.parquet"
    s = duck.line(path, time_field: "pickup at", value_field: :fare, from: Time.utc(2025, 1, 1),
                        to: Time.utc(2025, 1, 2), pixels: 4, where: { "vendor" => %w[a b], "zone" => 5..9 })
    sql, binds = con.calls.first
    refute_includes sql, "o'brien"
    refute_includes sql, "2025"
    assert_includes sql, "read_parquet(?)"
    assert_includes sql, %("pickup at")
    assert_includes sql, %("vendor" IN (?, ?))
    t0 = Time.utc(2025, 1, 1).to_i * 1000
    assert_equal [t0, 86_400_000 / 4.0, path, t0, t0 + 86_400_000, "a", "b", 5, 9], binds
    assert_equal 4, s.length
    assert_equal [1.5, Float::NAN, 4.0, Float::NAN].map(&:to_s), s.y.map(&:to_s)
    assert_equal [3, 0, 1, 0], s.count
    assert_equal Time.utc(2025, 1, 1, 6), s.x[1]
  end

  def test_identifiers_cannot_break_out
    con = FakeConnection.new([])
    duck = DuckSource.new(con)
    duck.terms(:events, field: %(city"; DROP TABLE events; --), size: 3)
    sql, binds = con.calls.first
    assert_includes sql, %("city""; DROP TABLE events; --")
    assert_includes sql, %(FROM "events")
    assert_equal [3], binds
    assert_raises(Rbplot::InvalidDataError) { duck.terms(:events, field: "a\u0000b") }
    assert_raises(Rbplot::InvalidDataError) { duck.terms("main..events", field: "a") }
    assert_raises(Rbplot::InvalidDataError) { duck.terms({ url: "x" }, field: "a") }
    assert_raises(Rbplot::InvalidDataError) { duck.terms(:t, field: "a", where: 42) }
    assert_raises(Rbplot::InvalidDataError) { duck.line(:t, time_field: :t, value_field: :v, from: 0, to: 1, agg: :median) }
    assert_equal ["read_csv_auto(?)", ["s3://bucket/2025/*.csv.gz"]], duck.send(:relation, "s3://bucket/2025/*.csv.gz")
    assert_equal [%("analytics"."events"), []], duck.send(:relation, "analytics.events")
    assert_equal ["(status >= ? AND path LIKE ?)", [500, "/api/%"]], duck.send(:where_clause, ["status >= ? AND path LIKE ?", 500, "/api/%"])
  end

  def duck!
    require "duckdb"
    DuckSource.new
  rescue LoadError, Rbplot::MissingExtensionError
    skip "duckdb gem not installed (gem install duckdb; needs libduckdb)"
  end

  N = 200_000

  def value(i)
    i == 123_457 ? 5000.0 : ((i * 7919) % 1000) / 10.0
  end

  # N rows, one per second from T0, written to Parquet by DuckDB itself.
  def with_parquet
    duck = duck!
    Dir.mktmpdir("rbplot o'duck") do |dir|
      path = File.join(dir, "metrics.parquet")
      duck.query("COPY (SELECT range AS i, epoch_ms(?::BIGINT + range * 1000) AS ts, " \
                 "CASE WHEN range = 123457 THEN 5000.0 ELSE ((range * 7919) % 1000) / 10.0 END AS v, " \
                 "['eu', 'us', 'apac'][(range % 3) + 1] AS region FROM range(?)) TO '#{path.gsub("'", "''")}' (FORMAT parquet)",
                 T0_MS, N)
      yield duck, path
    end
  end

  T0_MS = Time.utc(2026, 1, 1).to_i * 1000

  def test_line_buckets_match_ruby
    with_parquet do |duck, path|
      pixels = 500
      to = Time.at((T0_MS + N * 1000) / 1000).utc
      s = duck.line(path, time_field: :ts, value_field: :v, from: Time.utc(2026, 1, 1), to: to, pixels: pixels, agg: :avg)
      assert_equal pixels, s.length
      assert_equal N, s.rows
      per = N / pixels
      b = 123_457 / per
      vals = (b * per...(b + 1) * per).map { |i| value(i) }
      assert_in_delta vals.sum / vals.length, s.y[b], 1e-9
      assert_equal 5000.0, s.high[b]
      assert_equal vals.min, s.low[b]

      m4 = duck.line(path, time_field: :ts, value_field: :v, from: Time.utc(2026, 1, 1), to: to, pixels: pixels, agg: :m4)
      assert_operator m4.length, :<=, 4 * pixels
      assert_includes m4.y, 5000.0
      assert_equal N, m4.rows
      assert_equal m4.x, m4.x.sort, "time order"

      cnt = duck.line(path, time_field: :ts, from: "2026-01-01T00:00:00Z", to: "2026-01-01T01:00:00Z", pixels: 60, agg: :count)
      assert_equal [60.0] * 60, cnt.y

      by_index = duck.line(path, time_field: :i, value_field: :v, from: 0, to: N, pixels: 100, agg: :max)
      assert_equal 0.0, by_index.x.first
      assert_equal 5000.0, by_index.y.max

      regions = duck.line(path, time_field: :ts, value_field: :v, from: Time.utc(2026, 1, 1), to: to, pixels: 50,
                                split_by: :region, series: 2, where: ["v < ?", 100])
      assert_equal 2, regions.length
      assert regions.all? { |r| r.length == 50 }

      fig, ax = Rbplot.subplots
      ax.plot_source(s)
      ax.plot_source(m4)
      assert_valid_svg(fig.to_svg)
    end
  end

  def test_query_count_independent_of_rows
    duck = duck!
    stats = [10_000, 1_000_000].map do |n|
      duck.query("CREATE OR REPLACE TABLE pts AS SELECT range AS t, sin(range / 100.0) AS v, " \
                 "(range * 13 % 1000) / 10.0 AS x, (range * 7 % 500) / 10.0 AS y FROM range(?)", n)
      before = duck.queries
      s = duck.line(:pts, time_field: :t, value_field: :v, from: 0, to: n, pixels: 800)
      g = duck.density(:pts, x_field: :x, y_field: :y, width: 200, height: 100, xlim: [0, 100], ylim: [0, 50])
      { queries: duck.queries - before, points: s.length, cells: g.counts.length, rows: s.rows }
    end
    assert_equal stats[0][:queries], stats[1][:queries]
    assert_equal stats[0][:points], stats[1][:points]
    assert_equal stats[0][:cells], stats[1][:cells]
    assert_equal 1_000_000, stats[1][:rows]
  end

  def test_density_histogram_terms_and_datashade
    duck = duck!
    rng = Random.new(3)
    rows = Array.new(4000) { [rng.rand * 100, rng.rand * 50, %w[Nairobi Lima Osaka Berlin][rng.rand(4)]] }
    duck.query("CREATE OR REPLACE TABLE rides (x DOUBLE, y DOUBLE, city VARCHAR)")
    rows.each_slice(500) do |slice|
      duck.query("INSERT INTO rides VALUES #{(['(?, ?, ?)'] * slice.length).join(', ')}", *slice.flatten)
    end

    g = duck.density(:rides, x_field: :x, y_field: :y, width: 40, height: 20, xlim: [0, 100], ylim: [0, 50])
    expected = Array.new(800, 0)
    rows.each do |x, y, _|
      i = ((x - 0) / 2.5).floor
      j = ((50 - y) / 2.5).floor
      expected[j * 40 + i] += 1 if x < 100 && y > 0 && y <= 50
    end
    assert_equal expected, g.counts

    h = duck.histogram(:rides, field: :x, bins: 20)
    lo, hi = rows.map(&:first).minmax
    w = (hi - lo) / 20
    exp = Array.new(20, 0)
    rows.each { |x, _, _| exp[x >= hi ? 19 : ((x - lo) / w).floor.clamp(0, 19)] += 1 }
    assert_equal exp, h.counts
    assert_equal 4000, duck.histogram(:rides, field: :x).total

    bars = duck.terms(:rides, field: :city, size: 2)
    tally = rows.map(&:last).tally.sort_by { |k, v| [-v, k] }
    assert_equal tally.first(2).map(&:first), bars.labels
    assert_equal 4000 - bars.values.sum, bars.other
    sums = duck.terms(:rides, field: :city, value_field: :x, agg: :sum, where: { city: %w[Lima Osaka] })
    assert_equal %w[Lima Osaka].sort, sums.labels.sort

    fig, ax = Rbplot.subplots(width: 400, height: 260)
    shade = ax.datashade(duck.points(:rides, x_field: :x, y_field: :y))
    png = fig.to_png
    assert png.start_with?("\x89PNG".b)
    assert_operator shade.counts_max, :>=, 1
    assert_equal "X", ax.xlabel
  end
end
