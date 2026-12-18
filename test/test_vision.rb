# frozen_string_literal: true

require_relative "test_helper"
require "socket"
require "tmpdir"

# Embedded specs (no network) and the vision client against a local fake Messages API.
class TestVision < Minitest::Test
  def sample_fig
    fig, ax = Rbplot.subplots
    ax.title = "Signups"
    ax.bar(%w[Mon Tue Wed], [12, 18, 9])
    fig
  end

  def norm(svg) = svg.gsub(/rp[0-9a-f]{8}/, "rp")

  def test_svg_and_png_round_trip_through_embedded_spec
    fig = sample_fig
    svg = fig.to_svg(embed_spec: true)
    assert_includes svg, %(<metadata id="rbplot-spec")
    assert_equal norm(fig.to_svg), norm(Rbplot.from_image(svg).to_svg)
    png = fig.to_png(embed_spec: true)
    assert png.start_with?("\x89PNG".b)
    assert_equal norm(fig.to_svg), norm(Rbplot.from_image(png).to_svg)
    refute_includes fig.to_svg, "rbplot-spec", "off by default"
  end

  def test_save_embeds_and_from_image_reads_files
    Dir.mktmpdir do |dir|
      path = File.join(dir, "c.png")
      sample_fig.save(path, embed_spec: true)
      assert_equal "Signups", Rbplot.from_image(path).axes.first.title
    end
  end

  def test_images_without_spec_need_vision
    err = assert_raises(Rbplot::InvalidDataError) { Rbplot.from_image(sample_fig.to_png) }
    assert_match(/vision: true/, err.message)
  end

  # Serves canned Messages API replies and records each request.
  def with_fake_api(replies)
    server = TCPServer.new("127.0.0.1", 0)
    requests = []
    thread = Thread.new do
      replies.each do |reply|
        sock = server.accept
        head = +""
        head << sock.gets until head.end_with?("\r\n\r\n")
        len = head[/content-length: *(\d+)/i, 1].to_i
        requests << { head: head, body: JSON.parse(sock.read(len)) }
        body = JSON.generate(reply)
        sock.write("HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: #{body.bytesize}\r\nconnection: close\r\n\r\n#{body}")
        sock.close
      end
    end
    yield "http://127.0.0.1:#{server.addr[1]}", requests
  ensure
    thread&.kill
    server&.close
  end

  def api_reply(text, stop: "end_turn")
    { id: "msg_1", type: "message", role: "assistant", model: "claude-opus-5-5", stop_reason: stop, stop_sequence: nil,
      content: [{ type: "text", text: text }], usage: { input_tokens: 10, output_tokens: 10 } }
  end

  def test_vision_request_and_correction_round
    begin
      require "anthropic"
    rescue LoadError
      skip "anthropic gem not installed (BUNDLE_WITH=integrations bundle install)"
    end
    good = { schema: "rbplot.spec.v1", title: "Signups", series: [{ type: "bar", x: %w[Mon Tue], y: [12, 18] }] }
    bad = { schema: "rbplot.spec.v1", series: [{ type: "bar", x: %w[Mon], y: [1], bogus: true }] }
    replies = [api_reply(JSON.generate(spec_json: JSON.generate(bad), notes: "")),
               api_reply(JSON.generate(spec_json: JSON.generate(good), notes: "Tue estimated"))]
    with_fake_api(replies) do |url, requests|
      client = Anthropic::Client.new(api_key: "test-key", base_url: url, max_retries: 0)
      result = Rbplot::Vision.read(sample_fig.to_png, client: client)
      assert_equal "Signups", result.figure.axes.first.title
      assert_equal "Tue estimated", result.notes
      first = requests.first[:body]
      assert_equal "claude-opus-5-5", first["model"]
      assert_equal "default", first["fallbacks"]
      assert_match(/anthropic-beta: server-side-fallback-2026-07-01/i, requests.first[:head])
      assert_equal "json_schema", first.dig("output_config", "format", "type")
      image = first["messages"][0]["content"][0]
      assert_equal "image/png", image.dig("source", "media_type")
      second = requests.last[:body]["messages"]
      assert_equal %w[user assistant user], second.map { |m| m["role"] }
      assert_match(/invalid/, second.last["content"])
    end
  end

  def test_vision_refusal_raises
    begin
      require "anthropic"
    rescue LoadError
      skip "anthropic gem not installed"
    end
    with_fake_api([api_reply("", stop: "refusal")]) do |url, _|
      client = Anthropic::Client.new(api_key: "k", base_url: url, max_retries: 0)
      assert_raises(Rbplot::InvalidDataError) { Rbplot::Vision.read(sample_fig.to_png, client: client) }
    end
  end
end
