# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "rbplot"

class TestInteractiveHtml < Minitest::Test
  def chart(**plot_opts)
    fig, ax = Rbplot.subplots
    ax.plot([1, 2, 3], [10, 30, 20], label: "visits", **plot_opts)
    fig
  end

  def points_json(html)
    JSON.parse(html[/var seriesData = (\[.*?\]);\n/m, 1])
  end

  def test_csp_nonce_and_link_group
    html = chart.to_interactive_html(nonce: "r4nd0m", link: "kpis")
    assert_equal 2, html.scan('nonce="r4nd0m"').size
    assert_includes html, 'data-rbplot-link="kpis"'
  end

  def test_series_and_x_axis_are_tagged_with_their_plot_area
    fig, (a, b) = Rbplot.subplots(1, 2)
    a.plot([1, 2], [3, 4])
    b.plot([1, 2], [5, 6])
    svg = fig.to_svg
    assert_equal %w[0 1], svg.scan(/class="rp-xaxis" data-area="(\d+)"/).flatten
    assert_includes svg, 'class="rp-series" data-series-id="s-0-s0" data-area="0"'
    areas = points_json(fig.to_interactive_html).map { |s| s["area"] }
    assert_equal [0, 1], areas
  end

  def test_tooltip_and_href_templates
    html = chart(tooltip: "%{label} %{x}: %{y}", href: "/visits/%{x}").to_interactive_html
    pt = points_json(html).first["points"].first
    assert_equal "visits 1: 10", pt[4]
    assert_equal "/visits/1", pt[5]
  end

  def test_tooltip_procs_get_raw_values
    fig, ax = Rbplot.subplots
    ax.bar(%w[Mon Tue], [3, 5], tooltip: ->(x, y, _l) { "#{x} had #{y.to_i} orders" }, href: ->(x, _y, _l) { "/day/#{x}" })
    pt = points_json(fig.to_interactive_html).first["points"].last
    assert_equal ["Tue had 5 orders", "/day/Tue"], pt[4, 2]
  end

  def test_bad_template_is_a_clear_error
    assert_raises(Rbplot::InvalidStyleError) { chart(tooltip: "%{nope}").to_interactive_html }
  end

  def test_listen_button_and_sonification_hint
    html = chart.to_interactive_html
    assert_includes html, "rp-listen"
    assert_includes html, "S to hear the series"
  end

  def test_tooltip_keys_round_trip_through_spec
    spec = chart(tooltip: "%{y} visits").to_spec
    assert_equal "%{y} visits", spec[:series].first[:tooltip]
    assert_empty Rbplot.validate_spec(spec)
  end
end
