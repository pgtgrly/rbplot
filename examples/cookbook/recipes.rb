# frozen_string_literal: true

# The rbplot cookbook: one hundred short recipes, each a complete Ruby snippet whose last
# expression is a figure. The site shows the code, the chart and its Chart Spec JSON;
# test/test_cookbook.rb renders every recipe and round-trips it through the spec.
module Cookbook
  Recipe = Struct.new(:slug, :title, :category, :summary, :code, keyword_init: true) do
    def figure
      eval(code, TOPLEVEL_BINDING.dup, "cookbook/#{slug}.rb") # rubocop:disable Security/Eval -- our own recipes
    end
  end

  CATEGORIES = [
    "Lines and areas", "Bars", "Scatter and relationships", "Distributions", "Grids and fields",
    "Parts of a whole", "Time and dates", "Layout, axes and scales", "Text and annotation",
    "Statistics and models", "Maps", "Flows and networks", "3D", "Business"
  ].freeze

  RECIPES = []

  def self.recipe(slug, title, category, summary, code)
    raise ArgumentError, "unknown category #{category}" unless CATEGORIES.include?(category)

    RECIPES << Recipe.new(slug: slug, title: title, category: category, summary: summary, code: code.strip)
  end

  # ------------------------------------------------------------------ Lines and areas

  recipe "simple-line", "A simple line", "Lines and areas", "One series against its index.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.plot([3, 4, 6, 5, 8, 9, 12, 11, 14])
    ax.title = "Weekly active teams"
    fig
  RUBY

  recipe "multiple-lines", "Several lines with a legend", "Lines and areas", "Labelled series share one axes.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    months = %w[Jan Feb Mar Apr May Jun]
    ax.plot(months, [12, 15, 14, 18, 21, 24], label: "Web")
    ax.plot(months, [8, 9, 12, 13, 13, 17], label: "iOS")
    ax.plot(months, [5, 7, 7, 9, 12, 12], label: "Android")
    ax.title = "Signups by platform (thousands)"
    ax.legend
    fig
  RUBY

  recipe "direct-labels", "Lines labelled at their ends", "Lines and areas", "Labels sit next to each line instead of in a legend.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    years = (2019..2025).to_a
    ax.plot(years, [41, 44, 52, 55, 61, 66, 70], label: "Mumbai")
    ax.plot(years, [38, 40, 43, 50, 53, 59, 64], label: "Bengaluru")
    ax.plot(years, [30, 33, 35, 38, 40, 45, 47], label: "Pune")
    ax.direct_labels = true
    ax.title = "Stores open"
    fig
  RUBY

  recipe "line-styles", "Line styles and markers", "Lines and areas", "Dashes, dots and markers set per line.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    x = (0..10).to_a
    ax.plot(x, x.map { |v| v * 1.0 }, label: "solid")
    ax.plot(x, x.map { |v| v * 1.3 }, linestyle: :dashed, label: "dashed")
    ax.plot(x, x.map { |v| v * 1.6 }, linestyle: :dotted, label: "dotted")
    ax.plot(x, x.map { |v| v * 1.9 }, marker: :circle, label: "markers")
    ax.legend
    fig
  RUBY

  recipe "step-line", "Step line", "Lines and areas", "Values that change at discrete moments.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.step([0, 1, 2, 3, 4, 5, 6], [99, 99, 149, 149, 149, 199, 199], where: :post)
    ax.title = "Price of the Pro plan"
    ax.yformatter = :currency
    fig
  RUBY

  recipe "filled-area", "Filled area", "Lines and areas", "A single series filled to zero.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    days = (1..30).to_a
    ax.area(days, days.map { |d| 200 + 40 * Math.sin(d / 4.0) + d * 3 })
    ax.title = "Requests per second"
    fig
  RUBY

  recipe "fill-between", "Band between two lines", "Lines and areas", "Shade the range between a low and a high series.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    hours = (0..23).to_a
    low = hours.map { |h| 18 + 4 * Math.sin((h - 6) / 24.0 * 2 * Math::PI) }
    high = low.map { |v| v + 7 }
    ax.fill_between(hours, low, high, alpha: 0.3, label: "range")
    ax.plot(hours, low.zip(high).map { |a, b| (a + b) / 2 }, label: "mean")
    ax.title = "Temperature over a day (°C)"
    ax.legend
    fig
  RUBY

  recipe "stacked-area", "Stacked areas", "Lines and areas", "Each band sits on the one below.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    q = %w[Q1 Q2 Q3 Q4]
    a = [10, 12, 15, 18]
    b = [6, 7, 9, 10]
    ax.fill_between(q, [0] * a.length, a, label: "Subscriptions")
    ax.fill_between(q, a, a.zip(b).map(&:sum), label: "Services")
    ax.title = "Revenue mix (€ million)"
    ax.legend
    fig
  RUBY


  recipe "smooth-line", "Smoothed area", "Lines and areas", "Curves through the points instead of straight segments.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.area((1..8).to_a, [3, 7, 4, 9, 6, 11, 8, 12], smooth: true)
    ax.title = "Smooth interpolation"
    fig
  RUBY

  recipe "log-line", "Exponential growth on a log axis", "Lines and areas", "A log scale turns steady growth into a straight line.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    days = (0..30).to_a
    ax.plot(days, days.map { |d| 100 * 1.18**d })
    ax.set_yscale(:log)
    ax.title = "Downloads (log scale)"
    fig
  RUBY

  recipe "sparkline-grid", "Small multiples of lines", "Lines and areas", "One small chart per series, sharing a y axis.", <<~RUBY
    fig, axes = Rbplot.subplots(1, 3, figsize: [9, 2.6], sharey: true)
    rng = Random.new(4)
    %w[North South West].each_with_index do |region, i|
      walk = [50.0]
      23.times { walk << walk.last + rng.rand * 6 - 2.5 }
      axes[i].plot(walk)
      axes[i].title = region
    end
    fig
  RUBY

  # ------------------------------------------------------------------------ Bars

  recipe "bar", "Bar chart", "Bars", "Categories and values.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.bar(%w[Search Social Email Direct Referral], [4200, 3100, 1800, 1500, 900])
    ax.title = "Visits by source"
    fig
  RUBY

  recipe "horizontal-bar", "Horizontal bars", "Bars", "Long category names read better across.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.barh(["Onboarding email", "In-app tour", "Webinar", "Help centre", "Sales call"], [38, 27, 19, 12, 9])
    ax.title = "Where trial users activate (%)"
    fig
  RUBY

  recipe "sorted-bar", "Sorted bars with a highlight", "Bars", "Sort by value and pick out one bar with colour.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    data = { "Kerala" => 96, "Mizoram" => 91, "Goa" => 89, "Delhi" => 86, "Bihar" => 70 }.sort_by { |_, v| -v }
    colors = data.map { |k, _| k == "Delhi" ? "#c2410c" : "#a8a29e" }
    ax.bar(data.map(&:first), data.map(&:last), color: colors)
    ax.title = "Literacy rate (%)"
    fig
  RUBY

  recipe "grouped-bar", "Grouped bars", "Bars", "Series side by side within each category.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.grouped_bar({ "2024" => [12, 18, 9, 14], "2025" => [15, 21, 11, 13] }, categories: %w[Q1 Q2 Q3 Q4])
    ax.title = "Orders (thousands)"
    ax.legend
    fig
  RUBY

  recipe "stacked-bar", "Stacked bars", "Bars", "Parts stacked into a total per category.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.stacked_bar({ "New" => [20, 24, 30], "Returning" => [35, 38, 41], "Reactivated" => [5, 6, 9] },
                   categories: %w[Jan Feb Mar])
    ax.title = "Customers"
    ax.legend
    fig
  RUBY

  recipe "stacked-percent", "100% stacked bars", "Bars", "Shares of a whole, compared across categories.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    raw = { "Mobile" => [55, 62, 70], "Desktop" => [40, 33, 25], "Tablet" => [5, 5, 5] }
    totals = raw.values.transpose.map(&:sum)
    share = raw.transform_values { |vals| vals.each_with_index.map { |v, i| v.to_f / totals[i] } }
    ax.stacked_bar(share, categories: %w[2023 2024 2025])
    ax.yformatter = :percent
    ax.title = "Traffic by device"
    ax.legend
    fig
  RUBY

  recipe "diverging-bar", "Diverging bars", "Bars", "Positive and negative values around zero.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    teams = %w[Platform Growth Payments Search Mobile]
    change = [12, -4, 7, -9, 3]
    ax.barh(teams, change, color: change.map { |v| v.negative? ? "#b91c1c" : "#15803d" })
    ax.axvline(0, color: "#57534e")
    ax.title = "Headcount change"
    fig
  RUBY

  recipe "bar-values", "Values on grouped bars", "Bars", "Print each value on its bar.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.grouped_bar({ "Plan" => [40, 55, 30], "Actual" => [44, 51, 36] }, categories: %w[North South East], show_values: true)
    ax.title = "Units sold"
    ax.legend
    fig
  RUBY

  recipe "lollipop", "Lollipop chart", "Bars", "A lighter alternative to bars.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.stem(%w[A B C D E F], [7, 3, 9, 5, 6, 2])
    ax.title = "Scores"
    fig
  RUBY

  recipe "errorbar-bars", "Bars with error bars", "Bars", "Means with their uncertainty.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    groups = [1, 2, 3, 4]
    means = [4.2, 5.1, 3.8, 6.0]
    ax.bar(groups, means, alpha: 0.6)
    ax.errorbar(groups, means, yerr: [0.4, 0.6, 0.3, 0.5], linestyle: :none, capsize: 4)
    ax.set_xticks(groups, %w[Control A B C])
    ax.title = "Task time (minutes)"
    fig
  RUBY

  recipe "broken-barh", "Timeline bars", "Bars", "Intervals on a shared time axis.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 2.6])
    ax.broken_barh([[0, 3], [4, 2], [7, 3]], [10, 6], bar_labels: %w[Design Build Launch])
    ax.broken_barh([[1, 5], [8, 2]], [2, 6], color: "#a16207", bar_labels: %w[Research Review])
    ax.set_yticks([5, 13], ["Team B", "Team A"])
    ax.title = "Project plan (weeks)"
    fig
  RUBY

  # ---------------------------------------------------------- Scatter and relationships

  recipe "scatter", "Scatter plot", "Scatter and relationships", "Two measures per item.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(1)
    x = Array.new(120) { rng.rand * 10 }
    ax.scatter(x, x.map { |v| 2 * v + rng.rand * 6 })
    ax.xlabel = "Ad spend ($ thousand)"
    ax.ylabel = "Leads"
    fig
  RUBY

  recipe "scatter-hue", "Scatter by group", "Scatter and relationships", "Colour points by a category column.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(2)
    rows = %w[Free Pro Team].flat_map.with_index do |plan, i|
      Array.new(40) { { plan: plan, seats: 1 + rng.rand * (5 + i * 10), mrr: (i + 1) * 20 + rng.rand * 40 * (i + 1) } }
    end
    ax.scatter(rows, x: :seats, y: :mrr, hue: :plan)
    ax.legend
    fig
  RUBY

  recipe "bubble", "Bubble chart", "Scatter and relationships", "A third measure as marker size.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    ax.scatter([1.2, 2.5, 3.1, 4.4, 5.0], [30, 45, 28, 60, 52], size: [10, 25, 14, 40, 18], alpha: 0.6)
    ax.title = "Markets by growth, margin and size"
    fig
  RUBY

  recipe "scatter-colormap", "Colour by value", "Scatter and relationships", "A continuous colour scale with a colorbar.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(3)
    x = Array.new(200) { rng.rand * 4 - 2 }
    y = Array.new(200) { rng.rand * 4 - 2 }
    ax.scatter(x, y, c: x.zip(y).map { |a, b| Math.hypot(a, b) }, cmap: :viridis)
    ax.title = "Distance from centre"
    fig
  RUBY

  recipe "regression-line", "Regression line", "Scatter and relationships", "A fitted line with its confidence band and R².", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(5)
    x = Array.new(60) { rng.rand * 10 }
    ax.regplot(x, x.map { |v| 3 + 1.5 * v + rng.rand * 4 - 2 }, show_r2: true)
    ax.title = "Price against size"
    fig
  RUBY

  recipe "loess", "LOESS smoother", "Scatter and relationships", "A local fit with a bootstrap band.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(6)
    x = (0...80).map { |i| i / 8.0 }
    ax.smooth(x, x.map { |v| Math.sin(v) * 3 + v * 0.4 + rng.rand * 1.5 }, ci: true, scatter: true)
    ax.title = "A noisy seasonal signal"
    fig
  RUBY

  recipe "hexbin", "Hexagonal binning", "Scatter and relationships", "Counts in hexagons when points overlap.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(7)
    x = Array.new(3000) { (rng.rand + rng.rand + rng.rand) * 2 }
    ax.hexbin(x, x.map { |v| v + rng.rand * 2 }, gridsize: 20)
    ax.title = "Session length against pages viewed"
    fig
  RUBY

  recipe "datashade", "A million points", "Scatter and relationships", "Datashading bins every point into pixels.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(8)
    x = Array.new(200_000) { rng.rand * 10 }
    ax.datashade(x, x.map { |v| Math.sin(v) * 2 + (rng.rand - 0.5) * (v / 3) })
    ax.title = "200,000 readings"
    fig
  RUBY

  recipe "pair-scatter", "Scatter matrix", "Scatter and relationships", "Every pair of three measures.", <<~RUBY
    rng = Random.new(9)
    cols = { "height" => Array.new(80) { 150 + rng.rand * 40 } }
    cols["weight"] = cols["height"].map { |h| h * 0.45 - 10 + rng.rand * 12 }
    cols["age"] = Array.new(80) { 20 + rng.rand * 40 }
    names = cols.keys
    fig, axes = Rbplot.subplots(3, 3, figsize: [7, 7])
    names.each_with_index do |r, i|
      names.each_with_index do |c, j|
        i == j ? axes[i][j].hist(cols[c], bins: 10) : axes[i][j].scatter(cols[c], cols[r], size: 3)
        axes[i][j].title = i == j ? c : nil
      end
    end
    fig
  RUBY

  # --------------------------------------------------------------------- Distributions

  recipe "histogram", "Histogram", "Distributions", "Counts in bins.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(10)
    ax.hist(Array.new(800) { (Array.new(6) { rng.rand }.sum - 3) * 12 + 50 }, bins: 24)
    ax.title = "Response time (ms)"
    fig
  RUBY

  recipe "overlapping-histograms", "Two histograms", "Distributions", "Transparent bars to compare groups.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(11)
    a = Array.new(500) { Array.new(4) { rng.rand }.sum * 10 }
    b = Array.new(500) { Array.new(4) { rng.rand }.sum * 10 + 6 }
    ax.hist(a, bins: 20, alpha: 0.55, label: "Before")
    ax.hist(b, bins: 20, alpha: 0.55, label: "After")
    ax.legend
    fig
  RUBY

  recipe "density", "Density curve with rug", "Distributions", "A kernel density estimate and the raw values.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(12)
    vals = Array.new(150) { rng.rand < 0.6 ? 3 + rng.rand * 2 : 7 + rng.rand * 1.5 }
    ax.kde(vals, fill: true, rug: true)
    ax.title = "Two clusters"
    fig
  RUBY

  recipe "cumulative", "Empirical CDF", "Distributions", "The share of values below each point.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(13)
    ax.ecdf(Array.new(300) { -Math.log(1 - rng.rand) * 120 }, label: "Ticket age")
    ax.title = "Support tickets closed within (minutes)"
    fig
  RUBY

  recipe "boxplot", "Box plots", "Distributions", "Medians, quartiles and outliers per group.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(14)
    groups = [10, 14, 12, 18].map { |m| Array.new(60) { m + (rng.rand + rng.rand - 1) * 6 } + [m + 12] }
    ax.boxplot(groups, labels: %w[Mon Tue Wed Thu])
    ax.title = "Daily delivery time (hours)"
    fig
  RUBY

  recipe "violin", "Violin plots", "Distributions", "Box plots with the shape of the distribution.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(15)
    ax.violinplot([Array.new(200) { rng.rand * 4 }, Array.new(200) { (rng.rand + rng.rand) * 2 },
                   Array.new(200) { rng.rand < 0.5 ? rng.rand : 3 + rng.rand }], labels: %w[Uniform Peaked Split])
    fig
  RUBY

  recipe "ridgeline", "Ridgeline", "Distributions", "Many distributions stacked with overlap.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    rng = Random.new(16)
    months = %w[Jan Feb Mar Apr May Jun]
    groups = months.each_with_index.map { |_, i| Array.new(200) { 15 + i * 3 + (rng.rand + rng.rand - 1) * 8 } }
    ax.ridgeline(groups, labels: months)
    ax.title = "Daily highs (°C)"
    fig
  RUBY


  recipe "density-histogram", "Histogram as density", "Distributions", "Bars normalised to a density, with a KDE on top.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(18)
    vals = Array.new(600) { (Array.new(5) { rng.rand }.sum - 2.5) * 2 }
    ax.hist(vals, bins: 24, density: true, alpha: 0.5)
    ax.kde(vals)
    fig
  RUBY

  recipe "qq", "Q-Q plot", "Distributions", "Compare sample quantiles with a normal distribution.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    rng = Random.new(19)
    ax.qqplot(Array.new(200) { Array.new(12) { rng.rand }.sum - 6 })
    ax.title = "Residuals look normal"
    fig
  RUBY

  # ------------------------------------------------------------------- Grids and fields

  recipe "heatmap", "Annotated heatmap", "Grids and fields", "A matrix with values in each cell.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    days = %w[Mon Tue Wed Thu Fri]
    hours = %w[9 11 13 15 17]
    m = days.each_index.map { |d| hours.each_index.map { |h| (20 + 10 * Math.sin(d + h) + h * 4).round } }
    ax.heatmap(m, xticklabels: hours, yticklabels: days, annotate: true)
    ax.title = "Meetings by hour"
    fig
  RUBY

  recipe "correlation", "Correlation matrix", "Grids and fields", "A diverging scale centred on zero.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    names = %w[Price Size Age Rooms]
    m = [[1, 0.82, -0.31, 0.64], [0.82, 1, -0.12, 0.77], [-0.31, -0.12, 1, -0.05], [0.64, 0.77, -0.05, 1]]
    ax.heatmap(m, xticklabels: names, yticklabels: names, cmap: :coolwarm, vmin: -1, vmax: 1, annotate: true, fmt: "%.2f")
    fig
  RUBY

  recipe "imshow", "Image of a function", "Grids and fields", "A dense grid drawn as an image.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    m = (0...60).map { |i| (0...60).map { |j| Math.sin(i / 6.0) * Math.cos(j / 9.0) } }
    ax.imshow(m, cmap: :magma)
    fig
  RUBY

  recipe "contour", "Contour lines", "Grids and fields", "Levels of a surface with labels.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    xs = (0..40).map { |i| -2 + i * 0.1 }
    z = xs.map { |y| xs.map { |x| Math.exp(-(x**2 + y**2)) + 0.6 * Math.exp(-((x - 1)**2 + (y - 1)**2) * 2) } }
    ax.contour(xs, xs, z, levels: 8, clabel: true)
    fig
  RUBY

  recipe "filled-contour", "Filled contours", "Grids and fields", "Bands between contour levels.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    xs = (0..40).map { |i| -3 + i * 0.15 }
    z = xs.map { |y| xs.map { |x| Math.sin(x) * Math.cos(y) } }
    ax.contourf(xs, xs, z, levels: 10, cmap: :coolwarm)
    fig
  RUBY

  recipe "quiver", "Vector field", "Grids and fields", "Arrows for direction and strength.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    pts = (-4..4).flat_map { |x| (-4..4).map { |y| [x, y] } }
    ax.quiver(pts.map(&:first), pts.map(&:last), pts.map { |_, y| -y }, pts.map { |x, _| x })
    ax.set_aspect(:equal)
    fig
  RUBY

  recipe "streamplot", "Streamlines", "Grids and fields", "Flow lines through a vector field.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    xs = (0..20).map { |i| -2 + i * 0.2 }
    u = xs.map { |y| xs.map { |x| 1 - x**2 + y } }
    v = xs.map { |y| xs.map { |x| -1 - x + y**2 } }
    ax.streamplot(xs, xs, u, v)
    fig
  RUBY

  recipe "confusion", "Confusion matrix", "Grids and fields", "Classifier results, normalised by row.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    ax.confusion_matrix([[50, 3, 2], [4, 41, 5], [1, 6, 38]], labels: %w[cat dog fox], normalize: true)
    fig
  RUBY

  recipe "calendar", "Calendar heatmap", "Grids and fields", "One square per day.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [9, 2.4])
    start = Date.new(2025, 1, 1)
    counts = (0...365).to_h { |i| [start + i, ((Math.sin(i / 9.0) + 1) * 4 + (i % 7 < 5 ? 3 : 0)).round] }
    ax.calendar_heatmap(counts)
    ax.title = "Commits in 2025"
    fig
  RUBY

  # ----------------------------------------------------------------- Parts of a whole

  recipe "pie", "Pie chart", "Parts of a whole", "Few parts, clearly different.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    ax.pie({ "Rent" => 45, "Salaries" => 35, "Tools" => 12, "Other" => 8 })
    ax.title = "Monthly costs"
    fig
  RUBY

  recipe "donut", "Donut chart", "Parts of a whole", "A pie with the centre removed.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    ax.pie({ "UPI" => 62, "Cards" => 21, "Net banking" => 11, "Wallets" => 6 }, donut: 0.55)
    ax.title = "Payments by method"
    fig
  RUBY

  recipe "treemap", "Treemap", "Parts of a whole", "Nested rectangles sized by value.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    ax.treemap({ "Compute" => 420, "Storage" => 180, "Network" => 90, "Database" => 160, "Support" => 40, "Other" => 25 })
    ax.title = "Cloud spend"
    fig
  RUBY

  recipe "waterfall", "Waterfall", "Parts of a whole", "How a starting value becomes an ending value.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.waterfall({ "Opening" => 120, "New" => 45, "Expansion" => 18, "Churn" => -22, "Contraction" => -8 },
                 start_is_total: true, total_label: "Closing")
    ax.title = "ARR bridge (£ thousand)"
    fig
  RUBY

  recipe "funnel", "Funnel", "Parts of a whole", "Conversion through stages.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.funnel({ "Visited" => 10_000, "Signed up" => 2_400, "Activated" => 1_300, "Paid" => 420 })
    fig
  RUBY


  # ------------------------------------------------------------------ Time and dates

  recipe "dates", "Dates on the x axis", "Time and dates", "Ticks adapt to the span: days, months or years.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    start = Date.new(2025, 1, 1)
    days = (0...120).map { |i| start + i }
    ax.plot(days, days.each_index.map { |i| 100 + i * 0.8 + 10 * Math.sin(i / 7.0) })
    ax.title = "Daily orders"
    fig
  RUBY

  recipe "times", "Hours within a day", "Time and dates", "Time-of-day ticks.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    t0 = Time.utc(2025, 6, 1)
    ts = (0...96).map { |i| t0 + i * 900 }
    ax.plot(ts, ts.each_index.map { |i| 20 + 15 * Math.sin((i - 30) / 96.0 * 2 * Math::PI).clamp(-0.2, 1) })
    ax.title = "Requests per minute"
    fig
  RUBY

  recipe "fiscal-quarters", "Fiscal quarters", "Time and dates", "April-March years (Japan, the UK, India) with Q1 FY26 labels.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    months = (0...24).map { |i| Date.new(2024, 4, 1) >> i }
    ax.plot(months, months.each_index.map { |i| 40 + i * 2 + (i % 3) * 4 })
    ax.fiscal_year_start = 4
    ax.title = "Monthly revenue (¥ million)"
    fig
  RUBY

  recipe "candlestick", "Candlesticks", "Time and dates", "Open, high, low and close per period.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(20)
    open = [100.0]
    19.times { open << open.last + rng.rand * 6 - 3 }
    close = open.map { |o| o + rng.rand * 6 - 3 }
    high = open.zip(close).map { |o, c| [o, c].max + rng.rand * 2 }
    low = open.zip(close).map { |o, c| [o, c].min - rng.rand * 2 }
    ax.candlestick(open, high, low, close)
    ax.title = "Share price"
    fig
  RUBY

  recipe "forecast", "Forecast with bands", "Time and dates", "Holt-Winters projection with an interval.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    y = (0...36).map { |i| 100 + i * 2 + 12 * Math.sin(i * Math::PI / 6) }
    ax.forecast((1..36).to_a, y, horizon: 12, season: 12)
    ax.title = "Monthly demand, next year forecast"
    fig
  RUBY

  recipe "anomalies", "Anomalies in a series", "Time and dates", "Points far from the local trend are marked.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    y = (0...90).map { |i| 50 + i * 0.3 + 4 * Math.sin(i / 5.0) }
    y[30] += 25
    y[71] -= 22
    ax.anomalies((1..90).to_a, y)
    ax.title = "Checkout latency"
    fig
  RUBY

  recipe "fan-chart", "Fan chart", "Time and dates", "Percentile bands around a median projection.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    t = (0..12).to_a
    ax.fan_chart(t, p50: t.map { |i| 100 + 4 * i }, p10: t.map { |i| 100 + 2 * i - i * 1.5 },
                    p90: t.map { |i| 100 + 6 * i + i * 1.5 }, p25: t.map { |i| 100 + 3 * i - i * 0.5 },
                    p75: t.map { |i| 100 + 5 * i + i * 0.5 })
    ax.title = "Cash runway scenarios"
    fig
  RUBY

  recipe "event-spans", "Shaded periods", "Time and dates", "Mark campaigns or incidents on a series.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.plot((1..60).to_a, (1..60).map { |d| 200 + d * 2 + (d.between?(20, 27) ? 60 : 0) })
    ax.axvspan(20, 27, alpha: 0.15, label: "Diwali sale")
    ax.axvline(45, linestyle: :dashed, label: "Price change")
    ax.legend
    fig
  RUBY

  # --------------------------------------------------------- Layout, axes and scales

  recipe "subplots-grid", "A grid of subplots", "Layout, axes and scales", "Rows and columns of charts.", <<~RUBY
    fig, axes = Rbplot.subplots(2, 2, figsize: [7, 5])
    x = (0..20).map { |i| i / 2.0 }
    axes[0][0].plot(x, x.map { |v| Math.sin(v) })
    axes[0][1].bar(%w[a b c], [3, 5, 2])
    axes[1][0].scatter(x, x.map { |v| Math.cos(v) })
    axes[1][1].hist(x.map { |v| v * v }, bins: 8)
    fig.suptitle("Four views")
    fig
  RUBY

  recipe "shared-axes", "Shared x axis", "Layout, axes and scales", "Stacked charts that zoom and read together.", <<~RUBY
    fig, axes = Rbplot.subplots(2, 1, figsize: [6, 4.5], sharex: true)
    days = (1..30).to_a
    axes[0].plot(days, days.map { |d| 500 + d * 12 })
    axes[0].title = "Visitors"
    axes[1].bar(days, days.map { |d| 20 + (d % 7) * 3 })
    axes[1].title = "Orders"
    fig
  RUBY

  recipe "twin-axes", "Two y axes", "Layout, axes and scales", "Different units on the left and right.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    months = (1..12).to_a
    ax.bar(months, [12, 14, 18, 22, 27, 31, 33, 32, 28, 22, 16, 13], alpha: 0.6)
    ax.ylabel = "Temperature (°C)"
    right = ax.twinx
    right.plot(months, [20, 18, 15, 8, 30, 160, 280, 250, 170, 60, 15, 10], color: "#1d4ed8")
    right.ylabel = "Rainfall (mm)"
    fig
  RUBY

  recipe "log-log", "Log-log scale", "Layout, axes and scales", "Power laws become straight lines.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    x = (1..50).map { |i| i * 20 }
    ax.scatter(x, x.map { |v| 3 * v**1.5 })
    ax.set_xscale(:log)
    ax.set_yscale(:log)
    ax.title = "Cost grows faster than users"
    fig
  RUBY

  recipe "axis-limits", "Axis limits and ticks", "Layout, axes and scales", "Choose the range and tick positions.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.plot((0..100).to_a, (0..100).map { |v| v**0.5 * 10 })
    ax.set_xlim(0, 100)
    ax.set_ylim(0, 120)
    ax.set_xticks([0, 25, 50, 75, 100])
    fig
  RUBY

  recipe "inset", "Inset axes", "Layout, axes and scales", "A zoomed view inside the main chart.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    x = (0..200).map { |i| i / 10.0 }
    ax.plot(x, x.map { |v| Math.sin(v) * Math.exp(-v / 8) })
    inset = ax.inset_axes([0.55, 0.55, 0.4, 0.35])
    inset.plot(x.first(30), x.first(30).map { |v| Math.sin(v) * Math.exp(-v / 8) })
    fig
  RUBY

  recipe "polar", "Polar line", "Layout, axes and scales", "Angle and radius.", <<~RUBY
    fig = Rbplot.figure(figsize: [5, 5])
    ax = fig.add_subplot(1, 1, 1, projection: :polar)
    t = (0..200).map { |i| i * Math::PI / 50 }
    ax.plot(t, t.map { |a| 1 + 0.5 * Math.cos(5 * a) })
    fig
  RUBY

  recipe "radar", "Radar chart", "Layout, axes and scales", "Profiles across several measures.", <<~RUBY
    fig = Rbplot.figure(figsize: [5, 5])
    ax = fig.add_subplot(1, 1, 1, projection: :polar)
    angles = (0..5).map { |i| i * 2 * Math::PI / 5 }
    ax.fill(angles, [4, 3, 5, 2, 4, 4], alpha: 0.3, label: "Team A")
    ax.fill(angles, [3, 5, 2, 4, 3, 3], alpha: 0.3, label: "Team B")
    ax.legend
    fig
  RUBY

  recipe "currency-axis", "Currency and percent axes", "Layout, axes and scales", "Formatters for money and shares.", <<~RUBY
    fig, axes = Rbplot.subplots(1, 2, figsize: [8, 3.2])
    axes[0].bar(%w[Q1 Q2 Q3 Q4], [1_250_000, 1_820_000, 2_400_000, 3_100_000])
    axes[0].yformatter = :currency
    axes[1].plot([1, 2, 3, 4], [0.12, 0.18, 0.21, 0.26])
    axes[1].yformatter = :percent
    fig
  RUBY

  # ---------------------------------------------------------------- Text and annotation

  recipe "annotate", "Annotate a point", "Text and annotation", "An arrow and a note at a key value.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    y = [5, 7, 6, 9, 14, 12, 13]
    ax.plot((1..7).to_a, y)
    ax.annotate("Launch", xy: [5, 14], xytext: [3, 13])
    fig
  RUBY

  recipe "reference-lines", "Targets and thresholds", "Text and annotation", "Horizontal lines and bands for context.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.plot((1..20).to_a, (1..20).map { |d| 92 + Math.sin(d) * 4 })
    ax.axhspan(95, 100, alpha: 0.12, label: "Target band")
    ax.axhline(95, linestyle: :dashed, label: "SLO")
    ax.set_ylim(85, 100)
    ax.legend
    fig
  RUBY

  recipe "titles", "Title, subtitle and caption", "Text and annotation", "Say what the chart shows and where the data came from.", <<~RUBY
    fig = Rbplot.figure(figsize: [6, 3.8], title: "Exports doubled in five years",
                        subtitle: "Software services, US$ billion", caption: "Source: illustrative data")
    ax = fig.add_subplot
    ax.bar((2020..2025).map(&:to_s), [100, 120, 140, 160, 185, 205])
    fig
  RUBY


  recipe "math-text", "Math in labels", "Text and annotation", "Superscripts and Greek letters.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    x = (1..20).to_a
    ax.plot(x, x.map { |v| v**2 }, label: "x^2")
    ax.plot(x, x.map { |v| 10 * Math.sqrt(v) }, label: "\\\\sigma \\\\sqrt{x}")
    ax.xlabel = "x"
    ax.legend
    fig
  RUBY

  # -------------------------------------------------------------- Statistics and models

  recipe "coefficients", "Coefficient plot", "Statistics and models", "Estimates and confidence intervals.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.coefplot({ "Tenure" => [0.42, 0.08], "Seats" => [0.31, 0.12], "Support tickets" => [-0.25, 0.09], "Region: South" => [0.05, 0.11] })
    ax.title = "Drivers of renewal (log odds)"
    fig
  RUBY

  recipe "forest", "Forest plot", "Statistics and models", "Study effects and the pooled estimate.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    ax.forestplot({ "Trial A" => [0.82, 0.12], "Trial B" => [0.91, 0.08], "Trial C" => [0.74, 0.15], "Trial D" => [0.88, 0.1] }, null: 1.0)
    ax.title = "Hazard ratio"
    fig
  RUBY

  recipe "survival", "Kaplan-Meier curves", "Statistics and models", "Survival by group with confidence bands.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(21)
    durations = Array.new(120) { |i| (-Math.log(1 - rng.rand) * (i.even? ? 14 : 22)).ceil }
    events = Array.new(120) { rng.rand > 0.2 }
    ax.kaplan_meier(durations, events, groups: Array.new(120) { |i| i.even? ? "Monthly" : "Annual" })
    ax.title = "Customer retention (months)"
    fig
  RUBY

  recipe "bland-altman", "Bland-Altman plot", "Statistics and models", "Agreement between two measurement methods.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    rng = Random.new(22)
    a = Array.new(60) { 80 + rng.rand * 60 }
    ax.bland_altman(a, a.map { |v| v + rng.rand * 6 - 2 })
    fig
  RUBY

  recipe "residuals", "Residual plot", "Statistics and models", "Check a linear fit for structure.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    x = (1..40).to_a
    ax.residplot(x, x.map { |v| 2 * v + 0.05 * v**2 })
    fig
  RUBY

  recipe "roc", "ROC curve", "Statistics and models", "True and false positive rates with the AUC.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    rng = Random.new(23)
    truth = Array.new(300) { rng.rand < 0.4 ? 1 : 0 }
    ax.roc_curve(truth, truth.map { |t| t * 0.35 + rng.rand * 0.65 })
    fig
  RUBY

  recipe "precision-recall", "Precision-recall curve", "Statistics and models", "For imbalanced classes.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 4])
    rng = Random.new(24)
    truth = Array.new(400) { rng.rand < 0.1 ? 1 : 0 }
    ax.pr_curve(truth, truth.map { |t| t * 0.4 + rng.rand * 0.6 })
    fig
  RUBY

  recipe "error-bars", "Points with error bars", "Statistics and models", "Measurements with uncertainty on both axes.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    ax.errorbar([1, 2, 3, 4, 5], [2.1, 3.9, 6.2, 7.8, 10.1], yerr: [0.3, 0.4, 0.3, 0.5, 0.4],
                xerr: [0.1, 0.1, 0.2, 0.1, 0.2], marker: :circle, capsize: 3)
    fig
  RUBY

  recipe "cohort", "Retention cohorts", "Statistics and models", "Share of each signup cohort still active.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4])
    cohorts = %w[Jan Feb Mar Apr May].each_with_index.to_h do |m, i|
      [m, (0...(6 - i)).map { |k| (100 * (0.82 + i * 0.012)**k).round(1) }]
    end
    ax.cohort_heatmap(cohorts)
    fig
  RUBY

  # ------------------------------------------------------------------------------- Maps

  recipe "world-choropleth", "World choropleth", "Maps", "Countries coloured by value, by name or ISO code.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [7, 3.8])
    ax.choropleth({ "India" => 7.2, "China" => 4.8, "USA" => 2.5, "Brazil" => 2.9, "Germany" => 0.3, "Nigeria" => 3.1,
                    "Indonesia" => 5.0, "Mexico" => 1.5, "Japan" => 0.6, "Australia" => 1.8 }, colorbar_label: "GDP growth (%)")
    fig
  RUBY

  recipe "india-states", "Indian states", "Maps", "Official boundaries with worldview: :ind.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 5.5])
    ax.choropleth({ "Kerala" => 96, "Mizoram" => 91, "Goa" => 89, "Maharashtra" => 84, "Tamil Nadu" => 82,
                    "Gujarat" => 79, "Uttar Pradesh" => 73, "Bihar" => 70, "Rajasthan" => 67 },
                  map: :india, worldview: :ind, cmap: :greens, colorbar_label: "Literacy (%)")
    fig
  RUBY

  recipe "points-on-map", "Points on a map", "Maps", "Longitude and latitude over a basemap.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [7, 3.8])
    ax.geo_scatter([-74.0, -0.1, 139.7, 77.2, 151.2, -46.6], [40.7, 51.5, 35.7, 28.6, -33.9, -23.5], basemap: true, size: 6)
    ax.title = "Offices"
    fig
  RUBY

  recipe "dot-density", "Dot density map", "Maps", "One dot per half a million people.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 5.5])
    ax.dot_density({ "California" => 39e6, "Texas" => 30e6, "Florida" => 22e6, "New York" => 19.6e6,
                     "Pennsylvania" => 13e6, "Illinois" => 12.5e6, "Ohio" => 11.8e6, "Georgia" => 11e6 }, map: :usa, per: 0.5e6)
    ax.title = "One dot per 500,000 people"
    fig
  RUBY

  recipe "cartogram", "Dorling cartogram", "Maps", "Circles sized by population, near their country.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [7, 3.8])
    ax.cartogram({ "China" => 1410, "India" => 1430, "USA" => 335, "Indonesia" => 277, "Pakistan" => 240,
                   "Nigeria" => 223, "Brazil" => 216, "Bangladesh" => 173, "Russia" => 144, "Mexico" => 128 })
    ax.title = "Population (millions)"
    fig
  RUBY

  recipe "geo-hexbin", "Hexbin map", "Maps", "Many locations binned on a map.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 5.5])
    rng = Random.new(25)
    cities = [[-74.0, 40.7], [-87.6, 41.9], [-118.2, 34.1], [-95.4, 29.8], [-122.4, 37.8], [-84.4, 33.7], [-104.9, 39.7]]
    pts = Array.new(900) { c = cities[rng.rand(cities.length)]; [c[0] + (rng.rand - 0.5) * 7, c[1] + (rng.rand - 0.5) * 5] }
    ax.geo_hexbin(pts.map(&:first), pts.map(&:last), map: :usa, gridsize: 18)
    ax.title = "Store locations"
    fig
  RUBY

  # ------------------------------------------------------------------ Flows and networks

  recipe "sankey", "Sankey diagram", "Flows and networks", "Flows between stages, widths by volume.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [7, 4])
    ax.sankey([["Ads", "Trial", 400], ["Search", "Trial", 650], ["Referral", "Trial", 200],
               ["Trial", "Paid", 380], ["Trial", "Churned", 870]])
    fig
  RUBY

  recipe "network", "Network graph", "Flows and networks", "Nodes coloured by community, sized by degree.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 4.5])
    ax.network([%w[api db], %w[api cache], %w[web api], %w[worker db], %w[worker queue], %w[api queue],
                %w[admin api], %w[search db], %w[web search]])
    fig
  RUBY


  # --------------------------------------------------------------------------------- 3D

  recipe "surface", "3D surface", "3D", "A shaded surface with a colormap.", <<~RUBY
    fig = Rbplot.figure(figsize: [6, 4.5])
    ax = fig.add_subplot(1, 1, 1, projection: :"3d")
    xs = (0..24).map { |i| -3 + i * 0.25 }
    z = xs.map { |y| xs.map { |x| Math.sin(Math.sqrt(x**2 + y**2)) } }
    ax.plot_surface(xs, xs, z, cmap: :viridis)
    fig
  RUBY

  recipe "wireframe", "3D wireframe", "3D", "The same surface as a mesh.", <<~RUBY
    fig = Rbplot.figure(figsize: [6, 4.5])
    ax = fig.add_subplot(1, 1, 1, projection: :"3d")
    xs = (0..20).map { |i| -2 + i * 0.2 }
    z = xs.map { |y| xs.map { |x| x * Math.exp(-x**2 - y**2) } }
    ax.plot_wireframe(xs, xs, z)
    fig
  RUBY

  recipe "scatter-3d", "3D scatter", "3D", "Three measures, depth-shaded.", <<~RUBY
    fig = Rbplot.figure(figsize: [6, 4.5])
    ax = fig.add_subplot(1, 1, 1, projection: :"3d")
    rng = Random.new(26)
    x = Array.new(150) { rng.rand * 4 }
    y = Array.new(150) { rng.rand * 4 }
    ax.scatter3d(x, y, x.zip(y).map { |a, b| a * b / 4 + rng.rand })
    fig
  RUBY


  # ---------------------------------------------------------------------------- Business

  recipe "bullet", "Bullet charts", "Business", "Actual against target with qualitative ranges.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3])
    ax.bullet([{ label: "Revenue", value: 270, target: 250, ranges: [150, 225, 300] },
               { label: "Profit", value: 22, target: 26, ranges: [20, 25, 30] },
               { label: "NPS", value: 41, target: 45, ranges: [20, 40, 60] }])
    fig
  RUBY

  recipe "kpi-grid", "KPI dashboard", "Business", "Small charts arranged as a dashboard.", <<~RUBY
    fig, axes = Rbplot.subplots(2, 2, figsize: [8, 5])
    months = %w[Jul Aug Sep Oct Nov Dec]
    axes[0][0].plot(months, [42, 45, 49, 52, 58, 61]); axes[0][0].title = "MRR ($ thousand)"
    axes[0][1].bar(months, [120, 132, 128, 140, 151, 160]); axes[0][1].title = "New customers"
    axes[1][0].plot(months, [2.1, 2.0, 1.8, 1.9, 1.6, 1.5]); axes[1][0].title = "Churn (%)"
    axes[1][1].funnel({ "Leads" => 900, "Demos" => 300, "Won" => 90 }); axes[1][1].title = "Pipeline"
    fig
  RUBY


  recipe "pareto", "Pareto chart", "Business", "Sorted bars with the cumulative share.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5])
    causes = { "Late delivery" => 120, "Damaged" => 70, "Wrong item" => 40, "Billing" => 25, "Other" => 15 }
    ax.bar(causes.keys, causes.values)
    right = ax.twinx
    total = causes.values.sum.to_f
    right.plot(causes.keys, causes.values.each_with_object([]) { |v, acc| acc << (acc.last || 0) + v }.map { |v| v / total }, marker: :circle)
    right.yformatter = :percent
    ax.title = "Complaints by cause"
    fig
  RUBY

  recipe "dark-theme", "Dark theme", "Business", "The same chart on the dark theme.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [6, 3.5], theme: :dark)
    ax.plot((1..12).to_a, [3, 4, 6, 5, 7, 9, 8, 11, 12, 14, 13, 16], label: "This year")
    ax.plot((1..12).to_a, [2, 3, 4, 4, 5, 6, 6, 8, 8, 9, 10, 11], label: "Last year")
    ax.legend
    fig
  RUBY

  recipe "publication", "Publication theme", "Business", "Serif type and thin lines for print.", <<~RUBY
    fig, ax = Rbplot.subplots(figsize: [5, 3.5], theme: :publication)
    x = (0..50).map { |i| i / 10.0 }
    ax.plot(x, x.map { |v| Math.exp(-v) * Math.cos(3 * v) }, label: "damped")
    ax.xlabel = "time (s)"
    ax.ylabel = "amplitude"
    fig
  RUBY
end
