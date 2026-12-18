# frozen_string_literal: true

require_relative "test_helper"
require "socket"
require "tmpdir"

class TestRailsProduct < Minitest::Test
  class CountingStore
    attr_reader :hits, :writes

    def initialize
      @data = {}
      @hits = 0
      @writes = 0
    end

    def fetch(key)
      k = Marshal.dump(key)
      if @data.key?(k)
        @hits += 1
        return @data[k]
      end
      @writes += 1
      @data[k] = yield
    end
  end

  def view
    Object.new.extend(Rbplot::Rails::Helpers)
  end

  def with_cache_store(store)
    created = !defined?(::Rails)
    Object.const_set(:Rails, Module.new) if created
    had = ::Rails.respond_to?(:cache)
    old = ::Rails.cache if had
    ::Rails.define_singleton_method(:cache) { store }
    yield
  ensure
    if created
      Object.send(:remove_const, :Rails)
    elsif had
      ::Rails.define_singleton_method(:cache) { old }
    else
      ::Rails.singleton_class.send(:remove_method, :cache)
    end
  end

  def test_chart_cache_modes
    store = CountingStore.new
    builds = 0
    with_cache_store(store) do
      2.times { view.rbplot_chart(cache: true) { |_, ax| builds += 1; ax.bar(%w[a b], [1, 2]) } }
      assert_equal 1, store.writes
      assert_equal 1, store.hits
      assert_equal 2, builds, "cache: true builds the figure, skips rendering"
      html = 2.times.map { view.rbplot_chart(cache: ["orders", 42]) { |_, ax| builds += 1; ax.bar(%w[a b], [1, 2]) } }
      assert_equal 3, builds, "cache: [deps] skips building on a hit"
      assert_equal html[0], html[1]
      assert_includes html[0], "<svg"
    end
  end

  def test_attach_to
    attachment = Struct.new(:calls) do
      def attach(**kw) = calls << kw
    end.new([])
    record = Object.new
    record.define_singleton_method(:chart) { attachment }
    fig, ax = Rbplot.subplots
    ax.bar(%w[a b], [1, 2])
    fig.attach_to(record, :chart)
    call = attachment.calls.first
    assert_equal "image/png", call[:content_type]
    assert_equal "chart.png", call[:filename]
    assert call[:io].read.start_with?("\x89PNG".b)
    assert_match(/\S/, call[:metadata]["alt"])
    fig.attach_to(record, :chart, format: :svg)
    assert_equal "image/svg+xml", attachment.calls.last[:content_type]
  end

  def serve(replies)
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    seen = []
    thread = Thread.new do
      replies.each do |reply|
        sock = server.accept
        head = +""
        head << sock.gets until head.end_with?("\r\n\r\n")
        len = head[/content-length: *(\d+)/i, 1].to_i
        seen << { line: head.lines.first, head: head, body: sock.read(len) }
        body = reply.respond_to?(:call) ? reply.call(port) : reply
        sock.write("HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: #{body.bytesize}\r\nconnection: close\r\n\r\n#{body}")
        sock.close
      end
    end
    yield "http://127.0.0.1:#{port}", seen
  ensure
    thread&.kill
    server&.close
  end

  def fig
    f, ax = Rbplot.subplots(figsize: [4, 3])
    ax.title = "Signups"
    ax.bar(%w[Mon Tue], [3, 5])
    f
  end

  def test_share_slack_upload_flow
    replies = [
      ->(port) { JSON.generate(ok: true, upload_url: "http://127.0.0.1:#{port}/upload", file_id: "F1") },
      "OK",
      JSON.generate(ok: true, files: [{ id: "F1" }])
    ]
    serve(replies) do |url, seen|
      res = Rbplot::Share.slack(fig, channel: "C1", token: "xoxb-test", comment: "Weekly", api: url)
      assert res["ok"]
      assert_match(%r{POST /files.getUploadURLExternal}, seen[0][:line])
      assert_match(/authorization: Bearer xoxb-test/i, seen[0][:head])
      assert_match(/filename=chart.png/, seen[0][:body])
      assert seen[1][:body].b.start_with?("\x89PNG".b)
      done = JSON.parse(seen[2][:body])
      assert_equal "C1", done["channel_id"]
      assert_equal "Signups", done["files"][0]["title"]
    end
  end

  def test_share_slack_errors_and_teams
    serve([JSON.generate(ok: false, error: "missing_scope")]) do |url, _|
      err = assert_raises(Rbplot::Share::ShareError) { Rbplot::Share.slack(fig, channel: "C1", token: "t", api: url) }
      assert_match(/missing_scope/, err.message)
    end
    serve(["{}"]) do |url, seen|
      assert Rbplot::Share.teams(fig, webhook_url: "#{url}/hook", title: "Signups")
      card = JSON.parse(seen[0][:body])["attachments"][0]["content"]
      assert_equal "AdaptiveCard", card["type"]
      assert card["body"].any? { |b| b["type"] == "Image" && b["url"].start_with?("data:image/png;base64,") }
    end
  end

  def test_perf_from_log
    Dir.mktmpdir do |dir|
      log = File.join(dir, "development.log")
      File.write(log, <<~LOG)
        I, [2026-12-18T10:00:00.000001 #1]  INFO -- : Started GET "/" for 127.0.0.1 at 2026-12-18 10:00:00 +0000
        I, [2026-12-18T10:00:00.000002 #1]  INFO -- : Processing by HomeController#index as HTML
        I, [2026-12-18T10:00:00.050000 #1]  INFO -- : Completed 200 OK in 48ms (Views: 30.1ms | ActiveRecord: 4.2ms)
        I, [2026-12-18T10:00:01.000002 #1]  INFO -- : Processing by OrdersController#show as HTML
        I, [2026-12-18T10:00:01.300000 #1]  INFO -- : Completed 404 Not Found in 312.5ms (ActiveRecord: 1.0ms)
        I, [2026-12-18T10:00:02.000002 #1]  INFO -- : Processing by HomeController#index as HTML
        I, [2026-12-18T10:00:02.050000 #1]  INFO -- : Completed 200 OK in 52ms
      LOG
      samples = Rbplot::Rails::Perf.parse_log(log)
      assert_equal 3, samples.length
      assert_equal ["OrdersController#show", 404, 312.5], samples[1].to_a.drop(1)
      svg = Rbplot::Rails::Perf.figure(samples).to_svg
      assert_includes svg, ">OrdersController#show<"
    end
  end

  def run_generator(klass, args, dir)
    FileUtils.mkdir_p(File.join(dir, "config"))
    File.write(File.join(dir, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
    out = StringIO.new
    $stdout, old = out, $stdout
    klass.start(args, destination_root: dir)
  ensure
    $stdout = old
  end

  def compile_erb(path)
    src = ActionView::Template::Handlers::ERB::Erubi.new(File.read(path)).src
    RubyVM::InstructionSequence.compile(src)
  end

  def test_generators
    begin
      require "rails/generators"
      require "action_view"
      require_relative "../lib/generators/rbplot/dashboard/dashboard_generator"
      require_relative "../lib/generators/rbplot/digest/digest_generator"
    rescue LoadError
      skip "railties not installed (BUNDLE_WITH=integrations bundle install)"
    end
    Dir.mktmpdir do |dir|
      run_generator(Rbplot::Generators::DashboardGenerator, %w[Order created_at total --group plan], dir)
      controller = File.read(File.join(dir, "app/controllers/orders_dashboard_controller.rb"))
      RubyVM::InstructionSequence.compile(controller)
      assert_includes controller, "Order.where(created_at:"
      assert_includes controller, "group(:plan).sum(:total)"
      compile_erb(File.join(dir, "app/views/orders_dashboard/index.html.erb"))
      view = File.read(File.join(dir, "app/views/orders_dashboard/index.html.erb"))
      assert_includes view, "ax.hist(@scope, column: :total"
      assert_includes File.read(File.join(dir, "config/routes.rb")), %(get "orders_dashboard")

      run_generator(Rbplot::Generators::DigestGenerator, %w[weekly_kpis --every week --to ops@example.com], dir)
      RubyVM::InstructionSequence.compile(File.read(File.join(dir, "app/jobs/weekly_kpis_digest_job.rb")))
      mailer = File.read(File.join(dir, "app/mailers/weekly_kpis_digest_mailer.rb"))
      RubyVM::InstructionSequence.compile(mailer)
      assert_includes mailer, "attach_rbplot(fig, name: name, dark: true)"
      compile_erb(File.join(dir, "app/views/weekly_kpis_digest_mailer/digest.html.erb"))
    end
  end
end
