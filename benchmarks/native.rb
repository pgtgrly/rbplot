# frozen_string_literal: true

# Compares pure Ruby with rbplot-native on the paths it accelerates.
#   ruby script/build_native.rb && RUBYLIB=native/lib ruby -Ilib benchmarks/native.rb
require "benchmark"
require "rbplot"

abort "rbplot-native is not loaded (RUBYLIB=native/lib after script/build_native.rb)" unless Rbplot::Native.loaded?

rng = Random.new(1)
n = 1_000_000
xs = Array.new(n) { rng.rand * 4 - 2 }
ys = xs.map { |x| x**3 + rng.rand - 0.5 }
scatter_x = xs.first(100_000)
scatter_y = ys.first(100_000)
line_x = (0...1_000_000).to_a
line_y = line_x.map { |i| Math.sin(i / 3000.0) + rng.rand * 0.1 }
kde_vals = xs.first(200_000)
edges = Array.new(600) { ["n#{rng.rand(300)}", "n#{rng.rand(300)}"] }.reject { |a, b| a == b }

cases = {
  "datashade 1M points (PNG)" => -> { f, a = Rbplot.subplots; a.datashade(xs, ys); f.to_png },
  "scatter 100k points (PNG)" => -> { f, a = Rbplot.subplots; a.scatter(scatter_x, scatter_y, alpha: 0.2); f.to_png },
  "line 1M points, LTTB (SVG)" => -> { f, a = Rbplot.subplots; a.plot(line_x, line_y, downsample: :lttb); f.to_svg },
  "line 1M points, auto envelope (SVG)" => -> { f, a = Rbplot.subplots; a.plot(line_x, line_y); f.to_svg },
  "scatter 1M points, density (PNG)" => -> { f, a = Rbplot.subplots; a.scatter(xs, ys); f.to_png },
  "line 1M points, M4 (SVG)" => -> { f, a = Rbplot.subplots; a.plot(line_x, line_y, downsample: :minmax); f.to_svg },
  "KDE of 200k values (SVG)" => -> { f, a = Rbplot.subplots; a.kde(kde_vals); f.to_svg },
  "network, 300 nodes (SVG)" => -> { f, a = Rbplot.subplots; a.network(edges); f.to_svg }
}

puts format("%-38s %10s %10s %8s", "", "Ruby", "native", "speed-up")
cases.each do |name, work|
  ruby_t = nil
  Rbplot::Native.disable { ruby_t = Benchmark.realtime(&work) }
  native_t = Benchmark.realtime(&work)
  puts format("%-38s %9.2fs %9.2fs %7.1fx", name, ruby_t, native_t, ruby_t / native_t)
end
