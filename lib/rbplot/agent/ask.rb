# frozen_string_literal: true

module Rbplot
  module Agent
    # Answers questions about a chart from its data, never from pixels:
    #
    #   fig.ask("Which month peaked?")            # => "Revenue peaked in Nov at 66,000."
    #   fig.ask("What was signups in March?")
    #   fig.ask("How much did revenue grow from Jan to Jun?")
    #   fig.ask("Which series is higher overall?")
    #
    # Understands peaks and lows, totals, averages, trends, a value at a point, the change
    # between two points, counts and comparisons between series. Anything else gets an
    # honest "can't answer" rather than a guess. The answer carries the evidence used.
    module Ask
      Answer = Struct.new(:text, :value, :intent, :evidence, keyword_init: true) do
        def answered?
          !value.nil?
        end

        def to_s
          text
        end

        def to_h
          { text: text, value: value, intent: intent, evidence: evidence }
        end
      end

      Point = Struct.new(:label, :x, :y)
      Series = Struct.new(:name, :points)

      HELP = "I can answer about the highest and lowest values, totals, averages, trends, " \
             "a value at a point, the change between two points, and comparisons between series."

      module_function

      MONTHS = %w[january february march april may june july august september october november december].freeze

      def ask(fig, question)
        answer = answer_for(fig, question)
        answer.text = answer.text.sub(/\A[a-z]/, &:upcase)
        answer
      end

      def answer_for(fig, question)
        q = question.to_s.downcase.strip.gsub(/\b(#{MONTHS.join('|')})\b/) { Regexp.last_match(1)[0, 3] }
        all = series_of(fig)
        return Answer.new(text: "This chart has no data series I can read.", intent: :none) if all.empty?

        words = q.scan(/[[:alnum:]]+/).map { |w| w.chomp("s") }
        chosen = all.select do |s|
          next false unless s.name

          name = s.name.downcase
          q.include?(name) || name.scan(/[[:alnum:]]+/).map { |w| w.chomp("s") }.all? { |w| words.include?(w) }
        end
        list = chosen.empty? ? all : chosen

        intent = detect_intent(q, list)
        send("answer_#{intent}", q, list, all)
      end

      def detect_intent(q, list)
        return :change if q.match?(/\bfrom\b.+\bto\b|\bbetween\b.+\band\b/) && point_mentions(q, list).length >= 2
        if list.length > 1 && q.match?(/\bwhich\b.*\b(higher|bigger|larger|greater|more|ahead|lead)|\bcompare|\bversus\b|\bvs\.?\s|\bhigher overall\b/)
          return :compare
        end
        return :max if q.match?(/highest|peak|maximum|\bmax\b|\bmost\b|largest|biggest|\bbest\b|\btop\b/)
        return :min if q.match?(/lowest|minimum|\bmin\b|\bleast\b|smallest|\bworst\b|\bbottom\b|trough/)
        return :total if q.match?(/\btotal|\bsum\b|altogether|combined|overall/)
        return :mean if q.match?(/average|\bmean\b|typical/)
        return :trend if q.match?(/trend|increas|decreas|\bgrow|declin|\brise|\brising|\bfall|going (up|down)|direction/)
        return :count if q.match?(/how many/)
        return :value if point_mentions(q, list).any?

        :unknown
      end

      # ------------------------------------------------------------------ answers

      def answer_max(_q, list, _all)
        s, p = list.flat_map { |ser| ser.points.map { |pt| [ser, pt] } }.max_by { |_, pt| pt.y }
        Answer.new(text: "#{name_of(s, list)} peaked at #{fmt(p.y)}#{at(p)}.", value: p.y, intent: :max,
                   evidence: { series: s.name, x: p.label, y: p.y })
      end

      def answer_min(_q, list, _all)
        s, p = list.flat_map { |ser| ser.points.map { |pt| [ser, pt] } }.min_by { |_, pt| pt.y }
        Answer.new(text: "#{name_of(s, list)} was lowest at #{fmt(p.y)}#{at(p)}.", value: p.y, intent: :min,
                   evidence: { series: s.name, x: p.label, y: p.y })
      end

      def answer_total(_q, list, _all)
        totals = list.to_h { |s| [s.name, s.points.sum(&:y)] }
        value = totals.values.sum
        detail = list.length > 1 ? " (#{totals.map { |n, v| "#{n || 'series'} #{fmt(v)}" }.join(', ')})" : ""
        Answer.new(text: "The total is #{fmt(value)}#{detail}.", value: value, intent: :total, evidence: { totals: totals })
      end

      def answer_mean(_q, list, _all)
        pts = list.flat_map(&:points)
        value = pts.sum(&:y) / pts.length
        Answer.new(text: "The average is #{fmt(value)} across #{pts.length} values.", value: value, intent: :mean,
                   evidence: { n: pts.length })
      end

      def answer_trend(_q, list, _all)
        s = list.first
        pts = s.points
        return Answer.new(text: "There are too few points to call a trend.", intent: :trend) if pts.length < 3

        xs = (0...pts.length).map(&:to_f)
        fit = Stats.linear_fit(xs, pts.map(&:y))
        first = pts.first
        last = pts.last
        pct = first.y.abs > 1e-12 ? (last.y - first.y) / first.y.abs * 100 : nil
        direction = if fit[:r_squared] < 0.15 then "no clear trend"
                    elsif fit[:slope].positive? then "an upward trend"
                    else "a downward trend"
                    end
        change = pct ? ", #{pct >= 0 ? 'up' : 'down'} #{pct.abs.round(1)}% from #{first.label} to #{last.label}" : ""
        Answer.new(text: "#{name_of(s, list).capitalize} shows #{direction}#{change} (R² #{fit[:r_squared].round(2)}).",
                   value: fit[:slope], intent: :trend, evidence: { series: s.name, r2: fit[:r_squared], pct_change: pct })
      end

      def answer_value(q, list, _all)
        label = point_mentions(q, list).first
        hits = list.filter_map { |s| (p = s.points.find { |pt| pt.label.downcase == label }) && [s, p] }
        return unknown if hits.empty?

        text = hits.map { |s, p| "#{name_of(s, list)} was #{fmt(p.y)}#{at(p)}" }.join("; ")
        Answer.new(text: "#{text}.", value: hits.first[1].y, intent: :value,
                   evidence: hits.map { |s, p| { series: s.name, x: p.label, y: p.y } })
      end

      def answer_change(q, list, _all)
        a, b = point_mentions(q, list).first(2)
        s = list.find { |ser| [a, b].all? { |l| ser.points.any? { |pt| pt.label.downcase == l } } } or return unknown
        pa = s.points.find { |pt| pt.label.downcase == a }
        pb = s.points.find { |pt| pt.label.downcase == b }
        pa, pb = pb, pa if pa.x > pb.x
        diff = pb.y - pa.y
        pct = pa.y.abs > 1e-12 ? " (#{diff >= 0 ? '+' : '-'}#{(diff / pa.y.abs * 100).abs.round(1)}%)" : ""
        verb = diff >= 0 ? "rose" : "fell"
        Answer.new(text: "#{name_of(s, list).capitalize} #{verb} by #{fmt(diff.abs)}#{pct}, from #{fmt(pa.y)} in #{pa.label} to #{fmt(pb.y)} in #{pb.label}.",
                   value: diff, intent: :change, evidence: { series: s.name, from: [pa.label, pa.y], to: [pb.label, pb.y] })
      end

      def answer_compare(q, list, _all)
        label = point_mentions(q, list).first
        scores = list.to_h do |s|
          v = label ? s.points.find { |pt| pt.label.downcase == label }&.y : s.points.sum(&:y)
          [s.name || "series", v]
        end.compact
        return unknown if scores.empty?

        winner, value = scores.max_by { |_, v| v }
        shown = label && list.flat_map(&:points).find { |pt| pt.label.downcase == label }&.label
        where = shown ? (at(Point.new(shown, 0, 0)).sub(" for ", " at ")) : " in total"
        others = scores.reject { |n, _| n == winner }.map { |n, v| "#{n} #{fmt(v)}" }.join(", ")
        Answer.new(text: "#{winner} is highest#{where} at #{fmt(value)} (#{others}).", value: value, intent: :compare,
                   evidence: { scores: scores, at: label })
      end

      def answer_count(_q, list, _all)
        n = list.sum { |s| s.points.length }
        Answer.new(text: "The chart has #{n} data points in #{list.length} series.", value: n, intent: :count,
                   evidence: { series: list.map(&:name) })
      end

      def answer_unknown(_q, _list, _all)
        unknown
      end

      def unknown
        Answer.new(text: "I can't answer that from this chart's data. #{HELP}", value: nil, intent: :unknown)
      end

      # ------------------------------------------------------------------ reading the figure

      def series_of(fig)
        fig.axes.flat_map do |ax|
          ax.series.filter_map { |s| read_series(ax, s) }
        end.reject { |s| s.points.empty? }
      end

      def read_series(ax, s)
        if s.is_a?(Artist::PieSeries)
          labels = Array(s.labels).map(&:to_s)
          return Series.new(s.label&.to_s, s.values.each_with_index.map { |v, i| Point.new(labels[i] || "slice #{i + 1}", i.to_f, v.to_f) })
        end

        xs, ys = if s.respond_to?(:positions) && s.respond_to?(:values) && s.values.is_a?(Array) then [s.positions, s.values]
                 elsif s.respond_to?(:x) && s.respond_to?(:y) && s.x.is_a?(Array) && s.y.is_a?(Array) then [s.x, s.y]
                 end
        return nil unless xs

        ticks = ax.instance_variable_get(:@custom_xticks)
        tick_labels = ax.instance_variable_get(:@custom_xticklabels)
        lookup = ticks && tick_labels ? ticks.map(&:to_f).zip(tick_labels).to_h : {}
        monthly = ax.xscale.is_a?(Scale::DateTime) && xs.all? { |x| (t = Time.at(x.to_f).utc) && t.day == 1 && t.hour.zero? && t.min.zero? }
        pts = xs.each_with_index.filter_map do |x, i|
          y = ys[i]
          next unless y.is_a?(Numeric) && y.to_f.finite?

          xf = x.respond_to?(:to_f) ? x.to_f : i.to_f
          label = monthly ? Time.at(xf).utc.strftime("%b %Y") : x_label(ax, xf, lookup)
          Point.new(label, xf, y.to_f)
        end
        Series.new(s.label&.to_s, pts)
      end

      def x_label(ax, x, lookup)
        return lookup[x] if lookup.key?(x)
        return Time.at(x).utc.strftime(x % 86_400 == 0 ? "%b %-d, %Y" : "%b %-d, %Y %H:%M") if ax.xscale.is_a?(Scale::DateTime)

        Ticker.trim_float(x, 4)
      end

      # x labels the question mentions, longest first (so "march 2025" beats "march").
      def point_mentions(q, list)
        labels = list.flat_map { |s| s.points.map { |p| p.label.downcase } }.uniq
        dated = labels.flat_map { |l| [l, l.sub(/,? \d{4}.*/, "")] }.uniq
        found = dated.select { |l| l.length > 1 && q.match?(/(?<![\w])#{Regexp.escape(l)}(?![\w])/) }
        found = found.reject { |l| found.any? { |o| o != l && o.include?(l) } } # "mar 2025" wins over "mar"
        found.sort_by { |l| q.index(l) }.map do |l|
          labels.find { |full| full == l || full.start_with?("#{l},", "#{l} ") } || l
        end.uniq
      end

      def name_of(series, list)
        series.name || (list.length == 1 ? "the series" : "a series")
      end

      def at(point)
        point.label.match?(/\b\d{4}\b|\A[A-Z][a-z]{2} \d/) ? " in #{point.label}" : " for #{point.label}"
      end

      def fmt(v)
        digits = if v.abs >= 1000 || v == v.round then 0
                 elsif v.abs >= 10 then 1
                 else 3
                 end
        Ticker.format_number(v.round(digits))
      end
    end
  end
end
