# frozen_string_literal: true

require_relative "test_helper"

class TestLive < Minitest::Test
  def test_payload_converts_times
    t = Time.utc(2026, 1, 1)
    p = Rbplot::Live.payload("orders", x: [t, Date.new(2026, 1, 2)], y: [1, 2], series: :orders)
    assert_equal({ stream: "orders", series: "orders", x: [t.to_f, t.to_f + 86_400], y: [1.0, 2.0] }, p)
    assert_raises(Rbplot::InvalidDataError) { Rbplot::Live.payload("s", x: [1, 2], y: [1]) }
  end

  def test_turbo_stream_element_is_escaped
    html = Rbplot::Live.turbo_stream(%(a"<b), x: 1, y: 2)
    assert html.start_with?(%(<turbo-stream action="rbplot_append" target="a&quot;&lt;b"><template>))
    refute_includes html[/<template>.*<\/template>/], "<b"
  end

  def test_broadcast_uses_turbo_streams_channel
    sent = []
    channel = Module.new
    channel.define_singleton_method(:broadcast_stream_to) { |name, content:| sent << [name, content] }
    Object.const_set(:Turbo, Module.new) unless defined?(::Turbo)
    ::Turbo.const_set(:StreamsChannel, channel)
    Rbplot::Live.broadcast("orders", x: 1, y: 2)
    assert_equal "orders", sent.first[0]
    assert_includes sent.first[1], %("y":[2.0])
  ensure
    ::Turbo.send(:remove_const, :StreamsChannel) if defined?(::Turbo::StreamsChannel)
  end

  def test_live_widget_markup
    fig, ax = Rbplot.subplots
    ax.plot([1, 2, 3], [1, 4, 9])
    html = fig.to_webgl_html(live: "metrics", window: 30, max_points: 1000)
    assert_includes html, %(data-rbplot-live="metrics")
    assert_includes html, %("live":{"stream":"metrics","window":30.0,"max_points":1000})
    refute_includes fig.to_webgl_html, "data-rbplot-live"
  end
end
