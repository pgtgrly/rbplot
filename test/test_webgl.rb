# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"

class TestWebgl < Minitest::Test
  def payload(html)
    JSON.parse(html[/var P = (\{.*?\});\n/m, 1])
  end

  def test_full_resolution_data_goes_to_the_gpu
    x = (0...20_000).map { |i| i * 0.01 }
    fig, ax = Rbplot.subplots
    ax.plot(x, x.map { |v| Math.sin(v) }, label: "wave")
    ax.scatter(x.first(5000), x.first(5000).map { |v| Math.cos(v) }, c: x.first(5000), label: "pts")
    backend = Rbplot::Backends.build(:webgl, fig)
    fig.render_to(backend)
    assert_equal 25_000, backend.gpu_point_count, "no downsampling on the GPU path"
    data = payload(backend.to_html)
    line = data["layers"].find { |l| l["kind"] == "line" }
    pts = data["layers"].find { |l| l["kind"] == "points" }
    assert_equal 20_000, line["n"]
    assert_equal [[0, 20_000]], line["segs"]
    assert_equal 5000 * 4, pts["rgba"].unpack1("m0").bytesize, "per-point colours"
    xy = line["xy"].unpack1("m0").unpack("e*")
    area = data["areas"].first
    assert_in_delta 0.0, xy[0] + area["origin"][0], 1e-4
    assert_in_delta x.last, xy[-2] + area["origin"][0], 1e-3
  end

  def test_svg_layers_and_gaps
    fig, ax = Rbplot.subplots
    ax.bar([1, 2], [3, 4], label: "bars")
    ax.plot([0, 1, Float::NAN, 2, 3], [1, 2, 3, 4, 5])
    html = fig.to_webgl_html(nonce: "abc")
    assert_includes html, %(<script nonce="abc">)
    under = html[/<svg class="rp-under".*?<\/svg>/m]
    over = html[/<svg class="rp-over".*?<\/svg>/m]
    assert_includes under, "rp-axes-bg"
    assert_includes under, "<rect", "bars drawn before the line sit under the canvas"
    assert_includes over, "rp-xaxis"
    refute_includes over, "rp-axes-bg"
    line = payload(html)["layers"].first
    assert_equal [[0, 2], [2, 2]], line["segs"], "NaN splits the line"
  end

  def test_unsupported_axes_stay_in_svg
    fig, ax = Rbplot.subplots(projection: :polar)
    ax.plot([0, 1, 2], [1, 2, 3])
    html = fig.to_webgl_html
    assert_equal 0, payload(html)["layers"].length
    assert_match(/<(path|polyline)[^>]+stroke=/, html[/<svg class="rp-over".*?<\/svg>/m])
  end

  def test_log_and_datetime_axes
    fig, ax = Rbplot.subplots
    days = (0...10).map { |d| Time.utc(2025, 1, 1) + d * 86_400 }
    ax.plot(days, (1..10).map { |v| 10**v })
    ax.set_yscale(:log)
    area = payload(fig.to_webgl_html)["areas"].first
    assert_equal "datetime", area["xscale"]
    assert_equal "log", area["yscale"]
    assert_in_delta 10.0, area["ybase"], 1e-9
  end

  def test_save_with_webgl_backend
    Dir.mktmpdir do |dir|
      fig, ax = Rbplot.subplots
      ax.scatter([1, 2, 3], [3, 1, 2])
      path = fig.save(File.join(dir, "chart.html"), backend: :webgl)
      doc = File.read(path)
      assert doc.start_with?("<!DOCTYPE html>")
      assert_includes doc, "rp-gl"
    end
  end
end
