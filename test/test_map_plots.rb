# frozen_string_literal: true

require_relative "test_helper"

# Hexbin and dot-density maps, cartograms and slippy-map tiles.
class TestMapPlots < Minitest::Test
  POP = { "Uttar Pradesh" => 241, "Maharashtra" => 126, "Bihar" => 128, "West Bengal" => 100,
          "Madhya Pradesh" => 87, "Rajasthan" => 82, "Tamil Nadu" => 77, "Gujarat" => 71, "Karnataka" => 68,
          "Kerala" => 36, "Delhi" => 21, "Punjab" => 31 }.freeze

  SQUARE = [[0.0, 0.0], [4.0, 0.0], [4.0, 4.0], [0.0, 4.0]].freeze
  HOLE = [[1.0, 1.0], [3.0, 1.0], [3.0, 3.0], [1.0, 3.0]].freeze

  def axes
    Rbplot.figure(width: 640, height: 480).add_subplot
  end

  # --- geometry ------------------------------------------------------------------

  def test_area_centroid_and_holes
    assert_in_delta 16.0, Rbplot::Geo.ring_area(SQUARE), 1e-9
    assert_in_delta 12.0, Rbplot::Geo.rings_area([SQUARE, HOLE]), 1e-9
    assert_equal [2.0, 2.0], Rbplot::Geo.centroid([SQUARE])
    assert Rbplot::Geo.inside?([0.5, 0.5], [SQUARE, HOLE])
    refute Rbplot::Geo.inside?([2.0, 2.0], [SQUARE, HOLE]), "points in a hole are outside"
  end

  def test_random_points_stay_inside_and_are_seeded
    pts = Rbplot::Geo.random_points([SQUARE, HOLE], 300, Random.new(1))
    assert_equal 300, pts.length
    assert(pts.all? { |p| Rbplot::Geo.inside?(p, [SQUARE, HOLE]) })
    assert_equal pts, Rbplot::Geo.random_points([SQUARE, HOLE], 300, Random.new(1))
  end

  # --- tiles -----------------------------------------------------------------------

  def test_tile_maths
    world = Rbplot::Geo.tiles_for([-180, 180, -180, 180], 256)
    assert_equal [[0, 0, 0, -180.0, 180.0, 360.0]], world
    z2 = Rbplot::Geo.tiles_for([-180, 180, -180, 180], 1024)
    assert_equal 16, z2.length
    assert(z2.all? { |t| t[0] == 2 })
    assert_empty Rbplot::Geo.tiles_for([-180, 180, -180, 180], 1e6, limit: 10), "too many tiles: none"
    assert_equal "https://a.example/3/1/2@2x.png",
                 Rbplot::Geo.tile_url("https://{s}.example/{z}/{x}/{y}{r}.png", 3, 1, 2, subdomains: "abc", retina: true)
  end

  def test_tiles_in_svg_with_attribution
    ax = axes
    ax.tiles(:carto_light)
    ax.geo_scatter([72.88, 77.21], [19.07, 28.61])
    svg = ax.figure.to_svg
    assert_includes svg, 'class="rp-tiles"'
    assert_match %r{data-tiles="\{&quot;url&quot;:&quot;https://\{s\}\.basemaps\.cartocdn\.com}, svg
    assert_match %r{xlink:href="https://[abcd]\.basemaps\.cartocdn\.com/light_all/\d+/\d+/\d+\.png"}, svg
    assert_includes svg, "© OpenStreetMap contributors © CARTO"
    assert_valid_svg svg
  end

  def test_tiles_validate_url_and_projection
    assert_raises(Rbplot::InvalidStyleError) { axes.tiles("javascript:alert(1)/{z}/{x}/{y}") }
    assert_raises(Rbplot::InvalidStyleError) { axes.tiles("https://tiles.example/{z}/{x}.png") }
    assert_raises(Rbplot::InvalidStyleError) { axes.tiles(:nope) }
    ax = axes
    ax.choropleth({ "India" => 1 })
    assert_raises(Rbplot::InvalidStyleError) { ax.tiles }
  end

  def test_png_leaves_tiles_out_with_one_warning
    Rbplot::Fonts.instance_variable_get(:@warned).delete(:tiles_static)
    ax = axes
    ax.tiles
    ax.geo_scatter([77.2], [28.6])
    _, err = capture_io { 2.times { ax.figure.to_png } }
    assert_equal 1, err.scan("map tiles appear in SVG").length
  end

  def test_tiles_make_the_webgl_area_zoomable
    ax = axes
    ax.tiles("https://tiles.example/{z}/{x}/{y}.png", attribution: "x")
    html = ax.figure.to_webgl_html
    assert_includes html, "rp-tiles"
    assert_match(/"areas":\[\{"index":0/, html)
  end

  # --- dot density -------------------------------------------------------------------

  def test_dot_density_counts_and_legend
    ax = axes
    artists = ax.dot_density(POP.transform_values { |v| v * 1_000_000 }, map: :india, per: 2_000_000)
    dots = artists.sum { |a| a.x.length }
    expected = POP.values.sum { |v| (v / 2.0).round }
    assert_in_delta expected, dots, expected * 0.02
    assert_equal "1 dot = 2M", artists.first.label
    refute(ax.series.any? { |s| s.respond_to?(:auto_colorbar?) && s.auto_colorbar? }, "the basemap has no colorbar")
    again = axes.dot_density(POP.transform_values { |v| v * 1_000_000 }, map: :india, per: 2_000_000)
    assert_equal artists.first.x, again.first.x, "seeded"
  end

  def test_categorical_dot_density
    data = { "Kerala" => { "Urban" => 16e6, "Rural" => 17e6 }, "Bihar" => { "Urban" => 12e6, "Rural" => 92e6 } }
    artists = axes.dot_density(data, map: :india, per: 1e6, colors: { "Urban" => "#c2410c", "Rural" => "#15803d" })
    assert_equal ["Urban (1 dot = 1M)", "Rural (1 dot = 1M)"], artists.map(&:label)
    assert_raises(Rbplot::InvalidDataError) { axes.dot_density(data, map: :india, per: 0) }
  end

  # --- cartograms ----------------------------------------------------------------------

  def test_dorling_circles_scale_with_value_and_do_not_overlap
    c = axes.cartogram(POP, map: :india)
    shapes = c.shapes.select { |s| s[:radius] }
    up = shapes.find { |s| s[:name] == "Uttar Pradesh" }
    kerala = shapes.find { |s| s[:name] == "Kerala" }
    assert_in_delta Math.sqrt(241.0 / 36), up[:radius] / kerala[:radius], 1e-9
    shapes.combination(2).each do |a, b|
      d = Math.hypot(a[:pos][0] - b[:pos][0], a[:pos][1] - b[:pos][1])
      assert_operator d, :>=, (a[:radius] + b[:radius]) * 0.97, "#{a[:name]} overlaps #{b[:name]}"
    end
  end

  def test_noncontiguous_shrinks_in_place
    c = axes.cartogram(POP, map: :india, kind: :noncontiguous)
    shapes = c.shapes.select { |s| s[:value] }
    shapes.each do |s|
      ratio = Rbplot::Geo.rings_area(s[:scaled]) / s[:area]
      assert_operator ratio, :<=, 1.0 + 1e-9
    end
    assert(shapes.any? { |s| (Rbplot::Geo.rings_area(s[:scaled]) / s[:area] - 1.0).abs < 1e-9 }, "dense regions keep their size")
    assert_raises(Rbplot::InvalidStyleError) { axes.cartogram(POP, map: :india, kind: :spiral) }
  end

  def test_cartogram_colours_by_a_second_value
    growth = POP.transform_values { |v| v % 7 }
    c = axes.cartogram(POP, map: :india, color: growth, cmap: :rdbu)
    assert_equal growth.values.min.to_f, c.vmin
    assert_equal growth.values.max.to_f, c.vmax
  end

  # --- hexbin ---------------------------------------------------------------------------

  def test_geo_hexbin_uses_a_regular_lattice
    rng = Random.new(2)
    lons = Array.new(500) { 72 + rng.rand * 10 }
    lats = Array.new(500) { 15 + rng.rand * 10 }
    ax = axes
    hex = ax.geo_hexbin(lons, lats, map: :india, gridsize: 12)
    ys = hex.bins.values.map { |b| b[:cy] }.uniq.sort
    xs = hex.bins.values.map { |b| b[:cx] }.uniq.sort
    dx = xs.each_cons(2).map { |a, b| b - a }.min
    dy = ys.each_cons(2).map { |a, b| b - a }.min
    # Offset rows put distinct centres dx/2 apart across and dx*sqrt(3)/2 apart down.
    assert_in_delta dx * Math.sqrt(3), dy, 1e-6, "a regular lattice"
    assert_valid_svg ax.figure.to_svg
  end

  # --- specs ----------------------------------------------------------------------------

  def test_map_plots_round_trip_through_the_spec
    fig = Rbplot.figure(width: 640, height: 420)
    fig.add_subplot(1, 2, 1).cartogram(POP, map: :india)
    ax = fig.add_subplot(1, 2, 2)
    ax.tiles("https://tiles.example/{z}/{x}/{y}.png", attribution: "Example")
    ax.geo_scatter([77.2], [28.6])
    spec = JSON.generate(fig.to_spec)
    assert_includes spec, '"cartogram"'
    assert_includes spec, '"tiles"'
    norm = ->(svg) { svg.gsub(/rp\h{8}/, "rpID") }
    assert_equal norm.call(fig.to_svg), norm.call(Rbplot.from_spec(spec).to_svg)
  end
end
