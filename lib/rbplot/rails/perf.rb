# frozen_string_literal: true

require "time"

module Rbplot
  module Rails
    # Request timings as charts: live from ActiveSupport::Notifications, or from a log file.
    #
    #   Rbplot::Rails::Perf.subscribe!                  # in an initializer (keeps the last 5,000)
    #   Rbplot::Rails::Perf.figure                      # p50/p95 per action and requests over time
    #   bin/rails rbplot:perf                           # from log/<env>.log, writes tmp/rbplot_perf.html
    module Perf
      Sample = Struct.new(:time, :action, :status, :ms)
      LOG_START = /Processing by (\S+#\S+)/
      LOG_DONE = /Completed (\d{3}) .*? in (\d+(?:\.\d+)?)ms/

      @samples = []
      @limit = 5000
      @lock = Mutex.new

      class << self
        attr_reader :samples

        def subscribe!(limit: 5000)
          @limit = limit
          return @subscription if @subscription

          @subscription = ActiveSupport::Notifications.subscribe("process_action.action_controller") do |event|
            payload = event.payload
            record(Sample.new(Time.now, "#{payload[:controller]}##{payload[:action]}", payload[:status].to_i, event.duration.to_f))
          end
        end

        def record(sample)
          @lock.synchronize do
            @samples << sample
            @samples.shift(@samples.length - @limit) if @samples.length > @limit
          end
        end

        def clear!
          @lock.synchronize { @samples = [] }
        end

        # Samples from a Rails log ("Processing by X#y" ... "Completed 200 OK in 45ms").
        def parse_log(path, max_lines: 2_000_000)
          out = []
          current = nil
          File.foreach(path).with_index do |line, i|
            break if i >= max_lines

            if (m = LOG_START.match(line))
              current = m[1]
            elsif current && (m = LOG_DONE.match(line))
              stamp = line[/\[(\d{4}-\d\d-\d\dT[\d:.]+)/, 1] || line[/at (\d{4}-\d\d-\d\d [\d:]+)/, 1]
              time = stamp ? (Time.parse(stamp) rescue nil) : nil
              out << Sample.new(time, current, m[1].to_i, m[2].to_f)
              current = nil
            end
          end
          out
        end

        # Two panels: p50 and p95 per action (slowest first), and duration over time.
        def figure(samples = @samples, top: 12, title: "Request performance")
          raise InvalidDataError, "No request samples yet" if samples.empty?

          by_action = samples.group_by(&:action).transform_values { |s| s.map(&:ms).sort }
          ranked = by_action.sort_by { |_, ms| -Stats.quantile(ms, 0.95) }.first(top).reverse
          fig, (left, right) = Rbplot.subplots(1, 2, figsize: [13, [4.2, 1.0 + ranked.length * 0.32].max])
          fig.suptitle = title
          left.title = "Slowest actions (ms)"
          left.barh(ranked.map(&:first), ranked.map { |_, ms| Stats.quantile(ms, 0.95) }, label: "p95", alpha: 0.45)
          left.scatter(ranked.map { |_, ms| Stats.quantile(ms, 0.5) }, (0...ranked.length).to_a, label: "p50", marker: :solid_circle)
          timed = samples.select(&:time)
          right.title = "Every request (ms)"
          if timed.empty?
            right.plot(samples.map(&:ms), label: "ms")
          else
            right.scatter(timed.map(&:time), timed.map(&:ms), size: 2.2, alpha: 0.5)
          end
          right.set_yscale(:log) if samples.map(&:ms).max.to_f > 50 * [samples.map(&:ms).min.to_f, 1].max
          fig
        end
      end
    end
  end
end
