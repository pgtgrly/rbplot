# frozen_string_literal: true

# Writes HTML fixtures for test/browser/interactive.test.js (run by the CI browser job).
$LOAD_PATH.unshift(File.expand_path("../../lib", __dir__))
require "rbplot"

out = ARGV[0] || File.expand_path("../../tmp/browser", __dir__)
Dir.mkdir(File.dirname(out)) unless Dir.exist?(File.dirname(out))
Dir.mkdir(out) unless Dir.exist?(out)
page = ->(body) { %(<!doctype html><meta charset="utf-8"><body style="margin:20px;background:#fff">#{body}</body>) }

fig, ax = Rbplot.subplots(figsize: [7, 3.5])
days = (0...120).map { |d| Time.utc(2025, 1, 1) + d * 86_400 }
ax.plot(days, (0...120).map { |i| 100 + i + 20 * Math.sin(i / 5.0) }, label: "signups",
                                                                       tooltip: "%{x}: %{y} signups", href: "#day-%{x}")
File.write(File.join(out, "zoom.html"), page.call(fig.to_interactive_html(nonce: "n0nce")))

linked = %w[A B].map do |name|
  f, a = Rbplot.subplots(figsize: [6, 3])
  a.title = name
  a.plot((0..100).to_a, (0..100).map { |i| Math.sin(i / 8.0) * 10 + i })
  f.to_interactive_html(link: "group-1")
end
File.write(File.join(out, "linked.html"), page.call(linked.join))
puts out
