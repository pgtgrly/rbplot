# frozen_string_literal: true

# A million points in under a second: times 1M and 10M-point scatter and line charts from
# Rbplot.figure to the finished SVG / PNG / HTML string (data already in memory), in pure
# Ruby and with rbplot-native when it is loaded.
#
#   ruby -Ilib benchmarks/million.rb                       # 1M and 10M, table
#   RUBYLIB=native/lib ruby -Ilib benchmarks/million.rb    # also with rbplot-native
#   ruby -Ilib benchmarks/million.rb --sizes 1000000 --check   # CI: fail above the limits
#   ruby -Ilib benchmarks/million.rb --json out.json       # machine-readable results
#
# --check limits are about 3x this machine's timings (RBPLOT_BENCH_SLACK multiplies them).
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "benchmark"
require "json"
require "rbplot"

sizes = [1_000_000, 10_000_000]
json_path = nil
check = false
args = ARGV.dup
until args.empty?
  case (arg = args.shift)
  when "--sizes" then sizes = args.shift.split(",").map { |v| Integer(v.delete("_")) }
  when "--json" then json_path = args.shift
  when "--check" then check = true
  else abort "unknown argument #{arg}"
  end
end

SLACK = ENV.fetch("RBPLOT_BENCH_SLACK", "1").to_f
# Seconds (pure Ruby) and bytes, per point count. Local: ~0.6-0.8 s and ~40-80 KB at 1M.
LIMITS = {
  1_000_000 => { seconds: 3.0, bytes: { svg: 150_000, png: 150_000, html: 150_000, interactive: 250_000 } },
  10_000_000 => { seconds: 20.0, bytes: { svg: 150_000, png: 250_000, html: 150_000, interactive: 250_000 } }
}.freeze

FORMATS = {
  svg: ->(f) { f.to_svg },
  png: ->(f) { f.to_png },
  html: ->(f) { f.to_html },
  interactive: ->(f) { f.to_interactive_html }
}.freeze

def build(kind, xs, ys)
  fig = Rbplot.figure
  kind == :scatter ? fig.gca.scatter(xs, ys) : fig.gca.plot(xs, ys)
  fig
end

modes = [:ruby]
modes << :native if Rbplot::Native.loaded?
results = []
failures = []

sizes.each do |n|
  xs = (1..n).map(&:to_f)
  ys = xs.map { |x| Math.sin(x / 1e4) }
  GC.start
  %i[scatter line].each do |kind|
    FORMATS.each do |fmt, render|
      modes.each do |mode|
        out = nil
        work = -> { out = render.call(build(kind, xs, ys)) }
        t = mode == :ruby ? Rbplot::Native.disable { Benchmark.realtime(&work) } : Benchmark.realtime(&work)
        results << { points: n, chart: kind, format: fmt, mode: mode, seconds: t.round(3), bytes: out.bytesize }
        next unless check && mode == :ruby && (lim = LIMITS[n])

        failures << "#{n} #{kind} #{fmt}: #{t.round(2)} s > #{lim[:seconds] * SLACK} s" if t > lim[:seconds] * SLACK
        max_bytes = lim[:bytes][fmt]
        failures << "#{n} #{kind} #{fmt}: #{out.bytesize} bytes > #{max_bytes}" if out.bytesize > max_bytes
      end
    end
  end
end

puts "rbplot #{Rbplot::VERSION}, Ruby #{RUBY_VERSION}#{defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled? ? ' +YJIT' : ''}"
puts format("%-10s %-8s %-12s %10s %10s %11s", "points", "chart", "format", "ruby (s)", "native (s)", "bytes")
results.group_by { |r| r.values_at(:points, :chart, :format) }.each do |(n, kind, fmt), rows|
  ruby = rows.find { |r| r[:mode] == :ruby }
  native = rows.find { |r| r[:mode] == :native }
  puts format("%-10d %-8s %-12s %10.3f %10s %11d", n, kind, fmt, ruby[:seconds],
              native ? format("%.3f", native[:seconds]) : "-", ruby[:bytes])
end

File.write(json_path, JSON.pretty_generate(results)) if json_path
abort("\nOver the limits:\n  #{failures.join("\n  ")}") unless failures.empty?
puts "All within limits." if check
