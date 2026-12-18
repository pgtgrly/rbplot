# frozen_string_literal: true

require "minitest/autorun"
require "stringio"
require "rbplot"

class TestStatsMapsNetworks < Minitest::Test
  def noisy_sine(n = 150, seed = 2)
    r = Random.new(seed)
    xs = Array.new(n) { r.rand * 10 }
    ys = xs.map { |x| Math.sin(x) + (r.rand - 0.5) * 0.4 + (r.rand < 0.04 ? 4 : 0) }
    [xs, ys]
  end

  def test_loess_is_robust_to_outliers
    xs, ys = noisy_sine
    gx, gy = Rbplot::Stats.loess(xs, ys, frac: 0.3)
    err = gx.zip(gy).map { |x, y| (y - Math.sin(x)).abs }
    assert_operator err.sum / err.size, :<, 0.15
  end

  def test_bootstrap_band_contains_the_fit_and_is_deterministic
    xs, ys = noisy_sine
    gx, gy = Rbplot::Stats.loess(xs, ys, frac: 0.3, grid: 30)
    band = lambda do
      Rbplot::Stats.bootstrap_band(xs, ys, gx, n: 40, seed: 9) { |bx, by, g| Rbplot::Stats.loess(bx, by, frac: 0.3, iterations: 1, at: g).last }
    end
    lower, upper = band.call
    assert_equal [lower, upper], band.call
    inside = gy.each_index.count { |i| gy[i] >= lower[i] - 0.05 && gy[i] <= upper[i] + 0.05 }
    assert_operator inside, :>=, 27
    assert(upper.zip(lower).all? { |u, l| u - l < 1.0 })
  end

  def test_linear_fit_diagnostics
    fit = Rbplot::Stats.linear_fit([1, 2, 3, 4, 5], [2.1, 3.9, 6.2, 7.8, 10.1])
    assert_in_delta 1.99, fit[:slope], 0.02
    assert_operator fit[:r_squared], :>, 0.99
    assert_operator fit[:p_value], :<, 0.001
    noise = Rbplot::Stats.linear_fit((1..40).to_a, (1..40).map { |i| Math.sin(i * 7.3) })
    assert_operator noise[:p_value], :>, 0.05
  end

  def test_smooth_residplot_and_predict_curve_render
    xs, ys = noisy_sine(80)
    fig, (a, b, c) = Rbplot.subplots(1, 3, figsize: [10, 3])
    a.smooth(xs, ys, frac: 0.4, n_boot: 30)
    b.residplot(xs, ys)
    model = Object.new
    model.define_singleton_method(:predict) { |input| input.map { |row| Math.sin(row[0]) } }
    c.predict_curve(model, [0, 10])
    svg = fig.to_svg
    assert_includes svg, "LOESS"
    assert_includes svg, "Model"
  end

  def test_world_india_usa_choropleths_match_names_and_codes
    _, ax = Rbplot.subplots
    world = ax.choropleth({ "India" => 1428, "CHN" => 1425, "us" => 335, "Atlantis" => 1 })
    assert_equal 3, world.matched
    assert_equal ["atlantis"], world.unmatched
    _, ax2 = Rbplot.subplots
    assert_equal 2, ax2.choropleth({ "Kerala" => 96, "IN-BR" => 70 }, map: :india).matched
    _, ax3 = Rbplot.subplots
    assert_equal 2, ax3.choropleth({ "California" => 39, "TX" => 30 }, map: :usa).matched
  end

  def test_choropleth_from_geojson_with_key
    geo = {
      "type" => "FeatureCollection",
      "features" => [
        { "type" => "Feature", "properties" => { "district" => "North" },
          "geometry" => { "type" => "Polygon", "coordinates" => [[[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]]] } },
        { "type" => "Feature", "properties" => { "district" => "South" },
          "geometry" => { "type" => "Polygon", "coordinates" => [[[0, -1], [1, -1], [1, 0], [0, 0], [0, -1]]] } }
      ]
    }
    fig, ax = Rbplot.subplots
    s = ax.choropleth({ "North" => 1, "South" => 2 }, map: geo, key: "district", projection: :equirectangular)
    assert_equal 2, s.matched
    html = fig.to_interactive_html
    assert_includes html, "North"
    assert_empty fig.critique.issues.select { |i| i.code == :missing_axis_labels }
  end

  def test_projections
    x, y = Rbplot::Geo.project(0, 0, :equal_earth)
    assert_in_delta 0, x, 1e-9
    assert_in_delta 0, y, 1e-9
    _, ym = Rbplot::Geo.project(10, 89, :mercator)
    assert ym.finite?
    assert_raises(Rbplot::InvalidStyleError) { Rbplot.subplots.last.choropleth({}, projection: :orthographic) }
  end

  def test_geo_scatter_with_basemap
    fig, ax = Rbplot.subplots
    ax.geo_scatter([77.2, -74.0], [28.6, 40.7], basemap: true, label: "Cities")
    assert_includes fig.to_svg, "Cities"
  end

  def test_network_layout_communities_and_rendering
    two_cliques = []
    %w[a b c d].combination(2) { |x, y| two_cliques << [x, y] }
    %w[w x y z].combination(2) { |x, y| two_cliques << [x, y] }
    two_cliques << %w[d w]
    fig, ax = Rbplot.subplots
    net = ax.network(two_cliques)
    assert_equal 2, net.communities.values.uniq.size
    assert(net.positions.values.flatten.all? { |v| v.between?(0, 1) })
    assert_equal net.positions, Rbplot.subplots.last.network(two_cliques).positions, "layout is deterministic"
    assert_includes fig.to_svg, ">a<"
    _, ax2 = Rbplot.subplots
    ax2.network({ "web" => %w[api], "api" => %w[db] }, directed: true)
  end

  def test_show_prints_braille_outside_notebooks
    io = StringIO.new
    fig, ax = Rbplot.subplots
    ax.plot([1, 3, 2])
    assert_same fig, fig.show(io: io)
    assert_match(/[\u2800-\u28ff]/, io.string)
  end
end
