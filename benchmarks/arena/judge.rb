#!/usr/bin/env ruby
# frozen_string_literal: true

# Blind judging of Arena charts by Claude (optional; costs API credits).
#
#   ruby benchmarks/arena/judge.rb                     # dry run: what it would send, and an estimate
#   ruby benchmarks/arena/judge.rb --yes               # judge every task
#   ruby benchmarks/arena/judge.rb --yes --max-tasks 3 --model claude-opus-5-5
#
# For each task, the PNGs from every library are put in a seeded random order, labelled
# A, B, C..., and sent with a brief of the task (what it should show, and the data). The
# judge never sees library names or file names, and the PNGs lose their text chunks first.
# It scores each chart 1-10 on readability, labelling, honesty (scales, baselines, missing
# data), aesthetics and overall, with a one-sentence note, and picks the best one. Labels
# are mapped back to libraries afterwards.
#
# Writes results/judge.json and results/judge.md. Needs the `anthropic` gem and credentials
# it can find (`ant auth login`, or ANTHROPIC_API_KEY). Without them it prints how to run it
# and exits 0. One request per task; nothing is sent without --yes.
require_relative "common"
require "fileutils"
require "optparse"
require "time"

module Arena
  module Judge
    DEFAULT_MODEL = "claude-opus-5-5"
    FALLBACK_BETA = "server-side-fallback-2026-07-01"
    CRITERIA = %w[readability labelling honesty aesthetics overall].freeze
    DEFAULT_SEED = 20_261_218
    # List prices per million tokens (input, output) at the time of writing, for the estimate only.
    PRICES = { "claude-opus-5-5" => [4.0, 20.0] }.freeze
    PROMPT_TOKENS = 1_200   # rubric, brief and labels, per request
    OUTPUT_TOKENS = 3_000   # scores, notes and thinking, per request (a guess, on the high side)

    SYSTEM_PROMPT = <<~PROMPT
      You judge charts for a blind comparison of plotting libraries. Each request shows several
      renderings of the same chart task, labelled A, B, C and so on, and a brief that says what the
      chart should show and gives the data. The renderings come from different libraries with their
      default settings; judge only what you see.

      Score every chart from 1 (poor) to 10 (excellent) on:
      - readability: can a reader get the main message quickly? Legible text, no overlaps, sensible
        tick density, marks easy to tell apart.
      - labelling: is the title shown, are axes and units named as the brief asks, are series and
        categories identified (legend or direct labels)?
      - honesty: do the visual encodings match the data? Bars start at zero, scales are not
        misleading, missing values are not drawn as if they were measured, every value in the brief
        is represented, nothing is cropped away.
      - aesthetics: is it clean and pleasant, with balanced layout and colour used with purpose?
      - overall: how good is this chart for a reader of a report?

      Write one plain sentence per chart naming its most important strength or flaw. Compare the
      charts with each other, so the scores separate them where they differ. Then name the best
      chart. Use only the labels given.
    PROMPT

    Plan = Struct.new(:task, :brief, :order, keyword_init: true) # order: [[label, library, png_path], ...]

    module_function

    def labels(n) = ("A".."Z").first(n)

    # One Plan per task with PNGs from at least two libraries, in a seeded order per task.
    def plan(out, seed: DEFAULT_SEED, max_tasks: nil, only: nil, tasks_path: TASKS_PATH)
      libs = Arena.libraries(out).keys
      plans = Arena.tasks(tasks_path).filter_map do |task|
        next if only && !only.include?(task["id"])

        have = libs.select { |lib| File.file?(File.join(out, lib, "#{task['id']}.png")) }
        next if have.length < 2

        shuffled = have.shuffle(random: Random.new(seed + Zlib.crc32(task["id"])))
        order = labels(shuffled.length).zip(shuffled).map { |label, lib| [label, lib, File.join(out, lib, "#{task['id']}.png")] }
        Plan.new(task: task, brief: Arena.brief(task), order: order)
      end
      max_tasks ? plans.first(max_tasks) : plans
    end

    # Approximate image tokens: images are scaled to fit 1568 px on the long edge, then
    # about one token per 750 pixels.
    def image_tokens(png)
      w, h = Arena.png_size(File.binread(png))
      s = [1.0, 1568.0 / [w, h].max].min
      ((w * s) * (h * s) / 750.0).ceil
    end

    def estimate(plans, model)
      input = plans.sum { |p| PROMPT_TOKENS + p.order.sum { |_, _, png| image_tokens(png) } }
      output = plans.length * OUTPUT_TOKENS
      price = PRICES[model]
      { requests: plans.length, images: plans.sum { |p| p.order.length }, input_tokens: input, output_tokens: output,
        usd: price && ((input * price[0] + output * price[1]) / 1e6).round(2) }
    end

    def schema(labels)
      score = { type: "integer", description: "1 (poor) to 10 (excellent)" }
      chart = {
        type: "object",
        properties: { label: { type: "string", enum: labels }, **CRITERIA.to_h { |c| [c, score] },
                      note: { type: "string", description: "One sentence: the chart's most important strength or flaw" } },
        required: ["label", *CRITERIA, "note"],
        additionalProperties: false
      }
      { type: "object",
        properties: { charts: { type: "array", items: chart }, best: { type: "string", enum: labels } },
        required: %w[charts best], additionalProperties: false }
    end

    def content(plan)
      blocks = [{ type: "text", text: "Brief: #{plan.brief}\n\nThere are #{plan.order.length} charts, " \
                                      "labelled #{plan.order.map(&:first).join(', ')}." }]
      plan.order.each do |label, _lib, png|
        blocks << { type: "text", text: "Chart #{label}:" }
        blocks << { type: "image", source: { type: "base64", media_type: "image/png",
                                             data: [Arena.strip_png(File.binread(png))].pack("m0") } }
      end
      blocks << { type: "text", text: "Score every chart and name the best one." }
    end

    # Judges one task. Returns a Hash with status "ok", "refused", "truncated" or "error".
    def judge_one(client, plan, model:, effort:, max_tokens:)
      labels = plan.order.map(&:first)
      by_label = plan.order.to_h { |label, lib, _| [label, lib] }
      base = { task: plan.task["id"], order: by_label }
      message = client.beta.messages.create(
        model: model.to_sym,
        max_tokens: max_tokens,
        system_: [{ type: "text", text: SYSTEM_PROMPT, cache_control: { type: "ephemeral" } }],
        output_config: { effort: effort.to_sym, format: { type: :json_schema, schema: schema(labels) } },
        messages: [{ role: "user", content: content(plan) }],
        betas: [FALLBACK_BETA],
        fallbacks: :default
      )
      served = message.model.to_s
      if message.stop_reason == :refusal
        category = message.respond_to?(:stop_details) && message.stop_details ? message.stop_details.category : nil
        return base.merge(status: "refused", category: category&.to_s, model: served)
      end
      return base.merge(status: "truncated", model: served) if message.stop_reason == :max_tokens

      reply = JSON.parse(message.content.select { |b| b.type == :text }.map(&:text).join)
      scores = {}
      Array(reply["charts"]).each do |c|
        lib = by_label[c["label"]]
        next unless lib

        scores[lib] = CRITERIA.to_h { |k| [k, Integer(c[k]).clamp(1, 10)] }.merge("note" => c["note"].to_s)
      end
      missing = by_label.values - scores.keys
      return base.merge(status: "error", error: "no scores for #{missing.length} chart(s)", model: served) unless missing.empty?

      base.merge(status: "ok", model: served, scores: scores, best: by_label[reply["best"]])
    rescue JSON::ParserError, ArgumentError, TypeError => e
      base.merge(status: "error", error: "unreadable reply (#{e.message[0, 80]})")
    end

    def summarize(results)
      ok = results.select { |r| r[:status] == "ok" }
      libs = ok.flat_map { |r| r[:scores].keys }.uniq.sort
      means = libs.to_h do |lib|
        rows = ok.filter_map { |r| r[:scores][lib] }
        [lib, CRITERIA.to_h { |c| [c, (rows.sum { |s| s[c] }.to_f / rows.length).round(2)] }.merge("tasks" => rows.length)]
      end
      wins = libs.to_h { |lib| [lib, ok.count { |r| r[:best] == lib }] }
      { libraries: means, wins: wins, judged: ok.length, not_judged: results.length - ok.length }
    end

    def markdown(doc)
      s = doc[:summary]
      out = ["# Arena: blind judging", "",
             "Model: #{doc[:model]} (served: #{doc[:served_models].join(', ')}), seed #{doc[:seed]}, " \
             "#{s[:judged]} tasks judged, #{s[:not_judged]} not judged.",
             "The judge saw each task's charts as A, B, C... in a random order, with no library names.", "",
             "| Library | #{CRITERIA.join(' | ')} | best on |", "|---#{'|---' * CRITERIA.length}|---|"]
      s[:libraries].sort_by { |_, m| -m["overall"] }.each do |lib, m|
        out << "| #{lib} | #{CRITERIA.map { |c| format('%.1f', m[c]) }.join(' | ')} | #{s[:wins][lib]}/#{s[:judged]} |"
      end
      out << "" << "Scores are means over judged tasks, 1-10. \"Best on\" counts the tasks where the judge picked that library's chart."
      out << "" << "## Per task" << "" << "| Task | Best | Overall scores | Notes |" << "|---|---|---|---|"
      doc[:tasks].each do |r|
        if r[:status] == "ok"
          overall = r[:scores].sort_by { |_, v| -v["overall"] }.map { |lib, v| "#{lib} #{v['overall']}" }.join(", ")
          notes = r[:scores].map { |lib, v| "**#{lib}**: #{v['note'].tr('|', '/')}" }.join("<br>")
          out << "| #{r[:task]} | #{r[:best]} | #{overall} | #{notes} |"
        else
          out << "| #{r[:task]} | - | #{r[:status]}#{r[:category] ? " (#{r[:category]})" : ''} | #{r[:error]} |"
        end
      end
      out.join("\n") + "\n"
    end

    def credentials?(client)
      !!(client.api_key || client.auth_token || client.credentials)
    end

    HOW_TO = <<~TXT
      To run the judge:
        gem install anthropic                 # or: BUNDLE_WITH=integrations bundle install
        ant auth login                        # or: export ANTHROPIC_API_KEY=...
        ruby benchmarks/arena/judge.rb --yes [--max-tasks N]
    TXT

    # Returns the process exit status. `client:` is for tests and callers with a configured client.
    def main(argv, client: nil, io: $stdout)
      opts = { out: File.join(ROOT, "out"), results: File.join(ROOT, "results"), model: DEFAULT_MODEL, effort: "high",
               seed: DEFAULT_SEED, max_tokens: 16_000, tasks: TASKS_PATH }
      OptionParser.new do |o|
        o.banner = "Usage: ruby benchmarks/arena/judge.rb [--yes] [options]"
        o.on("--yes", "Send the requests (without it, only print the plan and estimate)") { opts[:yes] = true }
        o.on("--max-tasks N", Integer, "Judge at most N tasks") { |v| opts[:max_tasks] = v }
        o.on("--only IDS", "Comma-separated task ids") { |v| opts[:only] = v.split(",") }
        o.on("--model MODEL", "Model (default #{DEFAULT_MODEL})") { |v| opts[:model] = v }
        o.on("--effort LEVEL", "low, medium, high, xhigh or max (default high)") { |v| opts[:effort] = v }
        o.on("--seed N", Integer, "Seed for the A/B/C order") { |v| opts[:seed] = v }
        o.on("--out DIR", "Adapter outputs (default benchmarks/arena/out)") { |v| opts[:out] = File.expand_path(v) }
        o.on("--results DIR", "Where judge.json and judge.md go") { |v| opts[:results] = File.expand_path(v) }
        o.on("--tasks FILE", "Task list (default benchmarks/arena/tasks.json)") { |v| opts[:tasks] = File.expand_path(v) }
      end.parse!(argv)

      unless File.file?(opts[:tasks])
        io.puts "No #{opts[:tasks]}: run `ruby benchmarks/arena/run.rb` first."
        return 0
      end
      plans = plan(opts[:out], seed: opts[:seed], max_tasks: opts[:max_tasks], only: opts[:only], tasks_path: opts[:tasks])
      if plans.empty?
        io.puts "Nothing to judge: no task has PNGs from two or more libraries in #{opts[:out]}. Run run.rb first."
        return 0
      end
      est = estimate(plans, opts[:model])
      io.puts "Plan: #{est[:requests]} requests to #{opts[:model]} (one per task), #{est[:images]} images; " \
              "about #{est[:input_tokens]} input and up to #{est[:output_tokens]} output tokens" \
              "#{est[:usd] ? format(', roughly $%.2f at list price', est[:usd]) : ''}."
      unless opts[:yes]
        io.puts "Dry run: nothing was sent. Add --yes to send #{est[:requests]} requests."
        io.puts HOW_TO
        return 0
      end

      client ||= begin
        require "anthropic"
        Anthropic::Client.new
      rescue LoadError
        io.puts "The judge needs the anthropic gem.\n#{HOW_TO}"
        return 0
      end
      unless credentials?(client)
        io.puts "No Anthropic credentials found.\n#{HOW_TO}"
        return 0
      end

      results = []
      plans.each_with_index do |p, i|
        io.puts "[#{i + 1}/#{plans.length}] #{p.task['id']}"
        results << judge_one(client, p, model: opts[:model], effort: opts[:effort], max_tokens: opts[:max_tokens])
      rescue StandardError => e
        if defined?(Anthropic::Errors::AuthenticationError) && e.is_a?(Anthropic::Errors::AuthenticationError)
          io.puts "Authentication failed (#{e.message[0, 120]}).\n#{HOW_TO}"
          return 1
        end
        results << { task: p.task["id"], order: p.order.to_h { |l, lib, _| [l, lib] }, status: "error",
                     error: "#{e.class}: #{e.message[0, 120]}" }
      end
      doc = { generated_at: Time.now.utc.iso8601, model: opts[:model], effort: opts[:effort], seed: opts[:seed],
              served_models: results.filter_map { |r| r[:model] }.uniq, criteria: CRITERIA,
              summary: summarize(results), tasks: results }
      FileUtils.mkdir_p(opts[:results])
      File.write(File.join(opts[:results], "judge.json"), JSON.pretty_generate(doc))
      File.write(File.join(opts[:results], "judge.md"), markdown(doc))
      io.puts markdown(doc).split("\n## Per task").first
      0
    end
  end
end

exit(Arena::Judge.main(ARGV)) if $PROGRAM_NAME == __FILE__
