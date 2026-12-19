# frozen_string_literal: true

require_relative "test_helper"
require "rbplot/chartkick"

class TestChartkick < Minitest::Test
  CK = Rbplot::Chartkick
  D0 = Date.new(2026, 1, 1)

  def setup
    @saved_options = CK.options
    CK.options = {}
  end

  def teardown
    CK.options = @saved_options
  end

  def svg_of(html)
    html[%r{<svg .*</svg>}m]
  end

  def texts(html)
    svg_of(html).scan(%r{<text[^>]*>([^<]*)</text>}).flatten
  end

  def builder(type, data, **opts)
    CK::Builder.new(type, data, opts, width: 760, height: 300)
  end

  def axes(type, data, **opts)
    builder(type, data, **opts).figure.axes.first
  end

  def daily(n = 10)
    (0...n).to_h { |i| [D0 + i, 10 + i * 3] }
  end

  # --- output -------------------------------------------------------------------

  def test_every_helper_returns_valid_svg_in_a_wrapper
    charts = {
      line_chart: daily, area_chart: daily, column_chart: { "a" => 1, "b" => 2 }, bar_chart: { "a" => 1, "b" => 2 },
      pie_chart: { "a" => 1, "b" => 2 }, scatter_chart: [[1, 2], [3, 4]],
      geo_chart: { "India" => 3, "Brazil" => 2 }, timeline: [["A", "2026-01-01", "2026-02-01"]]
    }
    charts.each do |name, data|
      html = CK.public_send(name, data, id: "c-#{name}")
      assert html.start_with?(%(<div id="c-#{name}" class="rbplot-chartkick")), name.to_s
      doc = assert_valid_svg(svg_of(html))
      assert doc.root.elements["title"], "#{name} has an SVG <title>"
      REXML::Document.new(html) # the whole snippet is well-formed
    end
  end

  def test_helper_module_numbers_ids_per_view
    view = Object.new.extend(CK::Helper)
    first = view.line_chart(daily)
    second = view.pie_chart({ "a" => 1 })
    assert_includes first, %(id="chart-1")
    assert_includes second, %(id="chart-2")
    assert_includes view.column_chart({ "a" => 1 }, id: "mine"), %(id="mine")
  end

  def test_width_and_height
    html = CK.line_chart(daily, width: "500px", height: "200px")
    assert_includes html, "width: 500px"
    assert_includes html, %(viewBox="0 0 500 200")
    rel = CK.line_chart(daily, height: "400px")
    assert_includes rel, %(viewBox="0 0 #{CK::NOMINAL_WIDTH} 400")
    refute_match(/max-width:\d+px/, svg_of(rel)[0, 300], "relative widths let the SVG fill its container")
    assert_raises(ArgumentError) { CK.line_chart(daily, height: "calc(100px)") }
    assert_raises(ArgumentError) { CK.line_chart(daily, width: "1px;background:red") }
  end

  def test_html_template
    html = CK.line_chart(daily, id: "t", html: '<section id="%{id}" style="height: %{height}; width: 100%">%{loading}</section>')
    assert html.start_with?('<section id="t" style="height: 300px; width: 100%"><svg ')
    assert html.end_with?("</svg></section>")
  end

  # --- data shapes --------------------------------------------------------------

  def test_hash_and_array_of_pairs
    h = axes(:line, { "2026-01-01" => 2, "2026-01-02" => 3 })
    a = axes(:line, [["2026-01-01", 2], ["2026-01-02", 3]])
    [h, a].each do |ax|
      assert_equal 1, ax.series.length
      assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    end
  end

  def test_series_hashes_with_string_or_symbol_keys
    data = [
      { name: "Workout", data: { "2026-01-01" => 3, "2026-01-02" => 4 }, color: "#b00" },
      { "name" => "Call parents", "data" => [["2026-01-01", 5], ["2026-01-02", 3]] }
    ]
    ax = axes(:line, data)
    assert_equal ["Workout", "Call parents"], ax.series.map(&:label)
    assert_equal "#bb0000", ax.series.first.color
    html = CK.line_chart(data)
    assert_includes texts(html), "Workout"
    assert_includes texts(html), "Call parents"
  end

  def test_array_keys_from_group_group_by_day
    data = {}
    { "Free" => 1, "Pro" => 2 }.each do |plan, k|
      (0...5).each { |i| data[[plan, D0 + i]] = k * 10 + i }
    end
    ax = axes(:line, data)
    assert_equal %w[Free Pro], ax.series.map(&:label)
    assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    entries, single = CK::Series.parse(data)
    refute single
    assert_equal [D0, 10], entries.first.data.first
  end

  def test_group_by_day_with_real_dates_and_times
    dates = daily(30)
    ax = axes(:line, dates)
    assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    times = (0...24).to_h { |i| [Time.utc(2026, 1, 1, i), i * 2] }
    ax = axes(:area, times)
    assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    html = CK.line_chart(times)
    assert(texts(html).any? { |t| t.match?(/\d{1,2}:\d{2}|AM|PM|Jan/) }, "time ticks are dates: #{texts(html).inspect}")
    dt = { DateTime.new(2026, 1, 1) => 1, DateTime.new(2026, 1, 2) => 2 }
    assert_kind_of Rbplot::Scale::DateTime, axes(:line, dt).xscale
  end

  def test_time_with_zone_keys
    begin
      require "active_support"
      require "active_support/time"
    rescue LoadError
      skip "ActiveSupport not installed"
    end
    zone = ActiveSupport::TimeZone["America/New_York"]
    data = (0...5).to_h { |i| [zone.local(2026, 3, 1) + i.days, i] }
    ax = axes(:line, data)
    assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    assert_valid_svg(svg_of(CK.line_chart(data)))
  end

  def test_numeric_x_and_string_categories
    ax = axes(:line, { 3 => 1, 1 => 2, 2 => 5 })
    assert_kind_of Rbplot::Scale::Linear, ax.xscale
    assert_equal [1.0, 2.0, 3.0], ax.series.first.x.to_a, "number series are sorted"
    html = CK.line_chart({ "Mon" => 1, "Tue" => 2, "Wed" => 5 })
    assert_equal %w[Mon Tue Wed], texts(html).first(3)
  end

  def test_xtype_and_discrete
    assert_equal "string", CK::Series.detect_xtype(CK::Series.parse(daily).first, no_datetime: true)
    ax = axes(:line, daily(3), discrete: true)
    assert_kind_of Rbplot::Scale::Linear, ax.xscale
    assert_includes texts(CK.line_chart(daily(3), discrete: true)), "Jan 1"
    ax = axes(:line, { "1" => 3, "2" => 4 }, xtype: "number")
    assert_kind_of Rbplot::Scale::Linear, ax.xscale
    ax = axes(:line, { 1_767_225_600 => 3, 1_767_312_000 => 4 }, xtype: "datetime")
    assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    assert_kind_of Rbplot::Scale::Linear, axes(:line, daily(3), xtype: "string").xscale
  end

  def test_missing_values_are_gaps
    data = [{ name: "a", data: { "x" => 1, "y" => 2 } }, { name: "b", data: { "y" => 3, "z" => 4 } }]
    ax = axes(:column, data)
    assert_equal 2, ax.series.length
    assert(ax.series.last.values.first.nan?)
    assert_valid_svg(svg_of(CK.line_chart(data)))
    assert_valid_svg(svg_of(CK.line_chart({ "a" => nil, "b" => "2.5", "c" => 3 })))
  end

  def test_relation_like_data
    rows = Struct.new(:rows) { def to_a = rows }.new([["a", 1], ["b", 2]])
    assert_valid_svg(svg_of(CK.column_chart(rows)))
  end

  # --- options ------------------------------------------------------------------

  def test_prefix_suffix_thousands_round
    f = CK::Format
    assert_equal "$1,234", f.format_value(1234, { prefix: "$", thousands: "," }, axis: true)
    assert_equal "-$5", f.format_value(-5, { prefix: "$", thousands: "," }, axis: true)
    assert_equal "12.5%", f.format_value(12.5, { suffix: "%" }, axis: true)
    assert_equal "1.234,5", f.format_value(1234.5, { thousands: ".", decimal: "," })
    assert_equal "3.14", f.format_value(3.14159, { round: 2 })
    assert_equal "3.1", f.format_value(3.1, { round: 2 })
    assert_equal "3.10", f.format_value(3.1, { round: 2, zeros: true })
    assert_equal "1200", f.format_value(1234, { round: -2 })
    assert_equal "1230", f.format_value(1234, { precision: 3 })
    assert_equal "1.20", f.format_value(1.2, { precision: 3, zeros: true })
    assert_equal "$1,234.50", f.format_value(1234.5, { prefix: "$", thousands: ",", round: 2, zeros: true })
    assert_equal "1234.5678", f.format_value(1234.5678, { round: 2 }, axis: true), "axis ticks are not rounded"
    assert_raises(ArgumentError) { f.format_value(1, { round: 1, precision: 2 }) }
    assert_equal "1.5 KB", f.format_value(1536, { bytes: true })
    assert_equal "2 MB", f.format_value(2_097_152, { bytes: true }, axis: true, byte_scale: 1_048_576)

    html = CK.line_chart(daily, prefix: "$", thousands: ",")
    assert(texts(html).any? { |t| t.start_with?("$") }, texts(html).inspect)
    pct = CK.column_chart({ "a" => 12, "b" => 40 }, suffix: "%")
    assert_includes texts(pct), "40%"
    big = CK.bar_chart({ "a" => 12_000, "b" => 40_000 }, prefix: "$", thousands: ",")
    assert_includes texts(big), "$40,000"
  end

  def test_bytes_axis_steps_in_halves
    html = CK.line_chart({ "a" => 0, "b" => 1.5 * 1_048_576 }, bytes: true, discrete: true)
    assert_includes texts(html), "0.5 MB"
    assert_includes texts(html), "1.5 MB"
    wide = CK.line_chart({ "a" => 0, "b" => 3 * 1_048_576 }, bytes: true, discrete: true)
    assert_equal ["0 MB", "1 MB", "2 MB", "3 MB"], texts(wide).grep(/MB/), "at most ~4 steps"
  end

  def test_data_labels_use_value_rules
    html = CK.column_chart({ "a" => 1234.5, "b" => 99 }, data_labels: true, prefix: "$", thousands: ",", round: 2, zeros: true)
    assert_includes texts(html), "$1,234.50"
  end

  def test_min_max_defaults
    ax = axes(:line, { "a" => 50, "b" => 60 }, discrete: true)
    assert_equal [0.0, nil], ax.ylim, "min defaults to 0 for non-negative data"
    ax = axes(:line, { "a" => -5, "b" => 60 })
    assert_nil ax.ylim[0]
    ax = axes(:line, { "a" => 50, "b" => 60 }, min: nil, max: 80)
    assert_equal [nil, 80.0], ax.ylim
    ax = axes(:line, { "a" => 50, "b" => 60 }, min: 40)
    assert_equal 40.0, ax.ylim[0]
    ax = axes(:bar, { "a" => 50, "b" => 60 }, max: 100)
    assert_equal [0.0, 100.0], ax.xlim
  end

  def test_xmin_xmax
    ax = axes(:line, daily, xmin: "2025-12-01", xmax: "2026-02-01")
    lo, hi = ax.xlim
    assert_in_delta Time.utc(2025, 12, 1).to_f, lo, 1
    assert_in_delta Time.utc(2026, 2, 1).to_f, hi, 1
  end

  def test_stacked_columns_bars_and_areas
    data = [{ name: "A", data: { "x" => 1, "y" => 2 } }, { name: "B", data: { "x" => 3, "y" => 4 } }]
    ax = axes(:column, data, stacked: true)
    a, b = ax.series
    assert_equal a.positions, b.positions
    assert_equal [1.0, 2.0], b.base_offsets
    ax = axes(:column, data)
    refute_equal ax.series[0].positions, ax.series[1].positions, "grouped columns sit side by side"
    ax = axes(:bar, data, stacked: true)
    assert_equal :horizontal, ax.series.first.orientation
    assert_equal [1.0, 2.0], ax.series.last.base_offsets
    ax = axes(:area, data, stacked: true)
    assert_equal [4.0, 6.0], ax.series.last.y1.to_a
  end

  def test_colors_and_series_color
    ax = axes(:line, [{ name: "a", data: { 1 => 2 } }, { name: "b", data: { 1 => 3 }, color: "#123456" }], colors: ["#b00", "#666"])
    assert_equal %w[#bb0000 #123456], ax.series.map(&:color)
    ax = axes(:column, { "a" => 1, "b" => 2 }, colors: ["#b00", "#0b0"])
    assert_equal %w[#bb0000 #00bb00], ax.series.first.color, "single-series columns take one colour per bar"
    pie = axes(:pie, { "a" => 1, "b" => 2 }, colors: ["#b00", "#0b0"])
    assert_equal %w[#bb0000 #00bb00], pie.series.first.colors.first(2)
  end

  def test_legend_positions
    multi = [{ name: "a", data: { 1 => 2 } }, { name: "b", data: { 1 => 3 } }]
    assert_equal :top_inline, axes(:line, multi).send(:resolved_legend_loc)
    refute axes(:line, { 1 => 2 }).instance_variable_get(:@legend_config)[:visible], "single series: no legend"
    assert axes(:line, { 1 => 2 }, label: "Value", legend: true).instance_variable_get(:@legend_config)[:visible]
    { "top" => :top_inline, "bottom" => :bottom, "left" => :upper_left, "right" => :outside_right }.each do |pos, loc|
      assert_equal loc, axes(:line, multi, legend: pos).send(:resolved_legend_loc), pos
      assert_valid_svg(svg_of(CK.line_chart(multi, legend: pos)))
    end
    refute axes(:line, multi, legend: false).instance_variable_get(:@legend_config)[:visible]
    bottom = svg_of(CK.pie_chart({ "Chrome" => 6, "Safari" => 3 }, legend: "bottom"))
    label_y = bottom[/<text[^>]*y="([\d.]+)"[^>]*>Chrome</, 1].to_f
    assert_operator label_y, :>, 250, "bottom legend sits under the chart"
  end

  def test_titles_and_label
    html = CK.line_chart({ 1 => 2, 2 => 3 }, title: "Signups", xtitle: "Day", ytitle: "Count", label: "Users", legend: true)
    %w[Signups Day Count Users].each { |t| assert_includes texts(html), t }
    assert_includes svg_of(html), "<title>Signups</title>"
  end

  def test_donut
    plain = axes(:pie, { "a" => 1, "b" => 2 })
    donut = axes(:pie, { "a" => 1, "b" => 2 }, donut: true)
    assert_equal 0.0, plain.series.first.donut.to_f
    assert_operator donut.series.first.donut.to_f, :>, 0.3
  end

  def test_points_curve_and_dataset
    line = axes(:line, daily(5)).series.first
    assert line.marker, "points shown by default"
    assert line.smooth, "curved by default"
    line = axes(:line, daily(5), points: false, curve: false).series.first
    refute line.marker
    refute line.smooth
    line = axes(:line, daily(5), dataset: { borderWidth: 6, borderDash: [4, 4] }).series.first
    assert_equal 6.0, line.linewidth
    refute_equal :solid, line.linestyle
    s = axes(:line, [{ name: "a", data: daily(5), points: false }, { name: "b", data: daily(5) }]).series
    refute s[0].marker
    assert s[1].marker
  end

  def test_empty_data_messages
    assert_includes CK.line_chart({}), "No data"
    assert_includes CK.pie_chart([], empty: "Nothing yet"), "Nothing yet"
    assert_includes CK.column_chart([{ name: "a", data: {} }], messages: { empty: "Empty!" }), "Empty!"
    refute_includes CK.line_chart({}), "<svg"
  end

  def test_ignored_options_do_not_crash
    html = CK.line_chart(daily, library: { backgroundColor: "#eee" }, adapter: "google", defer: true, code: true,
                                nonce: "abc", content_for: :charts_js, dataset: { pointStyle: "rect" })
    assert_valid_svg(svg_of(html))
  end

  def test_global_options
    CK.options = { height: "220px", colors: ["#b00", "#666"], prefix: "$" }
    html = CK.line_chart({ "a" => 1000, "b" => 2000 })
    assert_includes html, %(viewBox="0 0 #{CK::NOMINAL_WIDTH} 220")
    assert(texts(html).any? { |t| t.start_with?("$") })
    CK.options[:height] = "250px"
    assert_includes CK.line_chart({ "a" => 1 }), " 250\""
    assert_includes CK.line_chart({ "a" => 1 }, height: "100px"), " 100\""
  end

  def test_download_link
    html = CK.line_chart(daily, download: true, id: "dl")
    assert_includes html, %(download="dl.svg")
    assert_includes html, "data:image/svg+xml;base64,"
    named = CK.line_chart(daily, download: { filename: "boom", background: "#ffffff" })
    assert_includes named, %(download="boom.svg")
  end

  def test_interactive_and_png_formats
    assert_includes CK.line_chart(daily, interactive: true), "<script"
    png = CK.line_chart(daily, format: :png)
    assert_includes png, %(<img src="data:image/png;base64,)
    assert_match(/alt="[^"]+"/, png)
  end

  # --- geo and timeline -----------------------------------------------------------

  def test_geo_chart_with_country_names
    ax = axes(:geo, { "United States" => 120, "India" => 95, "Germany" => 33, "UK" => 3 })
    series = ax.series.first
    assert_kind_of Rbplot::Artist::ChoroplethSeries, series
    assert_empty series.unmatched, "Google-style names (United States, UK) match the map"
    html = CK.geo_chart({ "United States" => 120, "India" => 95, "Brazil" => 40 }, title: "Medals")
    assert_valid_svg(svg_of(html))
    assert_includes texts(html), "Medals"
    assert_empty texts(CK.geo_chart({ "India" => 1, "Peru" => 5 }, legend: false)), "legend: false drops the colour scale"
  end

  def test_timeline
    data = [
      ["Washington", "1789-04-29", "1797-03-03"],
      ["Adams", "1797-03-03", "1801-03-03"],
      ["Jefferson", Date.new(1801, 3, 3), Date.new(1809, 3, 3)]
    ]
    ax = axes(:timeline, data)
    assert_equal 3, ax.series.length
    assert_kind_of Rbplot::Scale::DateTime, ax.xscale
    t = texts(CK.timeline(data))
    assert_equal %w[Washington Adams Jefferson], t.select { |s| %w[Washington Adams Jefferson].include?(s) }
    assert(t.any? { |s| s.match?(/\A1[78]\d\d\z/) }, t.inspect)
    four = CK.timeline([["Team", "Design", "2026-01-01", "2026-02-15"], ["Team", "Build", "2026-02-15", "2026-05-01"]])
    assert_includes texts(four), "Build"
  end

  def test_scatter
    ax = axes(:scatter, [[1, 2], [3, 4], ["5", "6"]])
    assert_equal [1.0, 3.0, 5.0], ax.series.first.x.to_a
    multi = axes(:scatter, [{ name: "a", data: [[1, 2]] }, { name: "b", data: [[2, 3]] }])
    assert_equal %w[a b], multi.series.map(&:label)
  end

  # --- safety ---------------------------------------------------------------------

  def test_user_labels_are_escaped
    evil = "<script>alert(1)</script>"
    charts = [
      CK.line_chart([{ name: evil, data: { evil => 1, "b" => 2 } }, { name: "x", data: { "b" => 1 } }], title: evil, xtitle: evil),
      CK.column_chart({ evil => 1 }, ytitle: evil),
      CK.bar_chart({ evil => 1 }),
      CK.pie_chart({ evil => 1, "b" => 2 }),
      CK.timeline([[evil, "2026-01-01", "2026-02-01"]]),
      CK.geo_chart({ evil => 1 }),
      CK.line_chart({}, empty: evil),
      CK.line_chart("/charts/x", loading: evil),
      CK.line_chart(daily, id: %("><script>), download: { filename: %("><script>) })
    ]
    charts.each do |html|
      refute_includes html, "<script>"
      refute_includes html, "</script>"
    end
    assert_includes charts.first, "&lt;script&gt;"
  end

  def test_output_is_html_safe_with_active_support
    begin
      require "active_support"
      require "active_support/core_ext/string/output_safety"
    rescue LoadError
      skip "ActiveSupport not installed"
    end
    assert_predicate CK.line_chart(daily), :html_safe?
    assert_predicate CK.line_chart({}), :html_safe?
  end

  # --- URL data, refresh and JSON ------------------------------------------------

  def test_url_data_source_renders_a_turbo_frame
    html = CK.line_chart("/charts/signups?range=30", id: "u", refresh: 60, loading: "Fetching…", prefix: "$")
    assert_includes html, %(<turbo-frame id="u-data" src="/charts/signups?range=30&amp;#{CK::Remote::PARAM}=)
    assert_includes html, "Fetching…"
    assert_includes html, "f.reload()"
    assert_includes html, ",60000)"
    refute_includes CK.line_chart("/charts/x"), "setInterval"

    token = html[/#{CK::Remote::PARAM}=([^"&]+)/o, 1]
    frame = CK::Remote.frame({ "a" => 1000, "b" => 2000 }, token)
    assert frame.start_with?(%(<turbo-frame id="u-data">))
    svg = svg_of(frame)
    assert_valid_svg(svg)
    assert(texts(frame).any? { |t| t.start_with?("$") }, "options travel in the token")
    assert_nil CK::Remote.frame({ "a" => 1 }, "garbage")
    assert_nil CK::Remote.frame({ "a" => 1 }, nil)
  end

  def test_signed_tokens_reject_tampering
    CK::Remote.secret = "s" * 32
    html = CK.pie_chart("/p", id: "p")
    token = html[/#{CK::Remote::PARAM}=([^"&]+)/o, 1]
    assert_includes token, "."
    assert CK::Remote.frame({ "a" => 1 }, token)
    payload, sig = token.split(".")
    forged = CK::Remote.encode({ "t" => "pie", "i" => "p-data", "w" => "100%", "h" => "300px",
                                 "o" => { "html" => "<script>" } }).split(".").first
    assert_nil CK::Remote.frame({ "a" => 1 }, "#{forged}.#{sig}")
    assert_nil CK::Remote.frame({ "a" => 1 }, payload)
  ensure
    CK::Remote.secret = nil
  end

  def test_controller_helper
    controller = Class.new do
      include Rbplot::Chartkick::ControllerHelper
      attr_reader :rendered, :params

      def initialize(params) = @params = params
      def render(**kw) = @rendered = kw
    end
    c = controller.new({})
    c.render_chartkick({ "a" => 1 })
    assert_equal '[["a",1]]', c.rendered[:json]
    token = CK.line_chart("/x", id: "z")[/#{CK::Remote::PARAM}=([^"&]+)/o, 1]
    c = controller.new({ CK::Remote::PARAM => token })
    c.render_chartkick({ "a" => 1 })
    assert_includes c.rendered[:html], %(<turbo-frame id="z-data">)
    assert_equal false, c.rendered[:layout]
  end

  def test_chart_json_matches_chartkick
    assert_equal '[["a",1]]', CK.chart_json({ "a" => 1 })
    assert_equal '[{"name":"x","data":[["d",1]]},{"name":"y","data":[["d",2]]}]',
                 CK.chart_json({ %w[x d] => 1, %w[y d] => 2 })
    assert_equal '[{"name":"s","data":[["a",1]]}]', CK.chart_json([{ name: "s", data: { "a" => 1 } }])
  end

  # --- installation -----------------------------------------------------------------

  def test_shim_and_real_chartkick_detection
    skip "a Chartkick constant already exists" if defined?(::Chartkick)

    refute CK.real_chartkick?
    CK.define_shim!
    assert_equal CK.options, ::Chartkick.options
    ::Chartkick.options = { height: "123px" }
    assert_equal({ height: "123px" }, CK.options)
    assert_equal '[["a",1]]', { "a" => 1 }.chart_json
    refute CK.real_chartkick?, "the shim is not the gem"
  ensure
    if defined?(::Chartkick) && ::Chartkick.const_defined?(:RBPLOT_SHIM, false)
      Object.send(:remove_const, :Chartkick)
      Hash.send(:remove_method, :chart_json) if Hash.method_defined?(:chart_json)
      Array.send(:remove_method, :chart_json) if Array.method_defined?(:chart_json)
    end
  end

  def test_not_loaded_unless_asked_for
    lib = File.expand_path("../lib", __dir__)
    out = IO.popen([RbConfig.ruby, "-I", lib, "-e",
                    'require "rbplot"; p [defined?(Rbplot::Chartkick), Rbplot::Rails::Helpers.method_defined?(:line_chart), defined?(::Chartkick)]'],
                   err: File::NULL, &:read)
    assert_equal "[nil, false, nil]", out.strip
  end

  def test_real_chartkick_is_left_alone
    skip "a Chartkick constant already exists" if defined?(::Chartkick)

    Object.const_set(:Chartkick, Module.new { const_set(:VERSION, "5.0.0") })
    assert CK.real_chartkick?
    CK.instance_variable_set(:@warned, false)
    _, err = capture_io { 2.times { CK.install! } }
    assert_equal 1, err.scan("[rbplot]").length, "warns once"
    refute CK.installed?
  ensure
    Object.send(:remove_const, :Chartkick) if defined?(::Chartkick) && !::Chartkick.const_defined?(:RBPLOT_SHIM, false)
  end
end
