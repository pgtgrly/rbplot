# Big data sources: charts over billions of rows

A chart is a few hundred pixels wide. A line chart can show at most one value range per pixel
column, and a density image one count per pixel. So the work to draw it should depend on the
pixels, not on the rows behind them. rbplot's sources send the aggregation to where the data
lives and receive about one bucket per pixel back.

| Source | What runs where | Good for |
|---|---|---|
| `Rbplot::SQL` (ActiveRecord) | `GROUP BY` in PostgreSQL, MySQL, SQLite | app tables |
| `Rbplot::Sources::OpenSearch` | aggregations in OpenSearch or Elasticsearch | logs, metrics, traces, events |
| `Rbplot::Sources::DuckDB` | SQL in DuckDB over Parquet, CSV, JSON or tables | files, data lake exports, notebooks |

All three return plain Ruby objects with arrays you can plot yourself, and `ax.plot_source`
draws them with sensible defaults.

## Pixels, not rows

Take 30 days of request latency at 1,000 requests a second: 2.6 billion rows. Plotted 1,000
pixels wide, the chart needs 1,000 buckets. Each bucket keeps:

- the aggregate you asked for (average, maximum, a percentile, a count or a sum), drawn as the line;
- the minimum and maximum of the raw values, drawn as a band behind it.

The band is what keeps the chart honest. An average over 43 minutes hides a 30-second outage;
the maximum in that bucket does not. This is the idea behind M4 (Jugel et al., VLDB 2014): a
line drawn from the first, last, minimum and maximum value in each pixel column looks the same
as a line drawn from every row. DuckDB supports exact M4 (`agg: :m4`); OpenSearch gives the
min/max envelope.

The response is the same size whether the index holds a thousand documents or a billion, so
rendering takes the same time. The cost moves to the store, which is built for it.

## OpenSearch

```ruby
os = Rbplot::Sources::OpenSearch.new("https://search.internal:9200", api_key: ENV["OPENSEARCH_API_KEY"])
```

The client uses `net/http` from the standard library. It also works with Elasticsearch and
other servers that speak the same REST API.

Authentication is `user:`/`password:` (basic), `api_key:` (sent as `Authorization: ApiKey ...`)
or `bearer:`. TLS certificates are always verified; pass `ca_file:` for a private CA.
Credentials never appear in error messages or `inspect`, and the client refuses to send them
over plain `http://` to anything but localhost. Timeouts are `open_timeout:` (5 s) and
`read_timeout:` (60 s).

Field and index names are checked, and every query is built as JSON. Your own filter goes in
`query:`, either as a Query DSL hash or as a `query_string` string such as
`"service:checkout AND status:>=500"`.

### Service latency (observability)

```ruby
p99 = os.line(index: "traces-*", time_field: "@timestamp", value_field: "duration_ms",
              from: Time.now - 7 * 86_400, to: Time.now, pixels: 1000, agg: :p99,
              query: { "term" => { "service.name" => "checkout" } })

fig, ax = Rbplot.subplots(width: 1000, height: 360)
ax.title = "Checkout p99 latency, last 7 days"
ax.plot_source(p99)          # the p99 line, with the per-bucket min/max as a band
ax.ylabel = "ms"
fig.save("checkout_p99.svg")
```

`line` picks a round `date_histogram` interval (1 s, 5 s, 1 min, 5 min, 1 h, 1 d, ...) that
gives at most `pixels` buckets: 7 days over 1,000 pixels is 672 buckets of 15 minutes. Empty buckets
become gaps in averages and zeros in counts. `agg:` is `:avg`, `:max`, `:min`, `:sum`,
`:count`, `:p50`, `:p90`, `:p95` or `:p99`. Pass `interval: "1m"` to choose the interval
yourself.

### Error rate per region (log analytics)

```ruby
errors = os.line(index: "nginx-logs-*", time_field: "@timestamp", from: Time.now - 86_400,
                 to: Time.now, pixels: 800, agg: :count, query: "status:>=500",
                 split_by: "cloud.region", series: 6)
ax.plot_source(errors)       # one line per region: eu-west-1, ap-southeast-2, sa-east-1, ...
```

`split_by:` adds a `terms` aggregation (top `series` values by document count) around the
histogram and returns an array of series. The client checks that buckets times series stays
under the cluster's `search.max_buckets` (65,535 by default; pass `max_buckets:` if yours is
different).

### Cluster metrics, histograms and top values

```ruby
heap = os.line(index: "metrics-node-*", time_field: "@timestamp", value_field: "jvm.mem.heap_used_percent",
               from: Time.now - 3600, to: Time.now, agg: :max, split_by: "host.name", series: 12)

sizes = os.histogram(index: "nginx-logs-*", field: "bytes_sent", bins: 40)
ax.hist(sizes)                                     # bins and counts computed by the cluster

talkers = os.terms(index: "vpc-flow-*", field: "src_country", size: 15, value_field: "bytes", agg: :sum)
ax.barh(talkers.labels, talkers.values)            # Germany, Brazil, Japan, Kenya, ...
talkers.other                                      # documents outside the top 15
```

### Density maps

For two numeric fields, `density` returns counts on a pixel grid from a composite aggregation
of two histograms. It pages through the composite results, so it never trips `max_buckets`.
For a `geo_point` field it uses `geotile_grid` at the zoom where a tile is about a pixel, with
longitude on x and latitude on y:

```ruby
fig, ax = Rbplot.subplots(width: 900, height: 450)
ax.datashade(os.points(index: "ride-requests", geo_field: "pickup.location"), how: :eq_hist)
ax.title = "Ride requests worldwide"   # Lagos, São Paulo, Jakarta and London stand out
```

`os.points` is lazy. It asks for the bounds (`stats` or `geo_bounds`) when the chart lays out
and for counts when it draws, at the plot's exact pixel size, including HiDPI PNG.
`os.density(...)` returns a `Grid` (`counts`, `width`, `height`, `xlim`, `ylim`) in the
layout `datashade` uses, if you want the numbers.

Numeric cells are aligned to multiples of the cell width, which can place a cell up to half a
pixel from the requested edges. In a density image you cannot see this.

## DuckDB over Parquet

```ruby
gem "duckdb"          # links libduckdb; rbplot itself has no dependency on it
```

```ruby
duck = Rbplot::Sources::DuckDB.new                  # in-memory; DuckDB.new("warehouse.duckdb") for a file
trips = "data/yellow_tripdata_2024-*.parquet"        # also s3://... and https://... with httpfs

fig, (a1, a2) = Rbplot.subplots(1, 2, width: 1200, height: 420)
fares = duck.line(trips, time_field: :tpep_pickup_datetime, value_field: :fare_amount,
                  from: Time.utc(2024, 1, 1), to: Time.utc(2025, 1, 1), pixels: 560, agg: :m4)
a1.plot_source(fares)
a1.title = "Every New York taxi fare in 2024 (M4)"

a2.datashade(duck.points(trips, x_field: :trip_distance, y_field: :fare_amount,
                         xlim: [0, 30], ylim: [0, 150]), how: :log)
a2.title = "Fare against distance"
```

The source is a file path or glob (read with `read_parquet`, `read_csv_auto` or
`read_json_auto` by extension), a table name (`:trips`, `"analytics.trips"`), or an explicit
`{ parquet: "..." }`, `{ csv: "..." }`, `{ json: "..." }` or `{ table: "..." }`.

Every value is a bound parameter: paths, time bounds, cell sizes and `where:` values. Column
and table names are quoted as identifiers. `where:` takes a hash
(`{ vendor_id: [1, 2], passenger_count: 1..4 }`), `["payment_type = ? AND tip_amount > ?", 1, 0]`,
or a SQL string you wrote yourself.

Time-like `from:`/`to:` (Time, Date, ISO 8601 strings) treat `time_field:` as a TIMESTAMP
column; numbers treat it as a numeric column. The same methods as OpenSearch are there:
`line` (with `split_by:`), `density`, `points`, `histogram` and `terms`. They use the same
bin rules as `Rbplot::SQL`, so a histogram from DuckDB, PostgreSQL or memory has the same
edges. `agg: :m4` returns up to four points per pixel column in time order; the other
aggregates return exactly `pixels` buckets with the min/max band.

## Arrow, Parquet and data frames

rbplot does not read Arrow IPC or Parquet itself. A Ruby reader would need a heavy native
dependency, and DuckDB already reads both and does the binning in the same pass. For data
already in memory:

- Polars and Daru: `df.rbplot.line(x: "date", y: "mrr", color: "plan")` charts a data frame
  directly (`Rbplot::FrameAccessor`). For billions of rows, aggregate first in Polars
  (`group_by_dynamic`) or query the Parquet files through DuckDB.
- Arrow tables from another process: write them to Parquet and use `Rbplot::Sources::DuckDB`.

## Which one

- Data in OpenSearch or Elasticsearch (logs, APM, metrics, security events): `Sources::OpenSearch`.
  Nothing leaves the cluster but the buckets.
- Files on disk or in object storage, or a DuckDB database: `Sources::DuckDB`. DuckDB scans
  Parquet in parallel and skips row groups outside the time range, and `agg: :m4` gives the
  exact line.
- Tables in your Rails database: pass the relation to `ax.hist`, `ax.boxplot` or
  `ax.datashade` (`Rbplot::SQL`).
- Arrays already in Ruby: `ax.plot(t, v, downsample: :minmax)` and `ax.datashade(xs, ys)`, as
  in the [big data guide](big-data.md).

In every case the chart file stays small: a line is at most a few thousand points, and a
density image is one picture the size of the plot.
