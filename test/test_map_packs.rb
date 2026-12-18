# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"

class TestMapPacks < Minitest::Test
  def teardown
    Rbplot.config.reset!
  end

  def area(rings)
    rings.sum do |r|
      s = 0.0
      r.each_cons(2) { |(x1, y1), (x2, y2)| s += x1 * y2 - x2 * y1 }
      (s / 2.0).abs
    end
  end

  def feature(feats, name)
    feats.find { |f| f.name == name } || flunk("no feature #{name}")
  end

  def test_worldviews_listed
    views = Rbplot::Geo.worldviews
    assert_operator views.length, :>=, 30
    assert_equal "India", views["IND"]
    assert_equal "China", views["CHN"]
  end

  def test_india_official_view_extends_ladakh_and_jammu_kashmir
    default = Rbplot::Geo.features(:india)
    official = Rbplot::Geo.features(:india, worldview: :ind)
    assert_equal default.length, official.length
    %w[Ladakh Jammu\ and\ Kashmir].each do |state|
      assert_operator area(feature(official, state).rings), :>, area(feature(default, state).rings) * 1.15, state
    end
    assert_equal feature(default, "Kerala").rings, feature(official, "Kerala").rings
  end

  def test_world_worldview_changes_disputed_borders_only
    default = Rbplot::Geo.features(:world)
    india_view = Rbplot::Geo.features(:world, worldview: "IND")
    assert_operator area(feature(india_view, "India").rings), :>, area(feature(default, "India").rings)
    assert_equal feature(default, "Brazil").name, feature(india_view, "Brazil").name
    assert_equal feature(default, "Kenya").rings, feature(india_view, "Kenya").rings
    # Natural Earth's de facto view has separate Kashmir polygons; national views assign them.
    refute_equal default.length, india_view.length
  end

  def test_config_sets_worldview_for_every_map
    Rbplot.configure { |c| c.worldview = :ind }
    assert_equal Rbplot::Geo.features(:india, worldview: :ind).map(&:rings), Rbplot::Geo.features(:india).map(&:rings)
    assert_equal Rbplot::Geo.features(:india, worldview: :default).map(&:rings),
                 Rbplot.configure { |c| c.worldview = nil }.then { Rbplot::Geo.features(:india).map(&:rings) }
  end

  def test_unknown_worldview_and_detail_are_explained
    err = assert_raises(Rbplot::InvalidStyleError) { Rbplot::Geo.features(:world, worldview: :xyz) }
    assert_match(/ind/, err.message)
    assert_raises(Rbplot::InvalidStyleError) { Rbplot::Geo.features(:world, detail: :huge) }
  end

  def test_choropleth_with_worldview_round_trips_through_spec
    fig, ax = Rbplot.subplots
    ax.choropleth({ "Ladakh" => 77, "Kerala" => 96 }, map: :india, worldview: :ind)
    spec = fig.to_spec
    assert_includes JSON.generate(spec), "worldview"
    norm = ->(svg) { svg.gsub(/rp[0-9a-f]{8}/, "rp") }
    assert_equal norm.call(fig.to_svg), norm.call(Rbplot.from_spec(spec).to_svg)
  end

  def with_pack_dir
    Dir.mktmpdir do |dir|
      old = ENV["RBPLOT_MAPS_PATH"]
      ENV["RBPLOT_MAPS_PATH"] = dir
      Rbplot::Geo.instance_variable_set(:@packs, {})
      yield dir
    ensure
      ENV["RBPLOT_MAPS_PATH"] = old
      Rbplot::Geo.instance_variable_set(:@packs, {})
      Rbplot::Geo.instance_variable_get(:@cache).delete_if { |k, _| k.is_a?(Array) && k[2] == :medium }
    end
  end

  def test_medium_detail_needs_the_pack_and_installs_from_a_mirror
    pack = File.expand_path("../docs/maps/rbplot-maps-medium.json", __dir__)
    skip "medium pack not built" unless File.exist?(pack)

    with_pack_dir do |dir|
      err = assert_raises(Rbplot::InvalidStyleError) { Rbplot::Geo.features(:world, detail: :medium) }
      assert_match(/rbplot maps install medium/, err.message)

      out = StringIO.new
      path = Rbplot::Geo.install_pack(:medium, url: "file://#{pack}", io: out)
      assert_equal File.join(dir, "rbplot-maps-medium.json"), path
      assert Rbplot::Geo.pack_installed?(:medium)
      low = Rbplot::Geo.features(:india)
      medium = Rbplot::Geo.features(:india, detail: :medium, worldview: :ind)
      assert_operator medium.sum { |f| f.rings.sum(&:length) }, :>, low.sum { |f| f.rings.sum(&:length) } * 2
    end
  end

  def test_install_rejects_a_tampered_pack
    with_pack_dir do |dir|
      bad = File.join(dir, "bad.json")
      File.write(bad, '{"format":"rbplot-mappack/1"}')
      err = assert_raises(Rbplot::InvalidDataError) { Rbplot::Geo.install_pack(:medium, url: bad) }
      assert_match(/checksum/, err.message)
      refute Rbplot::Geo.pack_installed?(:medium)
    end
  end

  def test_register_custom_map
    geo = { "type" => "FeatureCollection", "features" => [
      { "type" => "Feature", "properties" => { "ward" => "North" },
        "geometry" => { "type" => "Polygon", "coordinates" => [[[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]]] } }
    ] }
    Rbplot::Geo.register(:wards, geo, key: "ward")
    assert_includes Rbplot::Geo.registered, :wards
    fig, ax = Rbplot.subplots
    s = ax.choropleth({ "North" => 3 }, map: :wards)
    assert_equal 1, s.matched
    assert_includes fig.to_svg, "<polygon"
    assert_raises(Rbplot::InvalidStyleError) { Rbplot::Geo.register(:india, geo) }
  end

  # ------------------------------------------------------------------ shapefiles

  # Writes a minimal polygon shapefile (+ .dbf) for the reader tests.
  def write_shapefile(base, records)
    shp_records = records.map.with_index do |(_, rings), i|
      pts = rings.flatten(1)
      parts = []
      rings.inject(0) { |acc, r| parts << acc; acc + r.length }
      xs = pts.map(&:first)
      ys = pts.map(&:last)
      content = [5].pack("V") + [xs.min, ys.min, xs.max, ys.max].pack("E4") + [rings.length, pts.length].pack("VV") +
                parts.pack("V*") + pts.flatten.pack("E*")
      [i + 1, content.bytesize / 2].pack("NN") + content
    end
    body = shp_records.join
    all = records.flat_map { |_, r| r.flatten(1) }
    header = [9994, 0, 0, 0, 0, 0, (100 + body.bytesize) / 2].pack("N7") + [1000, 5].pack("VV") +
             [all.map(&:first).min, all.map(&:last).min, all.map(&:first).max, all.map(&:last).max, 0, 0, 0, 0].pack("E8")
    File.binwrite("#{base}.shp", header + body)

    fields = [["NAME", "C", 20], ["POP", "N", 10]]
    rec_len = 1 + fields.sum { |f| f[2] }
    dbf = [3, 124, 1, 1, records.length, 32 + 32 * fields.length + 1, rec_len].pack("CCCCVvv") + "\x00" * 20
    fields.each { |n, t, l| dbf << n.ljust(11, "\x00") << t << "\x00" * 4 << [l, 0].pack("CC") << "\x00" * 14 }
    dbf << "\r"
    records.each { |(attrs, _)| dbf << " " << attrs[:name].ljust(20) << attrs[:pop].to_s.rjust(10) }
    dbf << "\x1A"
    File.binwrite("#{base}.dbf", dbf)
    File.write("#{base}.cpg", "UTF-8")
  end

  def square(x, y, s, clockwise: true)
    r = [[x, y], [x, y + s], [x + s, y + s], [x + s, y], [x, y]]
    clockwise ? r : r.reverse
  end

  def test_shapefile_reader_polygons_holes_and_attributes
    Dir.mktmpdir do |dir|
      base = File.join(dir, "zones")
      write_shapefile(base, [
                        [{ name: "Alpha", pop: 120 }, [square(0, 0, 4), square(1, 1, 1, clockwise: false), square(10, 0, 1)]],
                        [{ name: "Béta", pop: 7 }, [square(5, 5, 2)]]
                      ])
      recs = Rbplot::Geo::Shapefile.read("#{base}.shp")
      assert_equal 2, recs.length
      assert_equal({ "NAME" => "Alpha", "POP" => 120 }, recs[0].attributes)
      assert_equal "Béta", recs[1].attributes["NAME"]
      assert_equal 2, recs[0].polygons.length, "outer ring with a hole, plus a second polygon"
      assert_equal 2, recs[0].polygons[0].length

      fig, ax = Rbplot.subplots
      s = ax.choropleth({ "Alpha" => 1, "béta" => 2 }, map: "#{base}.shp", key: "NAME")
      assert_equal 2, s.matched
      assert_includes fig.to_svg, "<polygon"

      gj = Rbplot::Geo.shapefile_to_geojson("#{base}.shp")
      assert_equal "MultiPolygon", gj["features"][0]["geometry"]["type"]
      assert_equal 120, gj["features"][0]["properties"]["POP"]
    end
  end

  def test_shapefile_rejects_other_files
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.shp")
      File.write(path, "not a shapefile" * 10)
      assert_raises(Rbplot::InvalidDataError) { Rbplot::Geo::Shapefile.read(path) }
    end
  end

  def test_cli_maps_commands
    exe = File.expand_path("../exe/rbplot", __dir__)
    out = IO.popen([RbConfig.ruby, exe, "maps", "list"], &:read)
    assert_match(/ind\s+India/, out)
    assert_match(/medium/, out)
  end
end
