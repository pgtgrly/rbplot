# frozen_string_literal: true

module Rbplot
  class Axes
    # Plots for models and studies: coefficients, forest plots, partial dependence,
    # survival curves, Q-Q and Bland-Altman plots, forecasts and anomalies. Each is
    # composed from the primitive series, so every backend draws it.
    module ModelPlots
      # Coefficient plot: estimates with confidence intervals, one row each, first on top.
      #   ax.coefplot({ "age" => [0.42, 0.08], "income" => { estimate: 1.1, lower: 0.7, upper: 1.5 } })
      # Values: [estimate, standard_error], [estimate, lower, upper], or a Hash with
      # :estimate and :se, or :lower and :upper.
      def coefplot(coefs, level: 0.95, null: 0.0, color: :default, label: nil, sort: false)
        rows = coef_rows(coefs, level)
        rows = rows.sort_by { |r| -r[1] } if sort
        n = rows.length
        ys = (0...n).map { |i| (n - i).to_f } # rows from 1 up, clear of the zero line
        resolved = (color == :default || color.nil?) ? next_color : color
        axvline(null, color: theme.zero_line_color, linestyle: :dashed) if null
        errorbar(rows.map { |r| r[1] }, ys, xerr: [rows.map { |r| r[1] - r[2] }, rows.map { |r| r[3] - r[1] }],
                 color: resolved, linestyle: :none, capsize: 0.0, markersize: 5.0, label: label)
        @custom_yticks = ys
        @custom_yticklabels = rows.map(&:first)
        @y_margin = 0.12
        self.xlabel ||= "Estimate (#{(level * 100).round}% interval)"
        rows.to_h { |name, est, lo, hi| [name, { estimate: est, lower: lo, upper: hi }] }
      end

      # Forest plot: study estimates sized by weight, with an inverse-variance pooled
      # estimate as a diamond underneath. Studies: { name => [estimate, se] }.
      def forestplot(studies, level: 0.95, null: 0.0, pooled: true, color: :default, pooled_label: "Pooled")
        names = studies.keys.map(&:to_s)
        est = studies.values.map { |v| Array(v)[0].to_f }
        ses = studies.values.map { |v| Array(v)[1].to_f }
        raise InvalidDataError, "forestplot needs [estimate, standard_error] per study" if ses.any? { |s| s <= 0 }

        pool = Stats.pooled(est, ses, level: level)
        z = Stats.norm_ppf(0.5 + level / 2.0)
        n = names.length
        offset = pooled ? 2.5 : 1.0
        ys = (0...n).map { |i| (n - 1 - i) + offset }
        resolved = (color == :default || color.nil?) ? next_color : color
        axvline(null, color: theme.zero_line_color, linestyle: :dashed) if null
        errorbar(est, ys, xerr: ses.map { |s| z * s }, color: resolved, linestyle: :none, capsize: 0.0,
                          marker: :none, elinewidth: 1.4)
        scatter(est, ys, color: resolved, marker: :solid_square, size: pool[:weights].map { |w| 3.0 + 9.0 * Math.sqrt(w) },
                         alpha: 0.95, tooltips: false)
        ticks = ys.dup
        labels = names.dup
        if pooled
          fill([pool[:lower], pool[:estimate], pool[:upper], pool[:estimate]], [1.0, 1.32, 1.0, 0.68],
               color: theme.text_color, alpha: 0.9)
          ticks << 1.0
          labels << pooled_label
        end
        @custom_yticks = ticks
        @custom_yticklabels = labels
        @y_margin = 0.08
        pool
      end

      # Partial dependence of a model's prediction on one feature, averaged over the data,
      # with optional individual conditional expectation (ICE) lines.
      #   ax.partial_dependence(model, rows, feature: 2)          # rows: Arrays, feature index
      #   ax.partial_dependence(model, records, feature: :age)    # rows: Hashes, feature key
      # The model must answer predict(rows) with one prediction per row.
      def partial_dependence(model, rows, feature:, grid: 40, ice: false, ice_samples: 40, color: :default, label: nil)
        data = rows.to_a
        raise InvalidDataError, "partial_dependence needs rows" if data.empty?

        values = data.map { |r| r[feature].to_f }.select(&:finite?)
        lo, hi = values.minmax
        gx = Array.new(grid) { |i| lo + (hi - lo) * i / (grid - 1).to_f }
        set = ->(r, v) { r.is_a?(Hash) ? r.merge(feature => v) : r.dup.tap { |c| c[feature] = v } }
        curves = gx.map { |v| Data.to_array(model.predict(data.map { |r| set.call(r, v) })).flatten.map(&:to_f) }
        resolved = (color == :default || color.nil?) ? next_color : color
        if ice
          step = [data.length / ice_samples, 1].max
          (0...data.length).step(step).first(ice_samples).each do |i|
            plot(gx, curves.map { |c| c[i] }, color: resolved, alpha: 0.14, linewidth: 1.0)
          end
        end
        mean = curves.map { |c| c.sum / c.length }
        plot(gx, mean, color: resolved, linewidth: 2.6, label: label || "Partial dependence")
        rug(values, color: theme.axis_color, alpha: 0.4) if respond_to?(:rug)
        self.xlabel ||= feature.is_a?(Integer) ? "Feature #{feature}" : feature.to_s.tr("_", " ").capitalize
        self.ylabel ||= "Prediction"
        { x: gx, y: mean }
      end

      # Kaplan-Meier survival curves with log-log confidence bands and censoring ticks.
      #   ax.kaplan_meier(days, died)                        # one curve
      #   ax.kaplan_meier(days, died, groups: arm)            # one per group
      def kaplan_meier(durations, events, groups: nil, ci: true, level: 0.95, censor_marks: true, label: nil)
        d = Data.to_array(durations)
        e = Data.to_array(events)
        g = groups ? Data.to_array(groups).map(&:to_s) : Array.new(d.length, label || "Survival")
        tables = {}
        g.each_index.group_by { |i| g[i] }.sort.each do |name, idx|
          table = Stats.kaplan_meier(idx.map { |i| d[i] }, idx.map { |i| e[i] }, level: level)
          color = next_color
          xs, ys, los, his = step_arrays(table)
          fill_between(xs, his, los, color: color, alpha: 0.14, linewidth: 0) if ci
          plot(xs, ys, color: color, linewidth: 2.2, label: name)
          if censor_marks
            cens = table.select { |r| r[:censored].positive? }
            scatter(cens.map { |r| r[:time] }, cens.map { |r| r[:survival] }, color: color, marker: :plus, size: 5.0,
                                                                              tooltips: false)
          end
          tables[name] = table
        end
        set_ylim(0, 1.02)
        self.yformatter = :percent
        self.ylabel ||= "Survival"
        self.xlabel ||= "Time"
        tables
      end

      # Normal Q-Q plot with a reference line through the quartiles.
      def qqplot(values, color: :default, line: true, label: nil)
        xs, ys = Stats.qq(Data.to_array(values))
        resolved = (color == :default || color.nil?) ? next_color : color
        scatter(xs, ys, color: resolved, size: 3.6, label: label)
        if line
          q1x, q3x = Stats.norm_ppf(0.25), Stats.norm_ppf(0.75)
          q1y, q3y = Stats.quantile(ys, 0.25), Stats.quantile(ys, 0.75)
          slope = (q3y - q1y) / (q3x - q1x)
          ends = [xs.first, xs.last]
          plot(ends, ends.map { |x| q1y + slope * (x - q1x) }, color: theme.axis_color, linestyle: :dashed, linewidth: 1.4)
        end
        self.xlabel ||= "Theoretical quantiles"
        self.ylabel ||= "Sample quantiles"
        { theoretical: xs, sample: ys }
      end

      # Bland-Altman agreement plot of two measurement methods: difference against mean,
      # with the mean difference and 95% limits of agreement.
      def bland_altman(a, b, color: :default, label: nil)
        pairs = Data.to_array(a).map(&:to_f).zip(Data.to_array(b).map(&:to_f)).select { |x, y| x.finite? && y.finite? }
        raise InvalidDataError, "bland_altman needs at least 3 paired values" if pairs.length < 3

        means = pairs.map { |x, y| (x + y) / 2.0 }
        diffs = pairs.map { |x, y| x - y }
        bias = diffs.sum / diffs.length
        sd = Math.sqrt(diffs.sum { |v| (v - bias)**2 } / (diffs.length - 1))
        lo = bias - 1.96 * sd
        hi = bias + 1.96 * sd
        resolved = (color == :default || color.nil?) ? next_color : color
        scatter(means, diffs, color: resolved, size: 3.8, label: label)
        axhline(bias, color: theme.text_color, linestyle: :solid, linewidth: 1.2)
        axhline(lo, color: theme.axis_color, linestyle: :dashed)
        axhline(hi, color: theme.axis_color, linestyle: :dashed)
        right = means.max
        text(right, hi, "+1.96 SD #{Ticker.trim_float(hi, 3)}", size: 9.5, ha: :right)
        text(right, bias, "Mean #{Ticker.trim_float(bias, 3)}", size: 9.5, ha: :right)
        text(right, lo, "-1.96 SD #{Ticker.trim_float(lo, 3)}", size: 9.5, ha: :right)
        self.xlabel ||= "Mean of the two methods"
        self.ylabel ||= "Difference"
        { bias: bias, lower: lo, upper: hi, sd: sd }
      end

      # History plus a Holt-Winters forecast with a prediction band. x may be times or numbers;
      # future x continues at the median spacing.
      def forecast(x_vals, y_vals, horizon: 12, season: :auto, level: 0.95, color: :default, label: nil)
        xs = Data.to_array(x_vals)
        ys = Data.to_array(y_vals).map(&:to_f)
        horizon = (horizon || 12).to_f
        raise InvalidDataError, "forecast horizon must be 1 to 10,000 steps" unless horizon.finite? && horizon.between?(1, 10_000)

        horizon = horizon.round
        fit = Stats.holt_winters(ys, horizon: horizon, season: season || :auto, level: level || 0.95)
        times = xs.first.is_a?(Time) || (defined?(::ActiveSupport::TimeWithZone) && xs.first.is_a?(::ActiveSupport::TimeWithZone))
        num = xs.map { |v| times ? v.to_f : v.to_f }
        steps = num.each_cons(2).map { |p, q| q - p }.sort
        dt = steps[steps.length / 2] || 1.0
        fx = (1..horizon).map { |h| num.last + h * dt }
        fx = fx.map { |v| Time.at(v).utc } if times
        resolved = (color == :default || color.nil?) ? next_color : color
        plot(xs, ys, color: resolved, linewidth: 2.0, label: label || "Actual")
        fill_between([xs.last] + fx, [ys.last] + fit[:upper], [ys.last] + fit[:lower], color: resolved, alpha: 0.16, linewidth: 0)
        plot([xs.last] + fx, [ys.last] + fit[:forecast], color: resolved, linewidth: 2.0, linestyle: :dashed,
                                                         label: "Forecast (#{(level * 100).round}%)")
        fit.merge(x: fx)
      end

      # A series with its anomalies circled (robust z-score against a local trend).
      def anomalies(x_vals, y_vals, window: 24, threshold: 3.5, color: :default, label: nil, anomaly_color: nil)
        xs = Data.to_array(x_vals)
        ys = Data.to_array(y_vals).map(&:to_f)
        idx = Stats.anomalies(ys, window: window, threshold: threshold)
        resolved = (color == :default || color.nil?) ? next_color : color
        plot(xs, ys, color: resolved, linewidth: 1.8, label: label)
        unless idx.empty?
          scatter(idx.map { |i| xs[i] }, idx.map { |i| ys[i] }, color: anomaly_color || theme.color_at(1),
                                                                 size: 6.0, label: "Anomaly", zorder: 5)
        end
        idx
      end

      private

      def coef_rows(coefs, level)
        z = Stats.norm_ppf(0.5 + level / 2.0)
        coefs.map do |name, v|
          est, lo, hi =
            case v
            when Hash
              e = (v[:estimate] || v[:coef] || v["estimate"]).to_f
              if v[:se] || v["se"]
                se = (v[:se] || v["se"]).to_f
                [e, e - z * se, e + z * se]
              else
                [e, (v[:lower] || v["lower"]).to_f, (v[:upper] || v["upper"]).to_f]
              end
            when Array
              v.length >= 3 ? v.first(3).map(&:to_f) : [v[0].to_f, v[0].to_f - z * v[1].to_f, v[0].to_f + z * v[1].to_f]
            else
              [v.to_f, v.to_f, v.to_f]
            end
          [name.to_s, est, lo, hi]
        end
      end

      # Survival table to step arrays (post-steps), for line and band.
      def step_arrays(table)
        xs = []
        ys = []
        los = []
        his = []
        table.each_with_index do |r, i|
          if i.positive?
            xs << r[:time]
            prev = table[i - 1]
            ys << prev[:survival]
            los << prev[:lower]
            his << prev[:upper]
          end
          xs << r[:time]
          ys << r[:survival]
          los << r[:lower]
          his << r[:upper]
        end
        [xs, ys, los, his]
      end
    end
  end
end
