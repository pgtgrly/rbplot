# frozen_string_literal: true

require "minitest/autorun"
require "rbplot"

# Robustness sweep: every plot type x every awkward input x every backend.
#
# Each combination must either render on all backends, or fail fast at build
# time with Rbplot::InvalidDataError (a clear, documented message). Anything
# else (NoMethodError, FloatDomainError, NaN comparison errors...) is a bug.
class TestDegenerateData < Minitest::Test
  NAN = Float::NAN
  INF = Float::INFINITY

  INPUTS = {
    empty: [],
    single: [5.0],
    constant: [3, 3, 3, 3],
    with_nan: [1.0, NAN, 3.0],
    all_nan: [NAN, NAN],
    with_inf: [1, INF, 2],
    with_nil: [1, nil, 3],
    huge: [1e300, -1e300, 0],
    tiny: [1e-300, 2e-300],
    negative: [-5, -2, -9],
    numeric_strings: %w[1 2 3],
    mixed_sign: [-1, 0, 10]
  }.freeze

  def self.idx(v) = (0...v.size).to_a
  def self.keyed(v) = v.each_index.to_h { |i| ["k#{i}", v[i]] }

  PLOTS = {
    plot: ->(ax, v) { ax.plot(v) },
    plot_xy: ->(ax, v) { ax.plot(idx(v), v) },
    scatter: ->(ax, v) { ax.scatter(idx(v), v) },
    bar: ->(ax, v) { ax.bar(v.each_index.map { |i| "c#{i}" }, v) },
    barh: ->(ax, v) { ax.barh(v.each_index.map { |i| "c#{i}" }, v) },
    hist: ->(ax, v) { ax.hist(v) },
    boxplot: ->(ax, v) { ax.boxplot([v]) },
    violin: ->(ax, v) { ax.violinplot([v]) },
    kde: ->(ax, v) { ax.kde(v) },
    ecdf: ->(ax, v) { ax.ecdf(v) },
    pie: ->(ax, v) { ax.pie(v) },
    step: ->(ax, v) { ax.step(idx(v), v) },
    fill_between: ->(ax, v) { ax.fill_between(idx(v), v) },
    stem: ->(ax, v) { ax.stem(v) },
    heatmap: ->(ax, v) { ax.heatmap([v, v]) },
    waterfall: ->(ax, v) { ax.waterfall(v) },
    treemap: ->(ax, v) { ax.treemap(keyed(v)) },
    log_y: lambda { |ax, v|
      ax.plot(v)
      ax.set_yscale(:log)
    },
    funnel: ->(ax, v) { ax.funnel(keyed(v)) },
    hexbin: ->(ax, v) { ax.hexbin(idx(v), v) },
    ridgeline: ->(ax, v) { ax.ridgeline({ "a" => v }) },
    regplot: ->(ax, v) { ax.regplot(idx(v), v) },
    errorbar: ->(ax, v) { ax.errorbar(idx(v), v, yerr: v.map { 1 }) },
    fan_chart: ->(ax, v) { ax.fan_chart(idx(v), p50: v) }
  }.freeze

  RENDERERS = {
    svg: :to_svg, png: :to_png, pdf: :to_pdf, html: :to_interactive_html, terminal: :to_terminal
  }.freeze

  PLOTS.each do |plot_name, builder|
    define_method("test_#{plot_name}_survives_awkward_inputs") do
      problems = []
      INPUTS.each do |input_name, values|
        fig, ax = Rbplot.subplots(figsize: [3, 2])
        begin
          builder.call(ax, values)
        rescue Rbplot::InvalidDataError
          next # explicit, documented rejection is fine
        rescue StandardError => e
          problems << "#{input_name}@build: #{e.class}: #{e.message}"
          next
        end

        RENDERERS.each do |backend, method|
          out = fig.public_send(method)
          problems << "#{input_name}@#{backend}: empty output" if out.nil? || out.empty?
        rescue StandardError => e
          problems << "#{input_name}@#{backend}: #{e.class}: #{e.message}"
        end

        begin
          fig.critique
        rescue StandardError => e
          problems << "#{input_name}@critique: #{e.class}: #{e.message}"
        end
      end
      assert_empty problems, "#{plot_name} crashed on:\n  #{problems.join("\n  ")}"
    end
  end

  def test_pie_without_labels_renders
    fig, ax = Rbplot.subplots
    ax.pie([1, 2, 3])
    assert_includes fig.to_svg, "<svg"
  end

  def test_pie_rejects_negative_values
    _, ax = Rbplot.subplots
    assert_raises(Rbplot::InvalidDataError) { ax.pie([-1, 0, 10]) }
  end

  def test_mcp_server_handles_utf8_without_locale
    require "stringio"
    prev = Encoding.default_external
    Encoding.default_external = Encoding::US_ASCII
    request = { jsonrpc: "2.0", id: 1, method: "tools/call",
                params: { name: "rbplot_render",
                          arguments: { spec: { title: "Latency μs — ₹",
                                               series: [{ type: "bar", x: %w[A B], y: [1, 2] }] },
                                       format: "svg" } } }
    input = StringIO.new("#{JSON.generate(request)}\n".b.force_encoding(Encoding::US_ASCII))
    output = StringIO.new
    Rbplot::MCP::Server.new(input: input, output: output, err: StringIO.new).run
    response = JSON.parse(output.string.force_encoding(Encoding::UTF_8))
    assert_nil response["error"], response.inspect
    refute response.dig("result", "isError"), response.inspect
  ensure
    Encoding.default_external = prev
  end
end
