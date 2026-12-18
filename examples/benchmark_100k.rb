#!/usr/bin/env ruby
# frozen_string_literal: true

# Performance benchmarks with regression thresholds (run in CI, with and without YJIT).
#   ruby examples/benchmark_100k.rb
#   ruby --yjit examples/benchmark_100k.rb
#
# Thresholds are deliberately generous (several times local timings) so CI catches
# real regressions, not noisy runners. RBPLOT_BENCH_SLACK=2 doubles every limit.

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "benchmark"
require "rbplot"

SLACK = ENV.fetch("RBPLOT_BENCH_SLACK", "1").to_f
failures = []
results = []

bench = lambda do |name, max_seconds:, max_bytes: nil, &work|
  out = nil
  t = Benchmark.realtime { out = work.call }
  results << format("%-38s %7.2fs  %9.1f KB", name, t, out.bytesize / 1024.0)
  failures << "#{name}: #{t.round(2)}s > #{max_seconds * SLACK}s" if t > max_seconds * SLACK
  failures << "#{name}: #{out.bytesize} bytes > #{max_bytes}" if max_bytes && out.bytesize > max_bytes
end

n = 100_000
xs = Array.new(n) { |i| i.to_f }
ys = Array.new(n) { |i| Math.sin(i * 0.0005) * 80.0 + Math.cos(i * 0.013) * 12.0 + (i == 61_234 ? 220.0 : 0.0) }
line_fig = lambda do |mode = :auto|
  fig, ax = Rbplot.subplots(figsize: [8.0, 4.2])
  ax.title = "100,000-point telemetry"
  ax.plot(xs, ys, downsample: mode)
  fig
end

bench.call("line 100k -> SVG (LTTB)", max_seconds: 3, max_bytes: 150_000) { line_fig.call.to_svg }
bench.call("line 100k -> SVG (min/max envelope)", max_seconds: 3, max_bytes: 250_000) { line_fig.call(:minmax).to_svg }
bench.call("line 100k -> PDF", max_seconds: 3) { line_fig.call.to_pdf }
bench.call("line 100k -> PNG (pure Ruby)", max_seconds: 6) { line_fig.call.to_png(native: false) }

rng = Random.new(7)
sx = Array.new(n) { rng.rand * 100.0 }
sy = sx.map { |x| x * 0.5 + (rng.rand - 0.5) * 20.0 }
bench.call("scatter 100k -> SVG (rasterized layer)", max_seconds: 6, max_bytes: 500_000) do
  fig, ax = Rbplot.subplots(figsize: [8.0, 4.2])
  ax.scatter(sx, sy, s: 1.5)
  fig.to_svg
end

m = 1_000_000
dx = Array.new(m) { rng.rand * 2 - 1 }
dy = dx.map { |x| x**3 + (rng.rand - 0.5) * 0.4 }
bench.call("datashade 1M points -> PNG", max_seconds: 15) do
  fig, ax = Rbplot.subplots(figsize: [8.0, 4.2])
  ax.datashade(dx, dy)
  fig.to_png
end

puts "rbplot #{Rbplot::VERSION} on Ruby #{RUBY_VERSION}#{defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled? ? ' +YJIT' : ''}"
puts results
abort("\nPerformance regressions:\n  #{failures.join("\n  ")}") unless failures.empty?
puts "All benchmarks within thresholds."
