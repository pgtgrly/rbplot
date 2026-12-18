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

      def summarize(figure)
        title = figure.suptitle || figure.axes.first&.title
        axes_summaries = []
        insights = []

        figure.axes.each_with_index do |ax, idx|
          ax_info = summarize_axes(ax, idx, insights)
          axes_summaries << ax_info
        end

        alt = build_alt_text(title, axes_summaries, insights)
        Summary.new(title: title, alt_text: alt, axes: axes_summaries, insights: insights.uniq)
      end

      def summarize_axes(ax, idx, insights)
        series_summaries = ax.series.map { |s| summarize_series(s, ax, insights) }.compact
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

      def summarize_series(s, ax, insights)
        name = s.label && !s.label.to_s.empty? ? s.label.to_s : nil

        case s
        when Artist::Line2D, Artist::AreaSeries
          ys = s.is_a?(Artist::AreaSeries) ? s.y1 : s.y
          summarize_xy_series(s.is_a?(Artist::AreaSeries) ? "area" : "line", name, s.x, ys, ax, insights)
        when Artist::ScatterSeries
          summarize_scatter(name, s.x, s.y, insights)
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

      def summarize_xy_series(type, name, xs, ys, ax, insights)
        pairs = xs.zip(ys).select { |x, y| x.is_a?(Numeric) && y.is_a?(Numeric) && x.finite? && y.finite? }
        return { type: type, label: name, count: 0 } if pairs.empty?

        vals = pairs.map(&:last)
        stats = basic_stats(vals)
        first_y = vals.first
        last_y = vals.last
        delta = last_y - first_y
        pct = first_y.abs > 1e-9 ? ((delta / first_y.abs) * 100.0).round(1) : nil

        peak_pair = pairs.max_by(&:last)
        trough_pair = pairs.min_by(&:last)
        trend_info = linear_trend(pairs)
        outliers = detect_outliers(vals)

        lbl = name || ax.ylabel || "Series"
        if pct && pairs.length >= 2
          dir = delta >= 0 ? "increased" : "decreased"
          insights << "#{lbl} #{dir} by #{pct.abs}% (from #{fmt_num(first_y)} to #{fmt_num(last_y)}), peaking at #{fmt_num(peak_pair[1])}."
        else
          insights << "#{lbl} spans #{fmt_num(stats[:min])} to #{fmt_num(stats[:max])} (mean #{fmt_num(stats[:mean])})."
        end
        insights << "#{lbl} contains #{outliers.length} statistical outlier(s) (|z| > 2.5)." unless outliers.empty?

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
          outlier_count: outliers.length
        )
      end

      def summarize_scatter(name, xs, ys, insights)
        pairs = xs.zip(ys).select { |x, y| x.is_a?(Numeric) && y.is_a?(Numeric) && x.finite? && y.finite? }
        return { type: "scatter", label: name, count: 0 } if pairs.empty?

        x_vals = pairs.map(&:first)
        y_vals = pairs.map(&:last)
        r = pearson_correlation(x_vals, y_vals)
        stats = basic_stats(y_vals)

        if r
          strength = r.abs >= 0.7 ? "strong" : (r.abs >= 0.4 ? "moderate" : "weak")
          sign = r >= 0 ? "positive" : "negative"
          insights << "#{name || 'Scatter'} shows a #{strength} #{sign} correlation (r = #{r.round(2)}, n = #{pairs.length})."
        end

        stats.merge(
          type: "scatter",
          label: name,
          x_min: x_vals.min.round(4),
          x_max: x_vals.max.round(4),
          pearson_r: r&.round(3)
        )
      end

      def summarize_bars(name, positions, values, ax, insights)
        valid = positions.zip(values).select { |_, v| v.is_a?(Numeric) && v.finite? }
        return { type: "bar", label: name, count: 0 } if valid.empty?

        vals = valid.map(&:last)
        stats = basic_stats(vals)
        cats = ax.instance_variable_get(:@custom_xticklabels)
        ranked = valid.each_with_index.map do |(pos, v), i|
          label = (cats && cats[i]) ? cats[i].to_s : pos.round(2).to_s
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

        n = pairs.length.to_f
        xs = pairs.map(&:first)
        ys = pairs.map(&:last)
        mx = xs.sum / n
        my = ys.sum / n
        sxx = xs.sum { |x| (x - mx)**2 }
        syy = ys.sum { |y| (y - my)**2 }
        return { direction: "flat", slope: 0.0, r2: 0.0 } if sxx < 1e-12 || syy < 1e-12

        sxy = pairs.sum { |x, y| (x - mx) * (y - my) }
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
        return nil if xs.length < 3

        n = xs.length.to_f
        mx = xs.sum / n
        my = ys.sum / n
        sxx = xs.sum { |x| (x - mx)**2 }
        syy = ys.sum { |y| (y - my)**2 }
        return nil if sxx < 1e-12 || syy < 1e-12

        sxy = xs.zip(ys).sum { |x, y| (x - mx) * (y - my) }
        (sxy / Math.sqrt(sxx * syy)).clamp(-1.0, 1.0)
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
        if insights.empty?
          series_count = axes_summaries.sum { |a| a[:series_count] }
          "#{prefix}Contains #{axes_summaries.length} panel(s) and #{series_count} plotted series."
        else
          "#{prefix}#{insights.first(2).join(' ')}"
        end
      end
    end
  end
end
