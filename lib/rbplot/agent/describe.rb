# frozen_string_literal: true

require "json"
require_relative "../scale"

module Rbplot
  module Agent
    # Deterministic statistical insight extractor & WCAG alt-text synthesizer (`fig.describe`).
    # Reads plotted data directly from every Axes & Series to compute peaks, troughs, trends,
    # percentage changes, correlations, outliers, and natural-language screen-reader descriptions
    # without requiring vision tokens or an external LLM.
    module Describe
      class Summary
        attr_reader :title, :alt_text, :axes, :insights

        def initialize(title:, alt_text:, axes:, insights:)
          @title = title
          @alt_text = alt_text
          @axes = axes
          @insights = insights
        end

        def to_h
          {
            title: @title,
            alt_text: @alt_text,
            insights: @insights,
            axes: @axes
          }
        end

        def to_json(pretty: false)
          pretty ? JSON.pretty_generate(to_h) : JSON.generate(to_h)
        end

        def to_markdown
          lines = ["### #{@title || 'Chart Statistical Summary'}", "", "> #{@alt_text}", ""]
          unless @insights.empty?
            lines << "**Key Takeaways:**"
            @insights.each { |ins| lines << "- #{ins}" }
            lines << ""
          end
          @axes.each_with_index do |ax, idx|
            heading = ax[:title] || "Axes ##{idx + 1}"
            lines << "#### #{heading}"
            ax[:series].each do |s|
              lbl = s[:label] || s[:type]
              stats = []
              stats << "n=#{s[:count]}" if s[:count]
              stats << "min=#{fmt(s[:min])}" if s[:min]
              stats << "max=#{fmt(s[:max])}" if s[:max]
              stats << "mean=#{fmt(s[:mean])}" if s[:mean]
              stats << "change=#{s[:pct_change]}%" if s[:pct_change]
              stats << "trend=#{s[:trend]}" if s[:trend]
              stats << "r=#{s[:pearson_r]}" if s[:pearson_r]
              lines << "- **#{lbl}** (`#{s[:type]}`): #{stats.join(', ')}"
            end
          end
          lines.join("\n")
        end

        private

        def fmt(v)
          v.is_a?(Numeric) ? v.round(2) : v
        end
      end

      module_function

      # median: false skips sorting each series for its median (Figure#render_to only
      # needs the alt text, which never mentions it).
      def summarize(figure, median: true)
        title = figure.suptitle || figure.axes.first&.title
        axes_summaries = []
        insights = []

        figure.axes.each_with_index do |ax, idx|
          ax_info = summarize_axes(ax, idx, insights, median: median)
          axes_summaries << ax_info
        end

        alt = build_alt_text(title, axes_summaries, insights)
        Summary.new(title: title, alt_text: alt, axes: axes_summaries, insights: insights.uniq)
      end

      def summarize_axes(ax, idx, insights, median: true)
        series_summaries = ax.series.map { |s| summarize_series(s, ax, insights, median: median) }.compact
        {
          index: idx,
          title: ax.title,
          xlabel: ax.xlabel,
          ylabel: ax.ylabel,
          projection: ax.projection.to_s,
          series_count: ax.series.length,
          series: series_summaries
        }
      end

      def summarize_series(s, ax, insights, median: true)
        name = s.label && !s.label.to_s.empty? ? s.label.to_s : nil

        case s
        when Artist::Line2D
          summarize_xy_series("line", name, s.x, s.y, ax, insights, median: median)
        when Artist::AreaSeries
          summarize_xy_series("area", name, s.x, s.y1, ax, insights, median: median)
        when Artist::ScatterSeries
          summary = summarize_scatter(name, s.x, s.y, insights, median: median)
          s.aggregated? ? summary.merge(rendering: "density image", aggregated_points: s.x.length) : summary
        when Artist::BarSeries
          summarize_bars(name, s.positions, s.values, ax, insights)
        when Artist::HistogramSeries
          summarize_vector("histogram", name, s.counts, insights)
        when Artist::PieSeries
          summarize_pie(name, s.labels, s.values, insights)
        when Artist::FunnelSeries
          summarize_funnel(name, s.stages, s.values, insights)
        when Artist::WaterfallSeries
          summarize_waterfall(name, s.labels, s.values, insights)
        when Artist::HeatmapSeries
          flat = s.matrix.flatten.select { |v| v.is_a?(Numeric) && v.finite? }
          summarize_vector("heatmap", name, flat, insights)
        else
          bounds = s.data_bounds
          return nil unless bounds

          { type: s.class.name.split("::").last.downcase.sub(/series\z/, ""), label: name, bounds: bounds }
        end
      end

      def summarize_xy_series(type, name, xs, ys, ax, insights, median: true)
        st = series_stats(xs, ys, median: median)
        return { type: type, label: name, count: 0 } if st[:count].zero?

        stats = stats_hash(st)
        first_y = ys[st[:first_index]]
        last_y = ys[st[:last_index]]
        delta = last_y - first_y
        pct = first_y.abs > 1e-9 ? ((delta / first_y.abs) * 100.0).round(1) : nil

        peak_pair = [xs[st[:peak_index]], ys[st[:peak_index]]]
        trough_pair = [xs[st[:trough_index]], ys[st[:trough_index]]]
        trend_info = trend_from(st)
        outlier_count = st[:outliers]

        lbl = name || ax.ylabel || "Series"
        if pct && st[:count] >= 2
          dir = delta >= 0 ? "increased" : "decreased"
          insights << "#{lbl} #{dir} by #{pct.abs}% (from #{fmt_num(first_y)} to #{fmt_num(last_y)}), peaking at #{fmt_num(peak_pair[1])}."
        else
          insights << "#{lbl} spans #{fmt_num(stats[:min])} to #{fmt_num(stats[:max])} (mean #{fmt_num(stats[:mean])})."
        end
        insights << "#{lbl} contains #{outlier_count} statistical outlier(s) (|z| > 2.5)." unless outlier_count.zero?

        stats.merge(
          type: type,
          label: name,
          start: first_y.round(4),
          end: last_y.round(4),
          delta: delta.round(4),
          pct_change: pct,
          peak: { x: format_x_val(peak_pair[0], ax), y: peak_pair[1].round(4) },
          trough: { x: format_x_val(trough_pair[0], ax), y: trough_pair[1].round(4) },
          trend: trend_info[:direction],
          r2: trend_info[:r2],
          outlier_count: outlier_count
        )
      end

      def summarize_scatter(name, xs, ys, insights, median: true)
        st = series_stats(xs, ys, median: median)
        return { type: "scatter", label: name, count: 0 } if st[:count].zero?

        r = pearson_from(st)
        stats = stats_hash(st)

        if r
          strength = r.abs >= 0.7 ? "strong" : (r.abs >= 0.4 ? "moderate" : "weak")
          sign = r >= 0 ? "positive" : "negative"
          insights << "#{name || 'Scatter'} shows a #{strength} #{sign} correlation (r = #{r.round(2)}, n = #{st[:count]})."
        end

        stats.merge(
          type: "scatter",
          label: name,
          x_min: st[:x_min].round(4),
          x_max: st[:x_max].round(4),
          pearson_r: r&.round(3)
        )
      end

      # Everything the series summaries need, in one place (rbplot-native computes the
      # same numbers in one pass). Pairs where both values are finite numbers count.
      #
      # median: false skips the sort behind the median (render-time alt text never shows it).
      def series_stats(xs, ys, median: true)
        if Native.enabled? && (fast = Native.xy_summary(xs, ys))
          return fast
        end
        if (fast = Data.dense_xy_summary(xs, ys, median: median))
          return fast
        end

        idx = xs.each_index.select do |i|
          x = xs[i]
          y = ys[i]
          x.is_a?(Numeric) && y.is_a?(Numeric) && x.finite? && y.finite?
        end
        return { count: 0 } if idx.empty?

        x_vals = idx.map { |i| xs[i] }
        vals = idx.map { |i| ys[i] }
        n = vals.length
        sorted = vals.sort
        mean = vals.sum / n.to_f
        mid = n / 2
        var = vals.sum { |v| (v - mean)**2 } / n.to_f
        std = Math.sqrt(var)
        mx = x_vals.sum / n.to_f
        peak = idx[vals.each_index.max_by { |i| vals[i] }]
        trough = idx[vals.each_index.min_by { |i| vals[i] }]
        outliers = n < 5 || std < 1e-9 ? 0 : vals.count { |v| ((v - mean).abs / std) > 2.5 }
        {
          count: n, first_index: idx.first, last_index: idx.last, peak_index: peak, trough_index: trough,
          x_min: x_vals.min, x_max: x_vals.max, min: sorted.first, max: sorted.last,
          median: n.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0,
          mean: mean, var: var, mx: mx, my: mean,
          sxx: x_vals.sum { |x| (x - mx)**2 }, syy: vals.sum { |y| (y - mean)**2 },
          sxy: x_vals.zip(vals).sum { |x, y| (x - mx) * (y - mean) },
          outliers: outliers
        }
      end

      def stats_hash(st)
        {
          count: st[:count],
          min: st[:min].round(4),
          max: st[:max].round(4),
          mean: st[:mean].round(4),
          median: st[:median]&.round(4),
          std: Math.sqrt(st[:var]).round(4)
        }.compact
      end

      def summarize_bars(name, positions, values, ax, insights)
        valid = positions.zip(values).select { |_, v| v.is_a?(Numeric) && v.finite? }
        return { type: "bar", label: name, count: 0 } if valid.empty?

        vals = valid.map(&:last)
        stats = basic_stats(vals)
        cats = ax.instance_variable_get(:@custom_xticklabels)
        ranked = valid.each_with_index.map do |(pos, v), i|
          label = if cats && cats[i] then cats[i].to_s
                  elsif ax.xscale.is_a?(Scale::DateTime) then Time.at(pos).utc.strftime(pos % 86_400 == 0 ? "%-d %b %Y" : "%-d %b %Y %H:%M")
                  else pos.round(2).to_s
                  end
          { category: label, value: v.round(4) }
        end.sort_by { |h| -h[:value] }

        top = ranked.first
        bottom = ranked.last
        insights << "#{name || ax.title || 'Bar chart'} leads with #{top[:category]} (#{fmt_num(top[:value])}) vs lowest #{bottom[:category]} (#{fmt_num(bottom[:value])})."

        stats.merge(
          type: "bar",
          label: name,
          top: top,
          bottom: bottom,
          top_categories: ranked.first(5)
        )
      end

      def summarize_pie(name, labels, values, insights)
        total = values.sum.to_f
        return { type: "pie", label: name, count: 0 } if total <= 0 || !total.finite?

        labels ||= (1..values.length).map { |i| "Slice #{i}" }

        slices = labels.zip(values).map do |l, v|
          { label: l.to_s, value: v.to_f.round(4), share_pct: ((v / total) * 100.0).round(1) }
        end.sort_by { |s| -s[:value] }

        lead = slices.first
        insights << "#{lead[:label]} accounts for the largest share at #{lead[:share_pct]}% (#{fmt_num(lead[:value])} of #{fmt_num(total)})."
        { type: "pie", label: name, count: slices.length, total: total.round(4), slices: slices }
      end

      def summarize_funnel(name, stages, values, insights)
        return { type: "funnel", label: name, count: 0 } if values.empty?

        first_v = values.first.to_f
        last_v = values.last.to_f
        overall = first_v > 0 ? ((last_v / first_v) * 100.0).round(1) : 0.0
        insights << "Funnel converts #{overall}% end-to-end from #{stages.first} (#{fmt_num(first_v)}) to #{stages.last} (#{fmt_num(last_v)})."
        {
          type: "funnel",
          label: name,
          count: stages.length,
          overall_conversion_pct: overall,
          stages: stages.zip(values).map { |st, v| { stage: st.to_s, value: v.to_f.round(4) } }
        }
      end

      def summarize_waterfall(name, labels, values, insights)
        total = values.sum.to_f
        insights << "Waterfall nets to #{fmt_num(total)} across #{labels.length} components."
        { type: "waterfall", label: name, count: labels.length, net_total: total.round(4) }
      end

      def summarize_vector(type, name, values, insights)
        finite = values.select { |v| v.is_a?(Numeric) && v.finite? }
        return { type: type, label: name, count: 0 } if finite.empty?

        stats = basic_stats(finite)
        insights << "#{name || type.capitalize} ranges from #{fmt_num(stats[:min])} to #{fmt_num(stats[:max])} (mean #{fmt_num(stats[:mean])})."
        stats.merge(type: type, label: name)
      end

      # --- Math & Formatting Helpers ---

      def basic_stats(vals)
        n = vals.length
        sorted = vals.sort
        mean = vals.sum / n.to_f
        mid = n / 2
        median = n.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
        var = vals.sum { |v| (v - mean)**2 } / n.to_f
        {
          count: n,
          min: sorted.first.round(4),
          max: sorted.last.round(4),
          mean: mean.round(4),
          median: median.round(4),
          std: Math.sqrt(var).round(4)
        }
      end

      def linear_trend(pairs)
        return { direction: "flat", slope: 0.0, r2: 0.0 } if pairs.length < 3

        trend_from(series_stats(pairs.map(&:first), pairs.map(&:last)))
      end

      def trend_from(st)
        return { direction: "flat", slope: 0.0, r2: 0.0 } if st[:count] < 3

        sxx = st[:sxx]
        syy = st[:syy]
        return { direction: "flat", slope: 0.0, r2: 0.0 } if sxx < 1e-12 || syy < 1e-12

        sxy = st[:sxy]
        slope = sxy / sxx
        r2 = (sxy**2) / (sxx * syy)
        return { direction: "flat", slope: 0.0, r2: 0.0 } unless slope.finite? && r2.finite?

        r2 = r2.clamp(0.0, 1.0)

        dir = if r2 < 0.15
                "volatile"
              elsif slope > 0
                "upward"
              else
                "downward"
              end
        { direction: dir, slope: slope.round(6), r2: r2.round(3) }
      end

      def pearson_correlation(xs, ys)
        pearson_from(series_stats(xs, ys))
      end

      def pearson_from(st)
        return nil if st[:count] < 3

        sxx = st[:sxx]
        syy = st[:syy]
        return nil unless sxx.finite? && syy.finite? && st[:sxy].finite?
        return nil if sxx < 1e-12 || syy < 1e-12

        r = st[:sxy] / Math.sqrt(sxx * syy)
        r.finite? ? r.clamp(-1.0, 1.0) : nil
      end

      def detect_outliers(vals)
        return [] if vals.length < 5

        mean = vals.sum / vals.length.to_f
        std = Math.sqrt(vals.sum { |v| (v - mean)**2 } / vals.length.to_f)
        return [] if std < 1e-9

        vals.select { |v| ((v - mean).abs / std) > 2.5 }
      end

      def format_x_val(xv, ax)
        if ax.xscale.is_a?(Scale::DateTime)
          Time.at(xv).utc.strftime("%Y-%m-%d")
        else
          xv.round(2)
        end
      end

      def fmt_num(v)
        av = v.to_f.abs
        if av >= 1_000_000
          format("%.2fM", v / 1_000_000.0)
        elsif av >= 10_000
          format("%.1fk", v / 1_000.0)
        else
          v.to_f.round(2).to_s.sub(/\.0\z/, "")
        end
      end

      def build_alt_text(title, axes_summaries, insights)
        prefix = title && !title.empty? ? "#{title}. " : "Data visualization. "
        text = if insights.empty?
                 series_count = axes_summaries.sum { |a| a[:series_count] }
                 "#{prefix}Contains #{axes_summaries.length} panel(s) and #{series_count} plotted series."
               else
                 "#{prefix}#{insights.first(2).join(' ')}"
               end
        notes = aggregation_notes(axes_summaries)
        notes.empty? ? text : "#{text} #{notes.join(' ')}"
      end

      # Says so when points are not drawn one by one (honest alt text for big data).
      def aggregation_notes(axes_summaries)
        axes_summaries.flat_map { |a| a[:series] }.filter_map do |s|
          next unless s[:aggregated_points]

          who = s[:label] ? "#{s[:label]}: the " : "The "
          "#{who}#{group_digits(s[:aggregated_points])} points are shown as a density image " \
            "(colour shows how many points fall on each pixel), not as individual markers."
        end
      end

      def group_digits(n)
        n.to_i.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
      end
    end
  end
end
