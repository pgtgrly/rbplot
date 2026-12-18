# frozen_string_literal: true

require "rbplot"

# Fixed, deterministic charts used for golden-image (visual regression) tests.
# Each entry builds a small Figure covering one rendering path. Keep inputs
# hard-coded: no rand, no Time.now.
module GoldenGallery
  SIZE = [4.8, 3.0].freeze

  def self.lcg(seed)
    state = seed
    lambda do
      state = (state * 1_103_515_245 + 12_345) % 2_147_483_648
      state / 2_147_483_648.0
    end
  end

  def self.normals(n, seed, mu: 0.0, sigma: 1.0)
    r = lcg(seed)
    Array.new(n) do
      u1 = [r.call, 1e-9].max
      u2 = r.call
      mu + sigma * Math.sqrt(-2 * Math.log(u1)) * Math.cos(2 * Math::PI * u2)
    end
  end

  CHARTS = {
    "line_legend" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      xs = (0..60).map { |i| i * 0.1 }
      ax.title = "Damped oscillation"
      ax.plot(xs, xs.map { |x| Math.exp(-x / 3) * Math.sin(2 * x) }, label: "signal")
      ax.plot(xs, xs.map { |x| Math.exp(-x / 3) }, "--", label: "envelope")
      ax.legend
      fig
    },
    "bar_values" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "ARR by quarter"
      ax.bar(%w[Q1 Q2 Q3 Q4], [120, 165, 218, 284], show_values: true)
      fig
    },
    "grouped_bar" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Signups by plan"
      ax.grouped_bar({ "Free" => [40, 55, 61], "Pro" => [22, 30, 41] }, categories: %w[Jan Feb Mar])
      ax.legend
      fig
    },
    "scatter_labels" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Latency vs throughput"
      ax.scatter([12, 18, 25, 31, 33, 40], [9.5, 7.2, 6.8, 4.1, 4.4, 2.9],
                 point_labels: %w[alpha beta gamma delta epsilon zeta], repel: true)
      fig
    },
    "histogram" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Response times"
      ax.hist(normals(400, 7, mu: 120, sigma: 18), bins: 20)
      fig
    },
    "boxplot" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Build durations"
      ax.boxplot([normals(80, 1, mu: 5), normals(80, 2, mu: 6, sigma: 2), normals(80, 3, mu: 4, sigma: 0.5)],
                 labels: %w[linux macos windows])
      fig
    },
    "heatmap" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Correlation"
      ax.heatmap([[1.0, 0.6, -0.2], [0.6, 1.0, 0.1], [-0.2, 0.1, 1.0]], cmap: :viridis)
      fig
    },
    "pie_donut" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Traffic sources"
      ax.pie({ "Organic" => 48, "Paid" => 27, "Referral" => 15, "Social" => 10 }, donut: 0.5)
      fig
    },
    "log_scale" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Growth (log)"
      xs = (0..10).to_a
      ax.plot(xs, xs.map { |x| 3.0 * 2.2**x })
      ax.set_yscale(:log)
      fig
    },
    "datetime_axis" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Daily active users"
      days = (0...120).map { |d| Time.utc(2025, 1, 6) + d * 86_400 }
      ax.plot(days, (0...120).map { |d| 1000 + 8 * d + 60 * Math.sin(d / 7.0 * 2 * Math::PI) })
      fig
    },
    "dark_theme_area" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE, theme: :dark)
      ax.title = "Throughput"
      ax.fill_between((0..20).to_a, (0..20).map { |x| 50 + 30 * Math.sin(x / 3.0) })
      fig
    },
    "sankey" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Trial funnel"
      ax.sankey([["Organic", "Trial", 420], ["Paid", "Trial", 280], ["Trial", "Pro", 390], ["Trial", "Churned", 310]])
      fig
    },
    "treemap" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Cloud spend"
      ax.treemap({ "Compute" => 440, "Database" => 260, "Storage" => 155, "CDN" => 112, "Auth" => 42 })
      fig
    },
    "dense_scatter_raster" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "8,000 points (auto-rasterized)"
      xs = normals(8_000, 11, mu: 50, sigma: 15)
      ys = normals(8_000, 12).each_with_index.map { |e, i| xs[i] * 0.6 + e * 8 }
      ax.scatter(xs, ys, s: 1.2, alpha: 0.25)
      fig
    },
    "shared_y_with_legend" => lambda {
      fig, (a, b) = Rbplot.subplots(1, 2, figsize: [6.4, 3.0], sharey: true)
      a.plot([1, 2, 3, 4], [10, 14, 12, 18], label: "actual")
      a.axhline(13, label: "target")
      b.scatter([1, 2, 3, 4], [11, 9, 15, 17])
      fig
    },
    "india_choropleth" => lambda {
      fig, ax = Rbplot.subplots(figsize: [4.0, 4.4])
      ax.title = "Literacy rate (%)"
      ax.choropleth({ "Kerala" => 96, "Bihar" => 70, "Maharashtra" => 84, "Uttar Pradesh" => 73,
                      "Tamil Nadu" => 82, "Rajasthan" => 67, "Gujarat" => 79, "West Bengal" => 77 },
                    map: :india, cmap: :blues)
      fig
    },
    "network_communities" => lambda {
      fig, ax = Rbplot.subplots(figsize: SIZE)
      ax.title = "Two teams"
      edges = []
      %w[ana bo cy di].combination(2) { |a, b| edges << [a, b] }
      %w[eli fay gus hal].combination(2) { |a, b| edges << [a, b] }
      edges << %w[di eli]
      ax.network(edges)
      fig
    },
    "subplots_shared" => lambda {
      fig, (a, b) = Rbplot.subplots(1, 2, figsize: [6.4, 3.0], sharey: true)
      a.title = "East"
      a.bar(%w[A B C], [3, 7, 5])
      b.title = "West"
      b.bar(%w[A B C], [6, 2, 8])
      fig
    }
  }.freeze
end
