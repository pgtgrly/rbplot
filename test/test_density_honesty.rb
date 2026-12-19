# frozen_string_literal: true

require_relative "test_helper"

# Big scatters drawn as density images say so: in the alt text, fig.describe and the critique.
class TestDensityHonesty < Minitest::Test
  def blob(n, seed = 11)
    r = Random.new(seed)
    xs = Array.new(n) { r.rand * 10 }
    [xs, xs.map { |x| x * 0.5 + r.rand * 3 }]
  end

  def test_aggregated_scatter_is_described_honestly
    xs, ys = blob(60_000)
    fig, ax = Rbplot.subplots
    ax.scatter(xs, ys, label: "Rides")
    alt = fig.describe.alt_text
    assert_includes alt, "60,000 points are shown as a density image"
    summary = fig.describe.to_h[:axes][0][:series][0]
    assert_equal "density image", summary[:rendering]
    assert_equal 60_000, summary[:aggregated_points]
    refute_nil summary[:median], "describe still reports the median"
    assert_includes fig.to_svg, "60,000 points are shown as a density image"
    report = fig.critique
    assert(report.notes.any? { |n| n.include?("60,000 points") && n.include?("density image") })
    assert_includes report.to_markdown, "density image"
    refute(report.issues.any? { |i| i.code == :overplotting_scatter })
  end

  def test_small_scatter_alt_text_is_unchanged
    fig, ax = Rbplot.subplots
    ax.scatter([1, 2, 3, 4], [2, 4, 5, 8])
    refute_includes fig.describe.alt_text, "density image"
    assert_empty fig.critique.notes
  end

  def test_render_time_alt_text_matches_describe
    xs, ys = blob(70_000)
    fig, ax = Rbplot.subplots
    ax.scatter(xs, ys)
    svg = fig.to_svg
    alt = fig.describe.alt_text
    assert_includes svg, alt.split(". ").last
  end
end
