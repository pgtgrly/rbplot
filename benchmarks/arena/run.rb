#!/usr/bin/env ruby
# frozen_string_literal: true

# Runs the Arena end to end: makes tasks.json if it is missing, runs every adapter that can
# run here, then scores the outputs and writes the blind-voting data.
#
#   ruby benchmarks/arena/run.rb                         # everything available
#   ruby benchmarks/arena/run.rb --only rbplot           # one library
#   ruby benchmarks/arena/run.rb --adapter plotly="node my_plotly_adapter.mjs"
#   ARENA_PYTHON=.venv/bin/python ruby benchmarks/arena/run.rb
#
# Adapters are found in benchmarks/arena/adapters/ (NAME_adapter.rb, NAME_adapter.py, or any
# executable NAME_adapter.*) and given with --adapter NAME=COMMAND. Each one is run as
# `COMMAND tasks.json out/NAME`; the contract is in README.md. Python adapters run with
# $ARENA_PYTHON, else the first of python3 / python that can import the modules named on
# the adapter's `arena-requires:` line; when none can, the adapter is skipped with a note.
#
# Writes out/<NAME>/ (charts, meta.json, log.txt) and results/ (objective.json/.md from
# score.rb, pairs.json from blind.rb, run.json listing what ran and what was skipped).
require_relative "common"
require_relative "blind"
require "fileutils"
require "optparse"
require "rbconfig"
require "shellwords"
require "time"

module Arena
  module Runner
    ADAPTER_DIR = File.join(ROOT, "adapters")
    Adapter = Struct.new(:name, :command, :requires, :source, keyword_init: true)

    module_function

    # Adapters in ADAPTER_DIR plus `extra` ({ name => command string }).
    def discover(extra = {}, dir: ADAPTER_DIR)
      found = Dir[File.join(dir, "*_adapter.*")].sort.filter_map do |path|
        name = File.basename(path)[/\A(.+)_adapter\.[^.]+\z/, 1]
        next unless name

        case File.extname(path)
        when ".rb" then Adapter.new(name: name, command: [RbConfig.ruby, path], requires: requires(path), source: path)
        when ".py" then Adapter.new(name: name, command: [:python, path], requires: requires(path), source: path)
        else
          Adapter.new(name: name, command: [path], requires: [], source: path) if File.executable?(path)
        end
      end
      found.reject! { |a| extra.key?(a.name) }
      found + extra.map { |name, cmd| Adapter.new(name: name, command: Shellwords.split(cmd), requires: [], source: cmd) }
    end

    # Modules listed on an `arena-requires: a b` line near the top of the adapter.
    def requires(path)
      head = File.foreach(path).first(10).join
      head[/arena-requires:\s*([^\n]+)/, 1].to_s.split(/[\s,]+/)
    end

    def python_candidates
      env = ENV["ARENA_PYTHON"].to_s
      return [env] unless env.empty?

      %w[python3 python].filter_map { |c| which(c) }
    end

    def which(cmd)
      ENV["PATH"].to_s.split(File::PATH_SEPARATOR).map { |d| File.join(d, cmd) }
                 .find { |p| File.file?(p) && File.executable?(p) }
    end

    # The first Python that can import every module, or nil.
    def python_for(mods)
      python_candidates.find do |py|
        system(py, "-c", "import #{mods.empty? ? 'sys' : mods.join(', ')}", out: File::NULL, err: File::NULL)
      end
    end

    # Problems with an adapter's output; empty when it follows the contract.
    def check_output(dir, tasks)
      meta_path = File.join(dir, "meta.json")
      return ["no meta.json"] unless File.file?(meta_path)

      meta = begin
        JSON.parse(File.read(meta_path))
      rescue JSON::ParserError => e
        return ["meta.json is not JSON (#{e.message[0, 60]})"]
      end
      problems = %w[library version tasks].reject { |k| meta.key?(k) }.map { |k| "meta.json has no \"#{k}\"" }
      tasks.each do |t|
        missing = %w[svg png].reject { |ext| File.file?(File.join(dir, "#{t['id']}.#{ext}")) }
        problems << "#{t['id']}: no #{missing.join(' or ')}" unless missing.empty?
        m = meta.dig("tasks", t["id"])
        problems << "#{t['id']}: no render_ms in meta.json" unless m.is_a?(Hash) && m["render_ms"].is_a?(Numeric)
      end
      problems
    end

    def run(out:, results:, tasks_path: TASKS_PATH, only: nil, extra: {}, log: $stdout, seed: Blind::DEFAULT_SEED)
      unless File.file?(tasks_path)
        log.puts "Making #{tasks_path}"
        system(RbConfig.ruby, File.join(ROOT, "make_tasks.rb"), exception: true)
      end
      tasks = Arena.tasks(tasks_path)
      FileUtils.mkdir_p(out)
      FileUtils.mkdir_p(results)
      report = []
      discover(extra).each do |adapter|
        next if only && !only.include?(adapter.name)

        report << run_adapter(adapter, tasks_path, tasks, out, log)
      end

      require_relative "score"
      summary = Arena.run(out, results, tasks_path: tasks_path)
      pairs = Blind.run(out, results, seed: seed, tasks_path: tasks_path)
      File.write(File.join(results, "run.json"), JSON.pretty_generate({ generated_at: Time.now.utc.iso8601, adapters: report }))
      log.puts
      log.puts File.read(File.join(results, "objective.md")).split("\n## Per chart").first
      log.puts "Blind voting data: #{pairs[:tasks].length} tasks in #{File.join(results, 'pairs.json')}"
      { adapters: report, summary: summary, pairs: pairs }
    end

    def run_adapter(adapter, tasks_path, tasks, out, log)
      cmd = adapter.command.dup
      if cmd.first == :python
        py = python_for(adapter.requires)
        unless py
          note = "skipped: no Python here can import #{adapter.requires.join(', ')} " \
                 "(pip install #{adapter.requires.map { |m| m.tr('_', '-') }.join(' ')} or set ARENA_PYTHON)"
          log.puts "#{adapter.name.ljust(12)} #{note}"
          return { name: adapter.name, status: "skipped", note: note }
        end
        cmd[0] = py
      end
      dir = File.join(out, adapter.name)
      FileUtils.rm_rf(dir)
      FileUtils.mkdir_p(dir)
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      ok = system(*cmd, tasks_path, dir, out: File.join(dir, "log.txt"), err: %i[child out])
      secs = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0).round(1)
      problems = ok ? check_output(dir, tasks) : ["exited with #{$?.exitstatus.inspect}; see #{File.join(dir, 'log.txt')}"]
      status = problems.empty? ? "ok" : (ok ? "incomplete" : "failed")
      log.puts "#{adapter.name.ljust(12)} #{status} in #{secs} s#{problems.empty? ? '' : ": #{problems.first(3).join('; ')}"}"
      { name: adapter.name, status: status, seconds: secs, command: [File.basename(cmd[0].to_s), *cmd[1..].map { |c| c.to_s.sub("#{ROOT}/", "") }],
        problems: problems }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  opts = { out: File.join(Arena::ROOT, "out"), results: File.join(Arena::ROOT, "results"), extra: {},
           tasks: Arena::TASKS_PATH, seed: Arena::Blind::DEFAULT_SEED }
  OptionParser.new do |o|
    o.banner = "Usage: ruby benchmarks/arena/run.rb [options]"
    o.on("--only NAMES", "Comma-separated adapter names to run (default: all)") { |v| opts[:only] = v.split(",") }
    o.on("--adapter NAME=COMMAND", "Add or replace an adapter; run as COMMAND tasks.json OUTDIR") do |v|
      name, cmd = v.split("=", 2)
      abort "--adapter needs NAME=COMMAND" if cmd.to_s.empty?
      opts[:extra][name] = cmd
    end
    o.on("--out DIR", "Charts go in DIR/<adapter> (default: benchmarks/arena/out)") { |v| opts[:out] = File.expand_path(v) }
    o.on("--results DIR", "Scores go in DIR (default: benchmarks/arena/results)") { |v| opts[:results] = File.expand_path(v) }
    o.on("--tasks FILE", "Task list (default: benchmarks/arena/tasks.json, made if missing)") { |v| opts[:tasks] = File.expand_path(v) }
    o.on("--seed N", Integer, "Seed for the blind-voting order") { |v| opts[:seed] = v }
  end.parse!
  result = Arena::Runner.run(out: opts[:out], results: opts[:results], tasks_path: opts[:tasks], only: opts[:only],
                             extra: opts[:extra], seed: opts[:seed])
  exit(result[:adapters].any? { |a| a[:status] == "ok" } ? 0 : 1)
end
