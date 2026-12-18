#!/usr/bin/env ruby
# frozen_string_literal: true

# Benchmarks Rbplot rendering 100,000 time-series points with automatic LTTB downsampling.
# Run: ruby examples/benchmark_100k.rb

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "benchmark"
require "rbplot"

n = 100_000
xs = Array.new(n) { |i| i.to_f }
ys = Array.new(n) { |i| Math.sin(i * 0.0005) * 80.0 + Math.cos(i * 0.013) * 12.0 + (i == 61_234 ? 220.0 : 0.0) }

svg = nil
pdf = nil
png = nil

puts "Benchmarking Rbplot with #{n} data points (automatic LTTB downsampling):"
Benchmark.bm(28) do |bm|
  bm.report("SVG (100k pts -> LTTB):") do
    fig, ax = Rbplot.subplots(figsize: [8.0, 4.2])
    ax.title = "100,000-Point Telemetry Stream (LTTB Downsampled)"
    ax.plot(xs, ys, downsample: :auto, label: "Sensor A")
    svg = fig.to_svg
  end

  bm.report("PDF 1.4 (100k pts -> LTTB):") do
    fig, ax = Rbplot.subplots(figsize: [8.0, 4.2])
    ax.title = "100,000-Point Telemetry Stream"
    ax.plot(xs, ys, downsample: :auto, label: "Sensor A")
    pdf = fig.to_pdf
  end

  bm.report("Pure-Ruby PNG (100k pts):") do
    fig, ax = Rbplot.subplots(figsize: [6.4, 3.6])
    ax.title = "100,000-Point Telemetry Stream"
    ax.plot(xs, ys, downsample: :auto, label: "Sensor A")
    png = fig.to_png(native: false)
  end
end

puts format("Output sizes -> SVG: %.1f KB | PDF: %.1f KB | PNG: %.1f KB",
            svg.bytesize / 1024.0, pdf.bytesize / 1024.0, png.bytesize / 1024.0)

# Dense scatter: above 4,000 points the marker layer is rasterized into one
# embedded image, so file size no longer grows with the point count.
rng = Random.new(7)
sx = Array.new(n) { rng.rand * 100.0 }
sy = sx.map { |x| x * 0.5 + (rng.rand - 0.5) * 20.0 }
scatter_svg = nil
puts "\nBenchmarking a #{n}-point scatter (auto-rasterized marker layer):"
Benchmark.bm(28) do |bm|
  bm.report("SVG scatter (100k pts):") do
    fig, ax = Rbplot.subplots(figsize: [8.0, 4.2])
    ax.scatter(sx, sy, s: 1.5, alpha: 0.3)
    scatter_svg = fig.to_svg
  end
end
puts format("Scatter SVG size: %.1f KB", scatter_svg.bytesize / 1024.0)
abort("scatter SVG unexpectedly large") if scatter_svg.bytesize > 500_000
