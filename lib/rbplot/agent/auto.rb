# frozen_string_literal: true

require "date"
require "time"
require_relative "../data"
require_relative "../scale"
require_relative "critique"

module Rbplot
  module Agent
    # Intent-driven Smart Auto-Charting (`Rbplot.auto(data, ...)`).
    # Profiles raw Ruby/Rails/CSV/JSON data (column types, cardinality, temporal patterns,
    # currency/percent semantics) and synthesizes a publication-grade Impeccable Figure
    # with transparent `auto_rationale` explaining every choice.
    module Auto
      CURRENCY_RE = /(?<![a-z0-9])(rev|revenue|mrr|arr|gmv|price|cost|usd|eur|sales|profit|spend|budget|amount|income)(?![a-z0-9])/i.freeze
      PERCENT_RE = /(?<![a-z0-9])(rate|pct|percent|churn|margin|ratio|conversion|share|ctr|retention)(?![a-z0-9])/i.freeze
      FUNNEL_RE = /(?<![a-z0-9])(visit|visits|visited|signup|signups|sign_up|lead|leads|trial|activate|activated|paid|convert|checkout|purchase)(?![a-z0-9])/i.freeze
      ISO_DATE_RE = /\A\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2})?(?:Z|[+-]\d{2}:?\d{2})?)?\z/.freeze

      module_function

      def build(data, x: nil, y: nil, hue: nil, intent: :auto, title: nil, subtitle: nil,
                caption: nil, theme: nil, width: 760, height: 450,
                annotate_extrema: true, polish: true)
        intent_sym = (intent || :auto).to_sym
        fig, ax = Figure.subplots(1, 1, width: width, height: height, theme: theme)
        rationale = []

        case classify_input(data)
        when :matrix
          build_matrix_chart(ax, data, title: title, rationale: rationale)
        when :numeric_vector
          build_distribution_chart(ax, data, intent: intent_sym, title: title, rationale: rationale)
        when :kv_hash
          build_kv_chart(ax, data, intent: intent_sym, title: title, annotate_extrema: annotate_extrema, rationale: rationale)
        when :tabular
          build_tabular_chart(
            ax, data, x: x, y: y, hue: hue, intent: intent_sym,
            title: title, annotate_extrema: annotate_extrema, rationale: rationale
          )
        else
          raise InvalidDataError, "Rbplot.auto could not infer a plottable structure from #{data.class}"
        end

        ax.title = title if title && !title.to_s.empty?
        ax.subtitle = subtitle if subtitle && !subtitle.to_s.empty?
        ax.caption = caption if caption && !caption.to_s.empty?

        if polish
          fix_res = Critique.auto_fix!(fig)
          rationale.concat(fix_res[:applied_fixes]) unless fix_res[:applied_fixes].empty?
        end

        fig.auto_rationale = rationale
        fig
      end

      def classify_input(data)
        if data.is_a?(Array) && !data.empty?
          return :tabular if data.first.is_a?(Hash) || data.first.is_a?(Struct)
          return :matrix if data.all? { |r| r.is_a?(Array) && !r.empty? && r.all? { |v| v.is_a?(Numeric) } }
          return :numeric_vector if data.all? { |v| v.nil? || v.is_a?(Numeric) }
        elsif data.is_a?(Hash) && !data.empty?
          return :tabular if data.values.all? { |v| v.is_a?(Array) }
          return :kv_hash if data.values.all? { |v| v.is_a?(Numeric) }
        elsif Data.tabular?(data)
          return :tabular
        end
        :unknown
      end

      def build_matrix_chart(ax, matrix, title:, rationale:)
        ax.heatmap(matrix, cmap: :viridis, annotate: matrix.length <= 10 && matrix.first.length <= 10, colorbar: true)
        ax.title = title || "Matrix Heatmap (#{matrix.length}×#{matrix.first.length})"
        rationale << "Selected annotated heatmap (:viridis) for #{matrix.length}×#{matrix.first.length} numeric matrix."
      end

      def build_distribution_chart(ax, values, intent:, title:, rationale:)
        nums = values.compact.map(&:to_f).select(&:finite?)
        raise InvalidDataError, "Cannot auto-plot empty numeric series" if nums.empty?

        sorted = nums.sort
        med = sorted[sorted.length / 2]

        if intent == :cumulative
          ax.ecdf(nums, label: "Empirical CDF")
          ax.ylabel = "Cumulative Probability"
          ax.yformatter = :percent
          ax.title = title || "Cumulative Distribution (n = #{nums.length})"
          rationale << "Selected ECDF for cumulative distribution intent (n=#{nums.length})."
        else
          ax.hist(nums, bins: :auto, density: true, alpha: 0.32, label: "Histogram")
          ax.kde(nums, fill: true, rug: nums.length <= 80, label: "KDE")
          ax.axvline(med, linestyle: :dashed, label: "Median (#{med.round(2)})")
          ax.ylabel = "Density"
          ax.title = title || "Distribution Summary (n = #{nums.length})"
          rationale << "Selected density histogram + Silverman KDE + median marker for 1D numeric distribution (n=#{nums.length})."
        end
      end

      def build_kv_chart(ax, hash, intent:, title:, annotate_extrema:, rationale:)
        keys = hash.keys
        vals = hash.values.map(&:to_f)
        parsed_dates = keys.map { |k| parse_temporal(k) }
        all_temporal = parsed_dates.none?(&:nil?)

        if intent == :calendar || (all_temporal && keys.length >= 21 && dense_daily?(parsed_dates))
          date_map = parsed_dates.zip(vals).to_h
          ax.calendar_heatmap(date_map, cmap: :greens)
          ax.title = title || "Daily Activity Calendar"
          rationale << "Selected calendar heatmap for dense daily Date => Numeric series (#{keys.length} days)."
          return
        end

        if all_temporal
          ax.area(parsed_dates, vals, smooth: vals.length <= 24, gradient: :auto)
          ax.title = title || "Time Series Overview"
          annotate_peak(ax, parsed_dates, vals) if annotate_extrema && vals.length >= 4
          rationale << "Selected gradient area time series with DateTime axis (#{keys.length} timestamps)."
          return
        end

        str_hash = hash.each_with_object({}) { |(k, v), h| h[k.to_s] = v.to_f }
        has_pos = vals.any?(&:positive?)
        has_neg = vals.any?(&:negative?)

        if intent == :waterfall || intent == :bridge || (has_pos && has_neg && vals.length >= 3 && vals.length <= 10)
          ax.waterfall(str_hash)
          ax.title = title || "Variance Bridge"
          rationale << "Selected waterfall bridge chart for mixed positive/negative contribution deltas."
        elsif intent == :funnel || looks_like_funnel?(str_hash)
          ax.funnel(str_hash, show_conversion: true)
          ax.title = title || "Conversion Funnel"
          rationale << "Selected conversion funnel for monotonically decreasing stage metrics."
        elsif intent == :composition && vals.all?(&:positive?) && vals.length <= 6
          ax.pie(str_hash, donut: 0.56)
          ax.title = title || "Composition Breakdown"
          rationale << "Selected donut chart for #{vals.length}-slice positive composition."
        else
          max_lbl = str_hash.keys.map(&:length).max || 4
          sorted_h = str_hash.sort_by { |_, v| -v }.to_h
          if sorted_h.length > 6 || max_lbl > 11
            ax.barh(sorted_h.reverse_each.to_h, show_values: true)
            ax.xformatter = :compact if vals.map(&:abs).max >= 10_000
            rationale << "Selected sorted horizontal bar chart with value labels (#{sorted_h.length} categories, max label #{max_lbl} chars)."
          else
            ax.bar(sorted_h, show_values: true)
            ax.yformatter = :compact if vals.map(&:abs).max >= 10_000
            rationale << "Selected sorted vertical bar chart with value labels and anchored zero baseline."
          end
          ax.title = title || "Category Comparison"
        end
      end

      def build_tabular_chart(ax, data, x:, y:, hue:, intent:, title:, annotate_extrema:, rationale:)
        cols = extract_columns(data)
        raise InvalidDataError, "Tabular dataset has no columns" if cols.empty?

        profiles = cols.transform_values { |arr| profile_column(arr) }
        x_col = x ? x.to_sym : pick_x_column(profiles)
        y_col = y ? y.to_sym : pick_y_column(profiles, exclude: x_col)
        hue_col = hue&.to_sym

        raise InvalidDataError, "Could not infer numeric y column from #{cols.keys.inspect}" unless y_col && cols.key?(y_col)

        unless x_col && cols.key?(x_col)
          build_distribution_chart(ax, cols[y_col], intent: intent, title: title || humanize(y_col), rationale: rationale)
          return
        end

        x_prof = profiles[x_col]
        y_vals = cols[y_col].map { |v| v.nil? ? Float::NAN : v.to_f }
        x_vals = x_prof[:type] == :temporal ? x_prof[:parsed] : cols[x_col]

        # Smart semantic formatting from column names
        y_fmt = infer_formatter(y_col, y_vals)
        ax.yformatter = y_fmt if y_fmt
        ax.xlabel = humanize(x_col)
        ax.ylabel = humanize(y_col)

        if x_prof[:type] == :temporal || intent == :trend
          if hue_col && cols.key?(hue_col)
            groups = group_by_column(x_vals, y_vals, cols[hue_col])
            groups.each do |grp, (gx, gy)|
              ax.plot(gx, gy, label: grp.to_s, smooth: gx.length <= 24, downsample: gx.length > 2000 ? :lttb : :auto)
            end
            ax.direct_labels = true if groups.length <= 6
            rationale << "Selected multi-series time-series line chart grouped by `#{hue_col}` with direct end-of-line labels."
          else
            ax.area(x_vals, y_vals, smooth: x_vals.length <= 24, gradient: :auto)
            annotate_peak(ax, x_vals, y_vals) if annotate_extrema && x_vals.length >= 4
            rationale << "Selected temporal area trend chart (`#{x_col}` -> `#{y_col}`#{y_fmt ? ", yformatter: :#{y_fmt}" : ''})."
          end
          ax.title = title || "#{humanize(y_col)} over #{humanize(x_col)}"
        elsif x_prof[:type] == :categorical || intent == :comparison
          if hue_col && cols.key?(hue_col)
            cats = x_vals.map(&:to_s).uniq
            groups = cols[hue_col].map(&:to_s).uniq
            matrix_h = groups.each_with_object({}) do |g, h|
              h[g] = cats.map do |c|
                matches = x_vals.each_index.select { |i| x_vals[i].to_s == c && cols[hue_col][i].to_s == g }
                matches.empty? ? 0.0 : matches.sum { |i| y_vals[i] } / matches.length.to_f
              end
            end
            ax.grouped_bar(matrix_h, categories: cats, show_values: cats.length * groups.length <= 12)
            rationale << "Selected grouped bar chart for categorical `#{x_col}` × `#{hue_col}`."
          elsif x_vals.length > x_vals.uniq.length * 2
            # Repeated measurements per category -> distribution comparison!
            by_cat = Hash.new { |h, k| h[k] = [] }
            x_vals.each_with_index { |c, i| by_cat[c.to_s] << y_vals[i] if y_vals[i].finite? }
            ax.violinplot(by_cat, showmedians: true, showbox: true)
            rationale << "Selected violin + box distribution plot because each `#{x_col}` category has multiple observations."
          else
            agg = Hash.new(0.0)
            x_vals.each_with_index { |c, i| agg[c.to_s] += y_vals[i] if y_vals[i].finite? }
            if agg.length > 6 || (agg.keys.map(&:length).max || 0) > 11
              ax.barh(agg.sort_by { |_, v| v }.to_h, show_values: true)
              ax.xformatter = y_fmt if y_fmt
              ax.yformatter = :auto
              ax.xlabel, ax.ylabel = humanize(y_col), humanize(x_col)
              rationale << "Selected horizontal bar chart for #{agg.length} categorical `#{x_col}` labels."
            else
              ax.bar(agg.sort_by { |_, v| -v }.to_h, show_values: true)
              rationale << "Selected vertical bar chart with direct value labels for `#{x_col}`."
            end
          end
          ax.title = title || "#{humanize(y_col)} by #{humanize(x_col)}"
        else
          # Numeric x vs Numeric y
          if intent == :relationship && !hue_col
            ax.regplot(x_vals.map(&:to_f), y_vals, order: 1, ci: true, show_r2: true)
            rationale << "Selected OLS regression plot with 95% confidence band and R^2 for numeric relationship."
          elsif x_vals.length > 2500 && !hue_col
            ax.hexbin(x_vals.map(&:to_f), y_vals, gridsize: 16, cmap: :viridis, colorbar: true)
            rationale << "Selected hexbin density plot to prevent overplotting across #{x_vals.length} points."
          elsif hue_col && cols.key?(hue_col)
            groups = group_by_column(x_vals.map(&:to_f), y_vals, cols[hue_col])
            groups.each { |grp, (gx, gy)| ax.scatter(gx, gy, label: grp.to_s, alpha: x_vals.length > 500 ? 0.5 : 0.85) }
            rationale << "Selected grouped scatter plot (`#{x_col}` vs `#{y_col}`, colored by `#{hue_col}`)."
          else
            ax.scatter(x_vals.map(&:to_f), y_vals, alpha: x_vals.length > 500 ? 0.45 : 0.85)
            rationale << "Selected scatter plot for continuous `#{x_col}` vs `#{y_col}`."
          end
          ax.title = title || "#{humanize(y_col)} vs #{humanize(x_col)}"
        end
      end

      # --- Profiling Helpers ---

      def extract_columns(data)
        if data.is_a?(Hash)
          return data.each_with_object({}) { |(k, v), h| h[k.to_sym] = v }
        end

        if data.is_a?(Array) && data.first.is_a?(Hash)
          keys = data.flat_map(&:keys).uniq
          return keys.each_with_object({}) do |k, h|
            h[k.to_sym] = data.map { |row| row.key?(k) ? row[k] : row[k.to_s] }
          end
        end

        if data.is_a?(Array) && data.first.is_a?(Struct)
          keys = data.first.members
          return keys.each_with_object({}) { |k, h| h[k.to_sym] = data.map { |r| r[k] } }
        end

        # Polars / Rover DataFrames or ActiveRecord::Relation
        if data.respond_to?(:columns) && data.respond_to?(:[])
          return data.columns.each_with_object({}) { |c, h| h[c.to_sym] = Data.to_array(data[c]) }
        end

        {}
      end

      def profile_column(values)
        non_nil = values.compact
        return { type: :empty } if non_nil.empty?

        if non_nil.all? { |v| v.is_a?(Numeric) }
          return { type: :numeric, cardinality: non_nil.uniq.length }
        end

        parsed = values.map { |v| parse_temporal(v) }
        if non_nil.length == parsed.compact.length
          return { type: :temporal, parsed: parsed, cardinality: parsed.compact.uniq.length }
        end

        { type: :categorical, cardinality: non_nil.uniq.length }
      end

      def pick_x_column(profiles)
        profiles.find { |_, p| p[:type] == :temporal }&.first ||
          profiles.find { |_, p| p[:type] == :categorical }&.first ||
          profiles.find { |_, p| p[:type] == :numeric }&.first
      end

      def pick_y_column(profiles, exclude:)
        profiles.find { |k, p| k != exclude && p[:type] == :numeric }&.first
      end

      def infer_formatter(col_name, vals)
        name = col_name.to_s
        return :currency if CURRENCY_RE.match?(name)
        return :percent if PERCENT_RE.match?(name)

        finite = vals.select(&:finite?)
        return :compact if !finite.empty? && finite.map(&:abs).max >= 10_000

        nil
      end

      def parse_temporal(v)
        return v if v.is_a?(Date) || v.is_a?(Time)
        return nil unless v.is_a?(String) && ISO_DATE_RE.match?(v)

        v.include?(":") ? Time.parse(v) : Date.parse(v)
      rescue ArgumentError
        nil
      end

      def dense_daily?(dates)
        epochs = dates.map { |d| Scale::DateTime.to_epoch(d) }.sort
        return false if epochs.length < 2

        span_days = (epochs.last - epochs.first) / 86_400.0
        span_days >= 14.0 && span_days <= 400.0 && (epochs.length / span_days) >= 0.45
      end

      def looks_like_funnel?(str_hash)
        return false if str_hash.length < 3 || str_hash.length > 8

        vals = str_hash.values
        return false unless vals.all?(&:positive?)

        monotone_dec = vals.each_cons(2).all? { |a, b| a >= b }
        keyword_hit = str_hash.keys.any? { |k| FUNNEL_RE.match?(k) }
        monotone_dec && keyword_hit
      end

      def group_by_column(xs, ys, hues)
        groups = Hash.new { |h, k| h[k] = [[], []] }
        xs.each_with_index do |xv, i|
          g = hues[i]
          groups[g][0] << xv
          groups[g][1] << ys[i]
        end
        groups
      end

      def annotate_peak(ax, xs, ys)
        pairs = xs.zip(ys).select { |_, y| y.is_a?(Numeric) && y.finite? }
        return if pairs.length < 4

        peak_x, peak_y = pairs.max_by(&:last)
        ax.annotate("Peak: #{format_short(peak_y)}", xy: [peak_x, peak_y], arrow: true)
      end

      def format_short(v)
        av = v.abs
        if av >= 1_000_000
          format("%.2fM", v / 1_000_000.0)
        elsif av >= 10_000
          format("%.1fk", v / 1_000.0)
        else
          v.round(2).to_s.sub(/\.0\z/, "")
        end
      end

      def humanize(sym)
        sym.to_s.tr("_", " ").split.map(&:capitalize).join(" ")
      end
    end
  end
end
