#!/usr/bin/env ruby
# frozen_string_literal: true

# Natural-language-to-chart benchmark for AI models.
#
# Each task has a prompt, inline data, and machine-checkable expectations (chart type,
# category labels, aggregated values, point counts). A response is either a Chart Spec
# (rbplot) or a Vega-Lite spec; both are rendered by rbplot and scored the same way.
#
#   ruby benchmarks/nl2chart/run.rb --reference rbplot        # self-test: reference answers
#   ruby benchmarks/nl2chart/run.rb --reference vega_lite
#   ruby benchmarks/nl2chart/run.rb --responses answers.jsonl # {"id": ..., "format": "rbplot"|"vega_lite", "spec": {...}}
#   ruby benchmarks/nl2chart/run.rb --ruby-llm MODEL --format rbplot > answers.jsonl
#       (asks MODEL through the ruby_llm gem; needs that gem and an API key)
#   ruby benchmarks/nl2chart/run.rb --responses answers.jsonl --model MODEL --save
#       (also writes the scores to results/MODEL-FORMAT-TIME.jsonl for leaderboard.rb)
#
# Scores per task: valid (spec accepted), renders, type (expected chart type), data
# (labels / values / counts match), clean (no critique errors). Total = mean of all five.

$LOAD_PATH.unshift(File.expand_path("../../lib", __dir__))
Dir[File.expand_path("../../gems/*/lib", __dir__)].each { |dir| $LOAD_PATH.unshift(dir) } # rbplot-maps, rbplot-admin
require "json"
require "optparse"
require "rbplot"

module NL2Chart
  TASKS_DOC = JSON.parse(File.read(File.join(__dir__, "tasks.json"), encoding: "UTF-8"))
  TASKS = TASKS_DOC["tasks"]
  TASKS_VERSION = TASKS_DOC["version"]
  TYPE_OF = {
    "BarSeries" => ->(s) { s.orientation == :horizontal ? "barh" : "bar" }, "Line2D" => ->(_) { "line" },
    "ScatterSeries" => ->(_) { "scatter" }, "PieSeries" => ->(_) { "pie" }, "HistogramSeries" => ->(_) { "hist" },
    "GroupedBarSeries" => ->(_) { "bar" }, "AreaSeries" => ->(_) { "area" }
  }.freeze

  module_function

  def build(format, spec)
    format.to_s == "vega_lite" ? Rbplot.from_vega_lite(spec) : Rbplot.from_spec(spec)
  end

  def score(task, format, spec)
    result = { id: task["id"], valid: 0, renders: 0, type: 0, data: 0, clean: 0, notes: [] }
    begin
      fig = build(format, spec)
      result[:valid] = 1
    rescue StandardError => e
      result[:notes] << "invalid: #{e.message[0, 120]}"
      return result
    end
    begin
      svg = fig.to_svg
      result[:renders] = 1
    rescue StandardError => e
      result[:notes] << "render failed: #{e.message[0, 120]}"
      return result
    end

    series = fig.subplots_list.flat_map(&:series)
    types = series.filter_map { |s| TYPE_OF[s.class.name.split("::").last]&.call(s) }
    expect = task["expect"]
    if (types & expect["types"]).any? then result[:type] = 1
    else result[:notes] << "type #{types.uniq.inspect}, expected #{expect['types'].inspect}"
    end

    checks = []
    checks << expect["labels"].all? { |l| svg.include?(">#{l}<") || svg.include?(">#{l} ") } if expect["labels"]
    checks << (series.length >= expect["series"]) if expect["series"]
    if expect["points"]
      n = series.map { |s| s.respond_to?(:x) ? s.x.length : 0 }.max.to_i
      checks << (n >= expect["points"])
    end
    if expect["values"]
      drawn = series.flat_map { |s| s.respond_to?(:values) ? Array(s.values) : [] }.grep(Numeric)
      checks << expect["values"].values.all? { |v| drawn.any? { |d| (d - v).abs <= [1e-6, v.abs * 1e-3].max } }
    end
    if checks.all? then result[:data] = 1
    else result[:notes] << "data mismatch"
    end

    errors = fig.critique.issues.select { |i| i.severity == :error }
    if errors.empty? then result[:clean] = 1
    else result[:notes] << "critique: #{errors.map(&:code).join(', ')}"
    end
    result
  end

  def summarize(results)
    keys = %i[valid renders type data clean]
    total = results.sum { |r| keys.sum { |k| r[k] } } / (results.length * keys.length).to_f
    lines = results.map do |r|
      format("%-22s %s  %s", r[:id], keys.map { |k| r[k] == 1 ? "+" : "-" }.join(" "), r[:notes].join("; "))
    end
    lines << format("\nScore: %.1f%% over %d tasks (valid renders type data clean)", total * 100, results.length)
    [total, lines.join("\n")]
  end

  RESULTS_DIR = File.join(__dir__, "results")
  CHECKS = %w[valid renders type data clean].freeze

  # Writes one JSON line per task to results/<model>-<format>-<time>.jsonl; returns the path.
  def record(results, model:, format:, dir: RESULTS_DIR, at: Time.now.utc)
    require "fileutils"
    require "time"
    FileUtils.mkdir_p(dir)
    slug = "#{model}-#{format}".downcase.gsub(/[^a-z0-9.]+/, "-")
    path = File.join(dir, "#{slug}-#{at.strftime('%Y%m%dT%H%M%SZ')}.jsonl")
    File.open(path, "w") do |f|
      results.each do |r|
        f.puts JSON.generate({ model: model, format: format, run: at.iso8601, tasks_version: TASKS_VERSION, **r })
      end
    end
    path
  end

  def prompt_for(task, format)
    target = format == "vega_lite" ? "a Vega-Lite v5 JSON spec with the data inlined in data.values" : "an rbplot Chart Spec v1 JSON object (schema: #{Rbplot::Agent::Spec::SPEC_VERSION})"
    "#{task['prompt']}\n\nData (JSON rows):\n#{JSON.generate(task['data'])}\n\nAnswer with only #{target}, no prose."
  end
end

if $PROGRAM_NAME == __FILE__
  opts = { format: "rbplot" }
  OptionParser.new do |o|
    o.on("--reference FORMAT") { |v| opts[:reference] = v }
    o.on("--responses FILE") { |v| opts[:responses] = v }
    o.on("--ruby-llm MODEL") { |v| opts[:model] = v }
    o.on("--format FORMAT") { |v| opts[:format] = v }
    o.on("--model NAME", "Who answered (for --save)") { |v| opts[:label] = v }
    o.on("--save", "Write the scores to results/ for leaderboard.rb") { opts[:save] = true }
  end.parse!

  if opts[:model]
    require "ruby_llm"
    chat = RubyLLM.chat(model: opts[:model])
    NL2Chart::TASKS.each do |t|
      reply = chat.ask(NL2Chart.prompt_for(t, opts[:format])).content.to_s
      json = reply[/\{.*\}/m]
      puts JSON.generate({ id: t["id"], format: opts[:format], spec: json ? JSON.parse(json) : nil })
    end
    exit 0
  end

  answers = if opts[:reference]
              NL2Chart::TASKS.to_h { |t| [t["id"], { "format" => opts[:reference], "spec" => t["reference"][opts[:reference]] }] }
            elsif opts[:responses]
              File.readlines(opts[:responses], chomp: true).reject(&:empty?).map { |l| JSON.parse(l) }.to_h { |a| [a["id"], a] }
            else
              abort("Pass --reference rbplot|vega_lite, --responses FILE, or --ruby-llm MODEL")
            end

  results = NL2Chart::TASKS.map do |t|
    a = answers[t["id"]]
    next { id: t["id"], valid: 0, renders: 0, type: 0, data: 0, clean: 0, notes: ["no answer"] } unless a && a["spec"]

    NL2Chart.score(t, a["format"] || opts[:format], a["spec"])
  end
  total, report = NL2Chart.summarize(results)
  puts report
  if opts[:save]
    abort("--save records model answers; leaderboard.rb scores the references itself") if opts[:reference]
    abort("--save needs --model NAME") unless opts[:label]
    fmt = answers.values.first&.fetch("format", nil) || opts[:format]
    path = NL2Chart.record(results, model: opts[:label], format: fmt)
    puts "Saved #{path}; run ruby benchmarks/nl2chart/leaderboard.rb"
  end
  exit(total == 1.0 || !opts[:reference] ? 0 : 1)
end
