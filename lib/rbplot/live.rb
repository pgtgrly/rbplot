# frozen_string_literal: true

require "json"

module Rbplot
  # Server side of live charts: append points to a chart that is already on the page.
  #
  #   # view (Rails): a WebGL chart subscribed to a Turbo Stream
  #   <%= rbplot_live_chart(stream: "orders", window: 3600) { |fig, ax| ax.plot(@times, @counts, label: "orders") } %>
  #
  #   # anywhere on the server (a job, a model callback):
  #   Rbplot::Live.broadcast("orders", series: "orders", x: Time.current, y: Order.count)
  #
  # Without Turbo, send Rbplot::Live.payload(...) as JSON over any channel and dispatch it
  # in the page: document.dispatchEvent(new CustomEvent("rbplot:append", { detail: payload })).
  module Live
    module_function

    # The append message: { stream:, series:, x: [...], y: [...] }. `series` is a label or a
    # layer index; x accepts Time, Date and numbers (times become epoch seconds).
    def payload(stream, x:, y:, series: 0)
      xs = Array(x).map { |v| time_like?(v) ? epoch(v) : v }
      ys = Array(y).map { |v| v.nil? ? nil : v.to_f }
      raise InvalidDataError, "x and y need the same length (#{xs.length} vs #{ys.length})" unless xs.length == ys.length

      { stream: stream.to_s, series: series.is_a?(Integer) ? series : series.to_s, x: xs, y: ys }
    end

    # A <turbo-stream action="rbplot_append"> element carrying the payload.
    def turbo_stream(stream, **data)
      json = Rbplot.script_json(payload(stream, **data))
      %(<turbo-stream action="rbplot_append" target="#{escape(stream)}"><template>#{json}</template></turbo-stream>)
    end

    # Broadcasts with turbo-rails (Turbo::StreamsChannel) to subscribers of `channel`
    # (the stream name unless given).
    def broadcast(stream, channel: stream, **data)
      unless defined?(::Turbo::StreamsChannel)
        raise BackendUnavailableError, "Rbplot::Live.broadcast needs turbo-rails; use Rbplot::Live.payload with your own channel"
      end

      ::Turbo::StreamsChannel.broadcast_stream_to(channel, content: turbo_stream(stream, **data))
    end

    def time_like?(v)
      v.is_a?(::Time) || v.is_a?(::Date) || (defined?(::ActiveSupport::TimeWithZone) && v.is_a?(::ActiveSupport::TimeWithZone))
    end

    def epoch(v)
      v.is_a?(::Date) && !v.is_a?(::DateTime) ? ::Time.utc(v.year, v.month, v.day).to_f : v.to_time.to_f
    end

    def escape(s)
      s.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
    end
  end
end
