# frozen_string_literal: true

# Gallery entries for the home page. Each `code` string is evaluated at build time and
# the figure it returns is what appears on the page, so code and picture cannot drift.
module Site
  GALLERY = [
    {
      id: "direct-labels", title: "Labels where the eye already is",
      caption: "Three lines, labelled at their ends instead of through a legend. fig.polish! made that call.",
      code: <<~RUBY
        months = (1..12).map { |m| Date.new(2025, m, 1) }
        fig, ax = Rbplot.subplots(figsize: [6.4, 3.8])
        ax.title = "Revenue by region"
        ax.subtitle = "Monthly, USD"
        ax.plot(months, [38, 41, 45, 47, 52, 55, 61, 63, 70, 74, 81, 88].map { _1 * 1000 }, label: "Americas")
        ax.plot(months, [30, 31, 33, 36, 37, 41, 43, 46, 49, 51, 55, 58].map { _1 * 1000 }, label: "Europe")
        ax.plot(months, [12, 14, 17, 21, 24, 29, 33, 38, 44, 50, 57, 66].map { _1 * 1000 }, label: "India")
        ax.yformatter = :compact
        fig.polish!
        fig
      RUBY
    },
    {
      id: "rupees", title: "Numbers in the reader's own notation",
      caption: "Indian digit grouping and lakh/crore suffixes, one formatter away. So are euros, bytes and SI prefixes.",
      code: <<~RUBY
        fig, ax = Rbplot.subplots(figsize: [6.4, 3.8])
        ax.title = "Quarterly GMV"
        ax.bar(%w[Q1 Q2 Q3 Q4], [4_25_00_000, 5_10_00_000, 6_80_00_000, 8_45_00_000], show_values: true)
        ax.yformatter = :inr
        fig
      RUBY
    },
    {
      id: "datashade", title: "A million points, without the blob", wide: true,
      caption: "ax.datashade counts every point into a pixel grid and shades the counts, so density stays visible. " \
               "Renders in about a second; the output size does not grow with the data.",
      code: <<~RUBY
        r = Random.new(4)
        xs = Array.new(1_000_000) { r.rand * 2 - 1 }
        ys = xs.map { |x| x**3 + (r.rand - 0.5) * 0.45 + (r.rand < 0.3 ? Math.sin(x * 7) * 0.4 : 0) }
        fig, ax = Rbplot.subplots(figsize: [11.6, 4.2])
        ax.title = "1,000,000 points"
        ax.datashade(xs, ys, cmap: :viridis)
        fig
      RUBY
    },
    {
      id: "india", title: "Maps that ship with the gem",
      caption: "India's official boundaries are one keyword away (worldview: :ind), as are 32 other national views. " \
               "Match regions by name, ISO or state code, or bring GeoJSON and shapefiles.",
      code: <<~RUBY
        fig, ax = Rbplot.subplots(figsize: [5.6, 5.8])
        ax.title = "Literacy rate, selected states (%)"
        ax.choropleth({ "Kerala" => 96, "Mizoram" => 91, "Delhi" => 89, "Maharashtra" => 84,
                        "Tamil Nadu" => 82, "Gujarat" => 79, "Karnataka" => 77, "West Bengal" => 77,
                        "Punjab" => 76, "Uttar Pradesh" => 73, "Assam" => 73, "Odisha" => 73,
                        "Telangana" => 72, "Madhya Pradesh" => 70, "Bihar" => 70, "Rajasthan" => 67 },
                      map: :india, worldview: :ind, cmap: :blues)
        fig
      RUBY
    },
    {
      id: "loess", title: "A trend you can trust through the noise",
      caption: "Robust LOESS shrugs off the outliers; the band is a 95% bootstrap interval.",
      code: <<~RUBY
        r = Random.new(2)
        xs = Array.new(160) { r.rand * 10 }
        ys = xs.map { |x| Math.sin(x) + (r.rand - 0.5) * 0.6 + (r.rand < 0.05 ? 3.5 : 0) }
        fig, ax = Rbplot.subplots(figsize: [5.6, 5.8])
        ax.title = "Signal with outliers"
        ax.smooth(xs, ys, frac: 0.3)
        fig
      RUBY
    },
    {
      id: "network", title: "Who talks to whom",
      caption: "Force-directed layout, communities found by label propagation, nodes sized by degree. Deterministic for a seed.",
      code: <<~RUBY
        edges = []
        %w[api auth billing search].combination(2) { |a, b| edges << [a, b] }
        %w[ios android web].combination(2) { |a, b| edges << [a, b] }
        %w[etl warehouse bi ml].combination(2) { |a, b| edges << [a, b] }
        edges += [%w[web api], %w[ios api], %w[api etl], %w[billing warehouse]]
        fig, ax = Rbplot.subplots(figsize: [6.4, 4.2])
        ax.title = "Service calls"
        ax.network(edges, labels: true)
        fig
      RUBY
    },
    {
      id: "sankey", title: "Where the trials went",
      caption: "Sankey flows with values on the nodes.",
      code: <<~RUBY
        fig, ax = Rbplot.subplots(figsize: [6.4, 4.2])
        ax.title = "Trial funnel"
        ax.sankey([["Organic", "Trial", 420], ["Paid", "Trial", 280], ["Partner", "Trial", 140],
                   ["Trial", "Pro", 390], ["Trial", "Enterprise", 160], ["Trial", "Churned", 290]])
        fig
      RUBY
    },
    {
      id: "facets", title: "Small multiples, shared axes", wide: true,
      caption: "One call splits the data by region; panels share their scales so they compare honestly.",
      code: <<~RUBY
        rows = %w[Americas Europe India].flat_map do |region|
          (1..12).map { |m| { region: region, month: m, signups: (40 + m * (region == "India" ? 9 : 4)) * (region == "Europe" ? 0.8 : 1) } }
        end
        Rbplot.facet(rows, col: :region, kind: :line, x: :month, y: :signups, title: "Signups by month")
      RUBY
    },
    {
      id: "ridgeline", title: "Distributions side by side",
      caption: "Ridgelines compare the shape of several distributions at once.",
      code: <<~RUBY
        r = Random.new(9)
        gauss = ->(mu, sd) { Array.new(300) { mu + sd * Math.sqrt(-2 * Math.log(r.rand)) * Math.cos(2 * Math::PI * r.rand) } }
        fig, ax = Rbplot.subplots(figsize: [6.4, 4.2])
        ax.title = "Page load time by region (ms)"
        ax.ridgeline({ "Mumbai" => gauss.(320, 60), "Frankfurt" => gauss.(210, 40),
                       "Virginia" => gauss.(180, 35), "São Paulo" => gauss.(380, 80) })
        fig
      RUBY
    },
    {
      id: "cohort", title: "Retention, cohort by cohort",
      caption: "The classic triangle, with cohort sizes and readable cell colours.",
      code: <<~RUBY
        fig, ax = Rbplot.subplots(figsize: [6.4, 4.2])
        ax.title = "Monthly retention"
        ax.cohort_heatmap({
          "Jan" => { size: 480, values: [100, 76, 65, 58, 54, 51] },
          "Feb" => { size: 520, values: [100, 79, 69, 62, 57] },
          "Mar" => { size: 610, values: [100, 81, 72, 66] },
          "Apr" => { size: 590, values: [100, 83, 75] },
          "May" => { size: 640, values: [100, 85] }
        })
        fig
      RUBY
    },
    {
      id: "transition", title: "Same chart, new data", wide: true, replay: true,
      caption: "Rbplot.transition tweens each series from one state to the next and cross-fades the axes. Plain SVG, no JavaScript.",
      code: <<~RUBY
        chart = lambda do |values|
          fig, ax = Rbplot.subplots(figsize: [11.6, 3.8])
          ax.title = "Weekly active teams"
          ax.bar(%w[Mon Tue Wed Thu Fri Sat Sun], values, show_values: true)
          fig
        end
        Rbplot.transition(chart.([120, 165, 218, 190, 284, 90, 70]),
                          chart.([140, 150, 260, 240, 300, 120, 95]), duration: 1.4)
      RUBY
    }
  ].freeze
end
