# frozen_string_literal: true

module Rbplot
  # Word-scale charts: small graphics that sit inside a sentence at the height of the text,
  # for emails, reports, Slack-style summaries and dashboards.
  #
  #   Rbplot.sentence("Revenue rose {spark:12,14,13,18,21} to ₹4.2 cr, {bar:42/50} of target, {delta:+12%} on last month.")
  #
  # Tokens: {spark:v1,v2,...}  {bar:value/max}  {delta:+12%}  {dots:filled/total}  {range:lo,value,hi}
  # Returns HTML (a <span> of text and inline SVG). Each graphic has an aria-label with its
  # numbers, so screen readers and text-only email clients still get the facts.
  module Sentence
    TOKEN = /\{(spark|bar|delta|dots|range):([^}]*)\}/

    module_function

    def render(text, color: nil, theme: nil, height: 14)
      t = Theme.resolve(theme)
      c = color ? Color.resolve(color) : t.color_at(0)
      muted = t.respond_to?(:grid_color) ? t.grid_color : "#d4d4d8"
      parts = text.to_s.split(TOKEN, -1)
      out = +%(<span class="rbplot-sentence">)
      i = 0
      while i < parts.length
        out << esc(parts[i]) if parts[i]
        if parts[i + 1]
          out << graphic(parts[i + 1], parts[i + 2].to_s, c, muted, t, height.to_f)
          i += 3
        else
          i += 1
        end
      end
      out << "</span>"
      out
    end

    def graphic(kind, arg, color, muted, theme, h)
      case kind
      when "spark"
        vals = arg.split(",").map { |v| Float(v.strip) }
        raise InvalidDataError, "{spark:} needs at least 2 numbers" if vals.length < 2

        svg = Sparkline.new(vals, width: h * 3.6, height: h + 4, color: color, fill: false, theme: theme,
                                  accessible_title: "trend #{vals.map { |v| fmt(v) }.join(", ")}").to_svg
        inline(svg, "trend from #{fmt(vals.first)} to #{fmt(vals.last)}")
      when "bar"
        v, max = arg.split("/").map { |x| Float(x.strip) }
        raise InvalidDataError, "{bar:} needs value/max" unless v && max&.positive?

        w = h * 4
        fill = (v / max).clamp(0.0, 1.0) * w
        svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="#{w.round(1)}" height="#{h}" viewBox="0 0 #{w.round(1)} #{h}">) +
              %(<rect x="0" y="#{(h * 0.25).round(1)}" width="#{w.round(1)}" height="#{(h * 0.5).round(1)}" rx="2" fill="#{muted}"/>) +
              %(<rect x="0" y="#{(h * 0.25).round(1)}" width="#{fill.round(1)}" height="#{(h * 0.5).round(1)}" rx="2" fill="#{color}"/></svg>)
        inline(svg, "#{fmt(v)} of #{fmt(max)} (#{(v / max * 100).round}%)")
      when "delta"
        s = arg.strip
        num = Float(s.delete("%+,"))
        up = num.positive?
        col = up ? "#0f766e" : (num.negative? ? "#be123c" : theme.text_color)
        arrow = up ? "M0,#{h} L#{h / 2},#{h * 0.2} L#{h},#{h}Z" : "M0,#{h * 0.2} L#{h / 2},#{h} L#{h},#{h * 0.2}Z"
        svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="#{(h * 0.8).round(1)}" height="#{(h * 0.8).round(1)}" viewBox="0 0 #{h} #{h}"><path d="#{arrow}" fill="#{col}"/></svg>)
        %(<span style="color:#{col};white-space:nowrap">#{inline(svg, "#{up ? "up" : "down"} #{s.delete("+-")}")}#{esc(s)}</span>)
      when "dots"
        filled, total = arg.split("/").map { |x| Integer(x.strip) }
        raise InvalidDataError, "{dots:} needs filled/total up to 20" unless total&.between?(1, 20) && filled.between?(0, total)

        r = h * 0.3
        step = h * 0.72
        circles = (0...total).map { |k| %(<circle cx="#{(r + k * step).round(1)}" cy="#{(h / 2).round(1)}" r="#{r.round(1)}" fill="#{k < filled ? color : muted}"/>) }.join
        w = (2 * r + (total - 1) * step).round(1)
        inline(%(<svg xmlns="http://www.w3.org/2000/svg" width="#{w}" height="#{h}" viewBox="0 0 #{w} #{h}">#{circles}</svg>), "#{filled} of #{total}")
      when "range"
        lo, v, hi = arg.split(",").map { |x| Float(x.strip) }
        raise InvalidDataError, "{range:} needs lo,value,hi" unless hi && hi > lo

        w = h * 4
        x = ((v - lo) / (hi - lo)).clamp(0.0, 1.0) * (w - 4) + 2
        svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="#{w}" height="#{h}" viewBox="0 0 #{w} #{h}">) +
              %(<line x1="2" y1="#{h / 2}" x2="#{w - 2}" y2="#{h / 2}" stroke="#{muted}" stroke-width="2" stroke-linecap="round"/>) +
              %(<circle cx="#{x.round(1)}" cy="#{h / 2}" r="#{(h * 0.28).round(1)}" fill="#{color}"/></svg>)
        inline(svg, "#{fmt(v)} in a range of #{fmt(lo)} to #{fmt(hi)}")
      end
    end

    def inline(svg, label)
      body = svg.sub(/<svg\b/) { %(<svg role="img" aria-label="#{esc(label)}" style="display:inline-block;vertical-align:-0.15em;margin:0 0.2em") }
      body.gsub(/<title>.*?<\/title>/m, "")
    end

    def esc(str)
      str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;").gsub("'", "&#39;")
    end

    def fmt(v)
      v == v.round ? v.round.to_s : v.round(2).to_s
    end
  end

  def self.sentence(text, **opts) = Sentence.render(text, **opts)

  class Figure
    # Adds a footer "receipt" from the verification manifest: how many values are drawn,
    # missing or off-chart, the data fingerprint, and how many checks passed. Returns self.
    #   fig.receipt!(source: "Finance DW, orders table")
    def receipt!(source: nil)
      m = verify
      acct = m[:data_accounting]
      d = acct.detail.is_a?(Hash) ? acct.detail : {}
      checked = m.properties.values.reject { |p| p.method == :heuristic || p.status == :not_applicable }
      passed = checked.count { |p| p.status == :passed }
      warned = checked.count { |p| p.status == :warning }
      bits = []
      bits << "Source: #{source}" if source
      if d[:values]
        bits << "#{Ticker.format_number(d[:drawn], style: :auto)} of #{Ticker.format_number(d[:values], style: :auto)} values drawn"
        bits << "#{d[:missing]} missing" if d[:missing].to_i.positive?
        bits << "#{d[:outside_limits]} off-chart" if d[:outside_limits].to_i.positive?
      end
      bits << "data #{m.fingerprint.delete_prefix("sha256:")[0, 10]}"
      bits << "#{passed}/#{checked.length} checks passed#{warned.positive? ? ", #{warned} with warnings" : ""}"
      line = bits.join(" · ")
      caption(@caption && !@caption.empty? && !@caption.include?(" checks passed") ? "#{@caption}\n#{line}" : line)
      self
    end
  end

  # A before/after chart from two figures with one bar or line series each (or from a
  # figure and one of its committed revisions).
  #   Rbplot.diff_chart(old_fig, new_fig)       # or fig.diff_chart("HEAD~1")
  def self.diff_chart(before, after, title: nil, **opts)
    pick = lambda do |fig|
      s = fig.axes.flat_map(&:series).find { |x| x.is_a?(Artist::BarSeries) || x.is_a?(Artist::Line2D) }
      raise InvalidDataError, "diff_chart needs a bar or line series in each figure" unless s

      if s.is_a?(Artist::BarSeries)
        call = s.source_call.is_a?(Hash) ? s.source_call : nil
        cats = call && call[:args].first.is_a?(Array) ? call[:args].first.map(&:to_s) : s.positions
        [cats, s.values]
      else
        [s.x, s.y]
      end
    end
    bx, by = pick.call(before)
    ax_, ay = pick.call(after)
    keys = (bx | ax_)
    bmap = bx.zip(by).to_h
    amap = ax_.zip(ay).to_h
    fig = Rbplot.figure(title: title || after.suptitle || after.axes.first&.title || "What changed")
    fig.gca.delta(keys, keys.map { |k| bmap[k] }, keys.map { |k| amap[k] }, **opts)
    fig
  end

  class Figure
    def diff_chart(ref = "HEAD~1", **opts)
      older = Agent::Spec.from_spec(revision(ref).spec, validate: false, allow_files: true)
      Rbplot.diff_chart(older, self, **opts)
    end
  end
end
