# frozen_string_literal: true

require_relative "test_helper"
require "socket"
require "stringio"
require "rbconfig"
require_relative "../benchmarks/arena/run"
require_relative "../benchmarks/arena/judge"
require_relative "../benchmarks/nl2chart/leaderboard"

# The Arena tooling (runner, blind-vote data, judge against a local fake Messages API) and the
# NL-to-chart leaderboard. Nothing here touches the network.
class TestArena < Minitest::Test
  LIBS = %w[libalpha libbeta libgamma].freeze
  TASKS = [
    { "id" => "bar", "kind" => "bar", "title" => "Orders by day", "xlabel" => "Day", "ylabel" => "Orders",
      "x" => %w[Mon Tue Wed], "y" => [61, 39, 70] },
    { "id" => "pie", "kind" => "pie", "title" => "Traffic share", "labels" => %w[Mobile Desktop], "values" => [60, 40] }
  ].freeze

  def png_bytes
    @png_bytes ||= begin
      fig = Rbplot.figure(title: "x", figsize: [2, 1.5])
      fig.gca.bar(%w[a b], [1, 2])
      fig.to_png
    end
  end

  # A PNG with a tEXt chunk naming the library, as matplotlib writes "Software: Matplotlib".
  def png_with_text(text)
    data = "Software\0#{text}".b
    chunk = [data.bytesize].pack("N") + "tEXt".b + data + [Zlib.crc32("tEXt#{data}")].pack("N")
    png_bytes.byteslice(0, 33) + chunk + png_bytes.byteslice(33..)
  end

  def with_fake_outputs
    Dir.mktmpdir do |dir|
      tasks = File.join(dir, "tasks.json")
      File.write(tasks, JSON.generate({ version: 1, tasks: TASKS }))
      out = File.join(dir, "out")
      LIBS.each do |lib|
        FileUtils.mkdir_p(File.join(out, lib))
        TASKS.each { |t| File.binwrite(File.join(out, lib, "#{t['id']}.png"), png_with_text(lib)) }
        File.write(File.join(out, lib, "meta.json"), JSON.generate({ library: lib, version: "1.0", tasks: {} }))
      end
      yield dir, tasks, out, File.join(dir, "results")
    end
  end

  # --- shared helpers -------------------------------------------------------------------

  def test_strip_png_drops_text_and_keeps_pixels
    tagged = png_with_text("libalpha")
    assert_includes tagged, "libalpha"
    stripped = Arena.strip_png(tagged)
    refute_includes stripped, "libalpha"
    refute_includes stripped, "tEXt"
    assert_equal png_bytes, stripped
    assert_equal Arena.png_size(png_bytes), Arena.png_size(stripped)
  end

  def test_brief_describes_data_without_library_names
    brief = Arena.brief(TASKS.first)
    assert_includes brief, "Orders by day"
    assert_includes brief, "Mon: 61"
    gaps = { "id" => "g", "kind" => "line", "title" => "T", "x" => %w[2024-01-01 2024-02-01 2024-03-01], "y" => [1, nil, 3] }
    assert_match(/1 values are missing/, Arena.brief(gaps))
  end

  # --- runner ---------------------------------------------------------------------------

  def test_runner_runs_rbplot_and_an_external_adapter_then_scores
    with_fake_outputs do |dir, tasks, _out, _results|
      fake = File.join(dir, "fake_adapter.rb")
      File.binwrite(File.join(dir, "fake.png"), png_bytes)
      File.write(fake, <<~RUBY)
        require "json"
        tasks = JSON.parse(File.read(ARGV[0]))["tasks"]
        meta = {}
        tasks.each do |t|
          File.write(File.join(ARGV[1], t["id"] + ".svg"), %(<svg xmlns="http://www.w3.org/2000/svg"><text>\#{t["title"]}</text></svg>))
          File.binwrite(File.join(ARGV[1], t["id"] + ".png"), File.binread(#{File.join(dir, 'fake.png').inspect}))
          meta[t["id"]] = { render_ms: 1.5, deterministic: true }
        end
        File.write(File.join(ARGV[1], "meta.json"), JSON.generate({ library: "fake", version: "0.1", tasks: meta }))
      RUBY
      out = File.join(dir, "run_out")
      results = File.join(dir, "run_results")
      log = StringIO.new
      res = Arena::Runner.run(out: out, results: results, tasks_path: tasks, only: %w[rbplot fake],
                              extra: { "fake" => "#{RbConfig.ruby} #{fake}" }, log: log)
      assert_equal %w[ok ok], res[:adapters].map { |a| a[:status] }, log.string
      objective = JSON.parse(File.read(File.join(results, "objective.json")))
      assert_equal %w[fake rbplot], objective["summary"].keys.sort
      assert_equal "2/2", objective["summary"]["rbplot"]["title_as_text"]
      pairs = JSON.parse(File.read(File.join(results, "pairs.json")))
      assert_equal %w[bar pie], pairs["tasks"].map { |t| t["task"] }
      assert(pairs["tasks"].all? { |t| t["entries"].length == 2 && t["pairs"].length == 1 })
      assert File.file?(File.join(results, "run.json"))
    end
  end

  def test_runner_skips_python_adapters_without_python
    adapter = Arena::Runner.discover.find { |a| a.name == "matplotlib" }
    assert_equal %w[matplotlib numpy], adapter.requires
    old = ENV["ARENA_PYTHON"]
    ENV["ARENA_PYTHON"] = "/nonexistent/python"
    Dir.mktmpdir do |dir|
      log = StringIO.new
      r = Arena::Runner.run_adapter(adapter, File.join(dir, "t.json"), [], dir, log)
      assert_equal "skipped", r[:status]
      assert_match(/pip install matplotlib numpy/, r[:note])
    end
  ensure
    ENV["ARENA_PYTHON"] = old
  end

  def test_check_output_reports_contract_problems
    Dir.mktmpdir do |dir|
      assert_equal ["no meta.json"], Arena::Runner.check_output(dir, TASKS)
      File.write(File.join(dir, "meta.json"), JSON.generate({ library: "x", tasks: { "bar" => { render_ms: 2 } } }))
      File.write(File.join(dir, "bar.svg"), "<svg/>")
      problems = Arena::Runner.check_output(dir, TASKS)
      assert_includes problems, %(meta.json has no "version")
      assert_includes problems, "bar: no png"
      assert_includes problems, "pie: no svg or png"
      assert_includes problems, "pie: no render_ms in meta.json"
    end
  end

  # --- blind-vote data -------------------------------------------------------------------

  def test_blind_pairs_are_anonymous_and_seeded
    with_fake_outputs do |_dir, tasks, out, results|
      doc = Arena::Blind.run(out, results, seed: 7, salt: "s1", tasks_path: tasks)
      json = File.read(File.join(results, "pairs.json"))
      LIBS.each { |lib| refute_includes json, lib }
      assert_equal "rbplot-arena-pairs/1", doc[:format]
      task = doc[:tasks].first
      assert_equal 3, task[:entries].length
      assert_equal 3, task[:pairs].length
      ids = task[:entries].map { |e| e[:id] }
      assert(task[:pairs].all? { |a, b| ids.include?(a) && ids.include?(b) && a != b })
      task[:entries].each do |e|
        png = File.binread(File.join(results, e[:png]))
        refute_includes png, "tEXt"
        assert_equal [e[:width], e[:height]], Arena.png_size(png)
      end
      reveal = JSON.parse(File.read(File.join(results, "pairs-reveal.json")))["ids"]
      assert_equal LIBS.sort, ids.map { |id| reveal[id]["library"] }.sort
      order = ids.map { |id| reveal[id]["library"] }
      again = Arena::Blind.run(out, results, seed: 7, salt: "s2", tasks_path: tasks)
      reveal2 = JSON.parse(File.read(File.join(results, "pairs-reveal.json")))["ids"]
      assert_equal order, again[:tasks].first[:entries].map { |e| reveal2[e[:id]]["library"] }, "same seed, same order"
      refute_equal ids, again[:tasks].first[:entries].map { |e| e[:id] }, "fresh salt, fresh ids"
    end
  end

  # --- judge ------------------------------------------------------------------------------

  def test_judge_dry_run_sends_nothing
    with_fake_outputs do |_dir, tasks, out, results|
      io = StringIO.new
      client = Object.new
      def client.beta = raise("no request may be made without --yes")
      assert_equal 0, Arena::Judge.main(["--out", out, "--results", results, "--tasks", tasks], client: client, io: io)
      assert_match(/Plan: 2 requests to claude-opus-5-5/, io.string)
      assert_match(/Dry run: nothing was sent/, io.string)
      refute File.exist?(File.join(results, "judge.json"))
    end
  end

  def test_judge_without_credentials_explains_and_exits_zero
    keys = %w[ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_PROFILE ANTHROPIC_FEDERATION_RULE_ID ANTHROPIC_ORGANIZATION_ID
              ANTHROPIC_IDENTITY_TOKEN ANTHROPIC_IDENTITY_TOKEN_FILE ANTHROPIC_CONFIG_DIR ANTHROPIC_BASE_URL]
    saved = keys.to_h { |k| [k, ENV[k]] }
    with_fake_outputs do |dir, tasks, out, results|
      keys.each { |k| ENV.delete(k) }
      ENV["ANTHROPIC_CONFIG_DIR"] = File.join(dir, "no-config")
      ENV["ANTHROPIC_BASE_URL"] = "http://127.0.0.1:9" # never the real API, whatever happens
      io = StringIO.new
      assert_equal 0, Arena::Judge.main(["--yes", "--out", out, "--results", results, "--tasks", tasks], io: io)
      assert_match(/To run the judge/, io.string)
      refute File.exist?(File.join(results, "judge.json"))
    end
  ensure
    saved&.each { |k, v| v ? ENV[k] = v : ENV.delete(k) }
  end

  # Serves canned Messages API replies and records each request (as in test_vision.rb).
  def with_fake_api(replies)
    server = TCPServer.new("127.0.0.1", 0)
    requests = []
    thread = Thread.new do
      replies.each do |reply|
        sock = server.accept
        head = +""
        head << sock.gets until head.end_with?("\r\n\r\n")
        len = head[/content-length: *(\d+)/i, 1].to_i
        requests << { head: head, body: JSON.parse(sock.read(len)) }
        body = JSON.generate(reply)
        sock.write("HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: #{body.bytesize}\r\nconnection: close\r\n\r\n#{body}")
        sock.close
      end
    end
    yield "http://127.0.0.1:#{server.addr[1]}", requests
  ensure
    thread&.kill
    server&.close
  end

  def api_reply(text, stop: "end_turn")
    { id: "msg_1", type: "message", role: "assistant", model: "claude-opus-5-5", stop_reason: stop, stop_sequence: nil,
      content: [{ type: "text", text: text }], usage: { input_tokens: 10, output_tokens: 10 } }
  end

  def scores(label, overall, note)
    { label: label, readability: overall, labelling: overall, honesty: overall, aesthetics: overall, overall: overall, note: note }
  end

  def test_judge_blind_request_and_label_mapping
    begin
      require "anthropic"
    rescue LoadError
      skip "anthropic gem not installed (BUNDLE_WITH=integrations bundle install)"
    end
    good = { charts: [scores("A", 9, "Clear and honest."), scores("B", 5, "Crowded ticks."), scores("C", 12, "Tiny.")], best: "A" }
    replies = [api_reply(JSON.generate(good)), api_reply("", stop: "refusal")]
    with_fake_outputs do |_dir, tasks, out, results|
      with_fake_api(replies) do |url, requests|
        client = Anthropic::Client.new(api_key: "test-key", base_url: url, max_retries: 0)
        io = StringIO.new
        code = Arena::Judge.main(["--yes", "--out", out, "--results", results, "--tasks", tasks, "--seed", "3"], client: client, io: io)
        assert_equal 0, code, io.string
        assert_equal 2, requests.length

        body = requests.first[:body]
        assert_equal "claude-opus-5-5", body["model"]
        assert_equal "default", body["fallbacks"]
        assert_match(/anthropic-beta: server-side-fallback-2026-07-01/i, requests.first[:head])
        assert_equal "json_schema", body.dig("output_config", "format", "type")
        assert_equal %w[A B C], body.dig("output_config", "format", "schema", "properties", "best", "enum")
        blocks = body["messages"][0]["content"]
        images = blocks.select { |b| b["type"] == "image" }
        assert_equal 3, images.length
        images.each { |img| refute_includes img.dig("source", "data").unpack1("m0"), "tEXt" }
        visible = JSON.generate([body["system"], blocks.reject { |b| b["type"] == "image" }])
        LIBS.each { |lib| refute_includes visible, lib, "the judge must not see library names" }
        assert_includes visible, "Orders by day"

        doc = JSON.parse(File.read(File.join(results, "judge.json")))
        first = doc["tasks"][0]
        assert_equal "ok", first["status"]
        winner = first["order"]["A"]
        assert_equal winner, first["best"]
        assert_equal 9, first["scores"][winner]["overall"]
        assert_equal 10, first["scores"][first["order"]["C"]]["overall"], "scores are clamped to 1-10"
        assert_equal "refused", doc["tasks"][1]["status"]
        assert_equal 1, doc["summary"]["judged"]
        assert_equal 1, doc["summary"]["wins"][winner]
        assert_in_delta 9.0, doc["summary"]["libraries"][winner]["overall"]
        md = File.read(File.join(results, "judge.md"))
        assert_match(/\| #{winner} \| 9\.0/, md)
        assert_match(/refused/, md)
      end
    end
  end

  def test_judge_order_is_seeded_per_task
    with_fake_outputs do |_dir, tasks, out, _results|
      a = Arena::Judge.plan(out, seed: 1, tasks_path: tasks).map { |p| p.order.map { |o| o[1] } }
      b = Arena::Judge.plan(out, seed: 1, tasks_path: tasks).map { |p| p.order.map { |o| o[1] } }
      assert_equal a, b
      assert_equal 1, Arena::Judge.plan(out, seed: 1, max_tasks: 1, tasks_path: tasks).length
      seeds = (1..20).map { |s| Arena::Judge.plan(out, seed: s, tasks_path: tasks).first.order.map { |o| o[1] } }.uniq
      assert_operator seeds.length, :>, 1, "different seeds give different orders"
    end
  end

  # --- NL-to-chart leaderboard -------------------------------------------------------------

  def test_leaderboard_pools_runs_and_lists_references_as_baseline
    Dir.mktmpdir do |dir|
      lines = NL2Chart::TASKS.each_with_index.map do |t, i|
        { model: "model-x", format: "rbplot", run: "r1", id: t["id"], valid: 1, renders: 1, type: 1, data: i.even? ? 1 : 0, clean: 1 }
      end
      File.write(File.join(dir, "model-x-rbplot-1.jsonl"), lines.map { |l| JSON.generate(l) }.join("\n"))
      doc = NL2Chart::Leaderboard.write(dir)
      assert_equal 2, doc[:baseline].length
      assert(doc[:baseline].all? { |r| r[:overall] == 1.0 && r[:baseline] })
      row = doc[:models].first
      assert_equal "model-x", row[:model]
      assert_in_delta 0.5, row[:pass_rate]["data"]
      assert_in_delta 0.9, row[:overall]
      md = File.read(File.join(dir, "leaderboard.md"))
      assert_match(/\| model-x \| rbplot \| 1 \| 100% \| 100% \| 100% \| 50% \| 100% \| 90% \|/, md)
      assert_match(/reference answers \(baseline\)/, md)
    end
  end

  def test_published_leaderboard_has_only_the_baseline
    doc = JSON.parse(File.read(File.expand_path("../benchmarks/nl2chart/results/leaderboard.json", __dir__)))
    assert_empty doc["models"]
    assert_equal %w[rbplot vega_lite], doc["baseline"].map { |r| r["format"] }.sort
  end

  # --- MCP registry entry --------------------------------------------------------------------

  def test_server_json_matches_the_gem
    doc = JSON.parse(File.read(File.expand_path("../server.json", __dir__)))
    assert_equal Rbplot::VERSION, doc["version"]
    pkg = doc["packages"].first
    assert_equal Rbplot::VERSION, pkg["version"]
    assert_equal "rbplot", pkg["identifier"]
    assert_equal "stdio", pkg.dig("transport", "type")
    assert_equal ["mcp"], pkg["packageArguments"].map { |a| a["value"] }
    assert_match(%r{\A[a-zA-Z0-9.-]+/[a-zA-Z0-9._-]+\z}, doc["name"])
    assert_operator doc["description"].length, :<=, 100
    assert_includes File.read(File.expand_path("../lib/rbplot/agent/tools.rb", __dir__)),
                    pkg["environmentVariables"].first["name"]
  end
end
