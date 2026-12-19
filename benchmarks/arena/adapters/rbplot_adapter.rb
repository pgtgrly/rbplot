# frozen_string_literal: true

# Arena adapter for rbplot: draws every task with default settings.
#   ruby benchmarks/arena/adapters/rbplot_adapter.rb tasks.json out/rbplot
$LOAD_PATH.unshift File.expand_path("../../../lib", __dir__)
Dir[File.expand_path("../../../gems/*/lib", __dir__)].each { |d| $LOAD_PATH.unshift d }
require "rbplot"
require "json"
require "date"
require "fileutils"

def dates(xs) = xs.map { |v| v.include?("T") ? DateTime.parse(v).to_time.utc : Date.parse(v) }

def draw(t)
  fig = Rbplot.figure(title: t["title"])
  ax = fig.gca
  case t["kind"]
  when "bar" then ax.bar(t["x"], t["y"])
  when "barh" then ax.barh(t["x"], t["y"])
  when "line" then ax.plot(t["x_is_seconds"] ? t["x"] : dates(t["x"]), t["y"])
  when "multi_line" then t["series"].each { |name, ys| ax.plot(dates(t["x"]), ys, label: name) }
  when "area" then ax.area(dates(t["x"]), t["y"])
  when "scatter" then ax.scatter(t["x"], t["y"])
  when "scatter_log"
    ax.scatter(t["x"], t["y"])
    ax.set_xscale(:log)
    ax.set_yscale(:log)
  when "hist" then ax.hist(t["values"])
  when "stacked_bar" then ax.stacked_bar(t["series"], categories: t["categories"])
  when "grouped_bar" then ax.grouped_bar(t["series"], categories: t["categories"])
  when "pie" then ax.pie(t["values"], labels: t["labels"])
  when "heatmap" then ax.heatmap(t["z"], xticklabels: t["xlabels"], yticklabels: t["ylabels"])
  when "boxplot" then ax.boxplot(t["groups"], labels: t["labels"])
  else raise "unknown kind #{t["kind"]}"
  end
  ax.xlabel = t["xlabel"] unless t["xlabel"].to_s.empty?
  ax.ylabel = t["ylabel"] unless t["ylabel"].to_s.empty?
  fig
end

tasks = JSON.parse(File.read(ARGV[0]))["tasks"]
out = ARGV[1]
FileUtils.mkdir_p(out)
meta = {}
tasks.each do |t|
  times = Array.new(3) do
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    svg = draw(t).to_svg
    [Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0, svg]
  end
  svg = times.first[1]
  File.write(File.join(out, "#{t["id"]}.svg"), svg)
  fig = draw(t)
  File.binwrite(File.join(out, "#{t["id"]}.png"), fig.to_png)
  File.write(File.join(out, "#{t["id"]}.spec.json"), JSON.generate(fig.to_spec))
  meta[t["id"]] = { render_ms: (times.map(&:first).sort[1] * 1000).round(1), deterministic: times.map(&:last).uniq.length == 1 }
end
File.write(File.join(out, "meta.json"), JSON.pretty_generate({ library: "rbplot", version: Rbplot::VERSION, tasks: meta }))
