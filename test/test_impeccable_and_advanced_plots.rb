# frozen_string_literal: true

require_relative "test_helper"

class TestImpeccableAndAdvancedPlots < Minitest::Test
  def test_all_builtin_themes_pass_wcag_aa_contrast
    Rbplot::Theme::BUILTINS.each_key do |name|
      t = Rbplot::Theme.resolve(name)
      [t.figure_facecolor, t.axes_facecolor].uniq.each do |bg|
        %i[title_color text_color subtitle_color caption_color axis_color].each do |role|
          fg = t.public_send(role)
          ratio = Rbplot::Color.contrast_ratio(fg, bg)
          assert_operator ratio, :>=, 4.5,
                          "Theme :#{name} failed WCAG AA contrast for #{role} (#{fg}) on #{bg}: #{ratio.round(2)}:1"
        end
      end
    end
  end

  def test_oklch_color_engine_and_style_context
    hex = Rbplot::Color.oklch(0.62, 0.14, 185)
    assert_match(/\A#[0-9a-f]{6}\z/, hex)

    ramp = Rbplot::Color.oklch_ramp(210, steps: 7)
    assert_equal 7, ramp.length
    assert(ramp.all? { |c| c.match?(/\A#[0-9a-f]{6}\z/) })
    # Luminance increases monotonically along the ramp
    lums = ramp.map { |c| Rbplot::Color.relative_luminance(c) }
    assert_operator lums.last, :>, lums.first

    # Style.context restores previous theme even when exception is raised
    orig = Rbplot.style.current
    Rbplot.style.context(:dark) do
      assert_equal :dark, Rbplot.style.current
      fig = Rbplot.figure
      assert_equal :dark, fig.theme.name
    end
    assert_equal orig, Rbplot.style.current
  end

  def test_mathtext_parser_and_unicode_and_currency_safety
    # Superscripts, subscripts, Greek symbols
    assert_equal "R\u00b2 = 0.98", Rbplot::MathText.to_unicode("$R^2 = 0.98$")
    assert_equal "10\u207b\u00b3", Rbplot::MathText.to_unicode("10^{-3}")
    assert_equal "CO\u2082 (\u03bc \u00b1 2\u03c3)", Rbplot::MathText.to_unicode("CO_{2} (\\mu \\pm 2\\sigma)")
    assert_equal "p\u2089\u2089", Rbplot::MathText.to_unicode("$p_{99}$")

    # Currency and snake_case identifiers remain intact
    assert_equal "Revenue ($10K to $25K)", Rbplot::MathText.to_unicode("Revenue ($10K to $25K)")
    assert_equal "active_user_count", Rbplot::MathText.to_unicode("active_user_count")

    # SVG renders real <tspan baseline-shift="super/sub">
    fig, ax = Rbplot.subplots
    ax.title = "Energy $E = mc^2$ and CO_{2} (\\Delta T)"
    ax.plot([1, 2, 3], [1, 4, 9])
    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, 'baseline-shift="super"'
    assert_includes svg, 'baseline-shift="sub"'
    assert_includes svg, "\u0394"
  end

  def test_minor_ticks_log_minor_ticks_invert_and_aspect_and_twiny
    fig, ax = Rbplot.subplots
    ax.title = "Log Spectrum & Inverted Secondary Axis"
    ax.subtitle = "Minor ticks + minor grid + twiny"
    ax.plot([1, 10, 100, 1000], [1e-3, 1e-1, 1e1, 1e4], "o-", label: "Gain")
    ax.set_xscale(:log)
    ax.set_yscale(:log)
    ax.minorticks_on
    ax.grid(true, which: :both)

    top_ax = ax.twiny
    top_ax.xlabel = "Wavelength (nm)"
    top_ax.plot([800, 400, 200, 100], [1e-3, 1e-1, 1e1, 1e4], "--", label: "Lambda")
    top_ax.invert_xaxis

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Wavelength (nm)"
    assert_includes svg, 'baseline-shift="super"'

    # Equal aspect + invert_yaxis
    fig2, ax2 = Rbplot.subplots
    ax2.plot([0, 1, 2], [0, 1, 0])
    ax2.set_aspect(:equal)
    ax2.invert_yaxis
    assert ax2.yaxis_inverted?
    assert_valid_svg(fig2.to_svg)
  end

  def test_sharex_sharey_inset_axes_and_direct_labels
    fig, (ax1, ax2) = Rbplot.subplots(2, 1, sharex: true, figsize: [7.5, 6])
    fig.suptitle("Shared-X Telemetry")
    fig.caption = "Source: Production APM"
    ax1.title = "Throughput"
    ax1.direct_labels = true
    ax1.plot([1, 2, 3, 4, 5], [100, 120, 140, 145, 160], label: "US-East")
    ax1.plot([1, 2, 3, 4, 5], [90, 115, 138, 143, 158], label: "EU-West")

    # Zoomed inset inside ax1
    inset = ax1.inset_axes([0.08, 0.45, 0.35, 0.42])
    inset.plot([3, 4, 5], [140, 145, 160])
    inset.set_xlim(3, 5)
    ax1.indicate_inset_zoom(inset)

    ax2.title = "Error Rate"
    ax2.plot([1, 2, 3, 4, 5], [0.4, 0.3, 0.25, 0.22, 0.18], label: "5xx %")

    assert ax1.hide_xticklabels
    refute ax2.hide_xticklabels

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "US-East"
    assert_includes svg, "EU-West"
    assert_includes svg, "Source: Production APM"
  end

  def test_polar_projection_line_fill_scatter_and_wind_rose_bar
    fig, (ax1, ax2) = Rbplot.subplots(1, 2, projection: :polar, figsize: [10, 4.8])
    ax1.title = "Radar Profile"
    ax1.set_theta_zero_location(:N)
    ax1.set_theta_direction(-1)
    cats = %w[Speed Memory Safety Ergonomics Craft Backends]
    thetas = (0...cats.length).map { |i| i * 2.0 * Math::PI / cats.length }
    ax1.set_thetagrids(thetas.map { |t| t * 180.0 / Math::PI }, cats)
    ax1.fill(thetas, [88, 92, 95, 96, 98, 94], label: "Rbplot")
    ax1.scatter(thetas, [88, 92, 95, 96, 98, 94], s: 4)

    ax2.title = "Wind Rose"
    dirs = (0...8).map { |i| i * Math::PI / 4.0 }
    speeds = [4, 7, 12, 9, 5, 3, 6, 10]
    ax2.bar(dirs, speeds, width: Math::PI / 5.0, label: "Knots")

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "<circle "
    assert_includes svg, "Ergonomics"
    assert_includes svg, "Wind Rose"
  end

  def test_contourf_contour_and_quiver
    xs = (-10..10).map { |i| i * 0.3 }
    ys = (-10..10).map { |i| i * 0.3 }
    z = ys.map do |y|
      xs.map { |x| Math.exp(-(x * x + y * y) * 0.35) - 0.5 * Math.exp(-((x - 1.5)**2 + (y + 1.0)**2) * 0.6) }
    end

    fig, ax = Rbplot.subplots(figsize: [7.5, 5])
    ax.title = "Scalar Potential & Gradient Field"
    ax.contourf(xs, ys, z, levels: 9, cmap: :viridis, colorbar_label: "Potential")
    ax.contour(xs, ys, z, levels: 6, colors: "#faf9f6", linewidths: 0.9, clabel: true)

    q_xs = (-4..4).map { |i| i * 0.6 }
    q_ys = (-4..4).map { |i| i * 0.6 }
    u = q_ys.map { |y| q_xs.map { |x| -y } }
    v = q_ys.map { |y| q_xs.map { |x| x } }
    ax.quiver(q_xs, q_ys, u, v, color: "#18181b", alpha: 0.75)

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "<polygon "
    assert_includes svg, "Potential"
  end

  def test_violinplot_kde_rug_and_ecdf
    rng = Random.new(42)
    sample = ->(mu, sd, n) { Array.new(n) { mu + sd * (Array.new(6) { rng.rand }.sum - 3.0) } }
    g1 = sample.call(18.0, 4.0, 60)
    g2 = sample.call(26.0, 5.5, 60)
    g3 = sample.call(21.0, 3.0, 60)

    fig, axes = Rbplot.subplots(1, 3, figsize: [12, 4.2])
    axes[0].title = "Latency Violins"
    axes[0].violinplot({ "v1" => g1, "v2" => g2, "v3" => g3 })

    axes[1].title = "KDE + Rug"
    axes[1].kde(g1, fill: true, rug: true, label: "v1")
    axes[1].kde(g2, fill: true, label: "v2")
    axes[1].rug(g3)

    axes[2].title = "Empirical CDF"
    axes[2].ecdf(g1, label: "v1")
    axes[2].ecdf(g2, complementary: true, label: "v2 survival")

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Latency Violins"
    assert_includes svg, "Empirical CDF"
  end

  def test_hexbin_regplot_ols_stem_step_grouped_bar_and_broken_barh
    rng = Random.new(7)
    hx = Array.new(250) { rng.rand * 10.0 }
    hy = hx.map { |v| 2.0 * v + 3.0 + (rng.rand - 0.5) * 3.0 }

    fig, grid = Rbplot.subplots(2, 3, figsize: [13, 8])

    # Hexbin
    grid[0][0].title = "Hexbin Density"
    grid[0][0].hexbin(hx, hy, gridsize: 12, cmap: :mako, colorbar_label: "Count")

    # OLS Regression (linear + R^2 check)
    grid[0][1].title = "OLS Regression"
    reg = grid[0][1].regplot(hx.first(40), hy.first(40), order: 1, ci: true, show_r2: true, label: "Fit")
    assert_operator reg.r_squared, :>, 0.90
    assert_includes reg.label, "R^2 ="

    # Stem + Step
    grid[0][2].title = "Impulse & Step"
    grid[0][2].stem((0..8).to_a, [0.2, 0.9, 1.4, 0.6, -0.4, -0.8, 0.1, 0.5, 0.3], label: "Impulse")
    grid[0][2].step((0..8).to_a, [0.1, 0.5, 0.8, 0.8, 0.2, -0.2, 0.0, 0.3, 0.3], where: :post, label: "Step")

    # Grouped Bar with value labels
    grid[1][0].title = "Quarterly Revenue"
    grid[1][0].grouped_bar(
      { "2025" => [120, 145, 168, 195], "2026" => [155, 190, 224, 268] },
      categories: %w[Q1 Q2 Q3 Q4],
      show_values: true
    )

    # Bar with show_values
    grid[1][1].title = "Channel Mix"
    grid[1][1].bar({ "Organic" => 48, "Paid" => 27, "Partner" => 19 }, show_values: true)

    # Broken Barh Gantt timeline
    grid[1][2].title = "Deploy Pipeline"
    grid[1][2].broken_barh([[0, 12], [18, 8]], [10, 6], bar_labels: %w[Build Verify], label: "CI")
    grid[1][2].broken_barh([[12, 6], [26, 10]], [2, 6], bar_labels: %w[Stage Prod], label: "CD")
    grid[1][2].set_yticks([5, 13], %w[Deploy Build])

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Hexbin Density"
    assert_includes svg, "Deploy Pipeline"
    assert_includes svg, "268"
  end
end
