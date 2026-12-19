#!/usr/bin/env ruby
# frozen_string_literal: true

# Aggregates NL-to-chart results into a leaderboard.
#
#   ruby benchmarks/nl2chart/leaderboard.rb [RESULTS_DIR]
#
# Reads every results/*.jsonl (one scored task per line, as written by
# `run.rb --responses FILE --model NAME --save`), groups the lines by model and answer format,
# and writes results/leaderboard.json and results/leaderboard.md: the pass rate of each check
# (valid, renders, type, data, clean) and overall (the mean of the five). Several runs of the
# same model and format are pooled. The reference answers are scored afresh every time and
# listed as the baseline; they show the scorer works, not what a model can do.
require_relative "run"
require "fileutils"
require "time"

module NL2Chart
  module Leaderboard
    module_function

    def load(dir)
      Dir[File.join(dir, "*.jsonl")].sort.flat_map do |path|
        File.readlines(path, chomp: true).reject { |l| l.strip.empty? }.map do |line|
          JSON.parse(line).merge("file" => File.basename(path))
        end
      end
    end

    def references
      %w[rbplot vega_lite].flat_map do |fmt|
        TASKS.map do |t|
          NL2Chart.score(t, fmt, t["reference"][fmt]).transform_keys(&:to_s).merge("model" => "reference answers", "format" => fmt,
                                                                           "baseline" => true, "file" => nil)
        end
      end
    end

    def row(lines)
      n = lines.length
      rates = CHECKS.to_h { |c| [c, (lines.sum { |l| l[c].to_i }.to_f / n).round(4)] }
      first = lines.first
      { model: first["model"], format: first["format"], baseline: first["baseline"] == true,
        runs: [lines.filter_map { |l| l["file"] || l["run"] }.uniq.length, 1].max,
        tasks: lines.map { |l| l["id"] }.uniq.length, answers: n,
        pass_rate: rates, overall: (rates.values.sum / CHECKS.length).round(4) }
    end

    def build(dir)
      model_rows = load(dir).group_by { |l| [l["model"], l["format"]] }.values.map { |ls| row(ls) }
                            .sort_by { |r| [-r[:overall], r[:model].to_s, r[:format].to_s] }
      baseline = references.group_by { |l| l["format"] }.values.map { |ls| row(ls) }
      { generated_at: Time.now.utc.iso8601, tasks: TASKS.length, tasks_version: TASKS_VERSION, checks: CHECKS,
        baseline: baseline, models: model_rows }
    end

    def pct(v) = format("%.0f%%", v * 100)

    def markdown(doc)
      out = ["# NL-to-chart leaderboard", "",
             "#{doc[:tasks]} tasks (tasks.json version #{doc[:tasks_version]}). Each answer is a chart spec; " \
             "rbplot renders it and checks it. Pass rate per check, and overall (the mean of the five).", "",
             "| Model | Format | Runs | #{CHECKS.join(' | ')} | Overall |", "|---|---|---#{'|---' * CHECKS.length}|---|"]
      rows = doc[:models] + doc[:baseline]
      rows.each do |r|
        name = r[:baseline] ? "#{r[:model]} (baseline)" : r[:model]
        out << "| #{name} | #{r[:format]} | #{r[:baseline] ? '-' : r[:runs]} | " \
               "#{CHECKS.map { |c| pct(r[:pass_rate][c]) }.join(' | ')} | #{pct(r[:overall])} |"
      end
      out << ""
      if doc[:models].empty?
        out << "No model results are published yet. Running a model costs API credits; to add one:"
      else
        out << "To add a model:"
      end
      out << "" << "```bash"
      out << "ruby benchmarks/nl2chart/run.rb --ruby-llm MODEL --format rbplot > answers.jsonl"
      out << "ruby benchmarks/nl2chart/run.rb --responses answers.jsonl --model MODEL --save"
      out << "ruby benchmarks/nl2chart/leaderboard.rb"
      out << "```" << ""
      out << "The baseline rows score the hand-written reference answers; they show the scorer works and must stay at 100%."
      out.join("\n") + "\n"
    end

    def write(dir)
      doc = build(dir)
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "leaderboard.json"), JSON.pretty_generate(doc))
      File.write(File.join(dir, "leaderboard.md"), markdown(doc))
      doc
    end
  end
end

if $PROGRAM_NAME == __FILE__
  doc = NL2Chart::Leaderboard.write(ARGV[0] || NL2Chart::RESULTS_DIR)
  puts NL2Chart::Leaderboard.markdown(doc)
end
