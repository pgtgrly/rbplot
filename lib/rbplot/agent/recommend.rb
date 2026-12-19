# frozen_string_literal: true

require "date"
require "time"

module Rbplot
  # Chart recommendation from data and intent, without a language model.
  #
  #   rec = Rbplot.recommend(rows, intent: :compare_growth, measure: :revenue,
  #                          dimension: :region, time: :quarter)
  #   rec.best.chart      # => :line
  #   rec.best.reasons    # => ["Shows how each region changes over 8 quarters", ...]
  #   rec.rejected        # => [{ chart: :pie, reason: "..." }, ...]
  #   rec.figure          # => Rbplot::Figure for the best candidate
  #   Rbplot.explore(rows, intent: :compare) # => a Figure with the top candidates side by side
  #
  # It profiles each column (quantitative, temporal, nominal; cardinality, sign, missing values),
  # enumerates the charts that can encode those fields, rejects the ones that can't work and
  # says why, then ranks the rest by how well they serve the intent. The rules follow the
  # usual perceptual ranking (position on a common scale beats length beats angle and area)
  # and the constraints in Draco/CompassQL, simplified.
  module Recommend
    INTENTS = %i[auto trend compare compare_growth rank distribution relationship composition change].freeze

    CHART_NAMES = {
      line: "Line chart", multi_line: "Multi-series line", small_multiples: "Small multiples",
      highlight_line: "Highlighted line",
      bar: "Bar chart", barh_sorted: "Sorted horizontal bars", grouped_bar: "Grouped bars",
      stacked_bar: "Stacked bars", pie: "Pie chart", heatmap: "Heatmap", dumbbell: "Dumbbell chart",
      slope: "Slope chart", scatter: "Scatter plot", histogram: "Histogram", boxplot: "Box plot"
    }.freeze

    INTENT_FIT = {
      trend: %i[line multi_line small_multiples highlight_line],
      compare: %i[bar barh_sorted grouped_bar dumbbell],
      compare_growth: %i[multi_line small_multiples highlight_line slope dumbbell grouped_bar],
      rank: %i[barh_sorted bar dumbbell],
      distribution: %i[histogram boxplot],
      relationship: %i[scatter heatmap],
      composition: %i[stacked_bar pie],
      change: %i[dumbbell slope grouped_bar]
    }.freeze

    Field = Struct.new(:name, :type, :cardinality, :missing, :min, :max, :values, keyword_init: true) do
      def to_h = { name: name, type: type, cardinality: cardinality, missing: missing, min: min, max: max }
    end

    # `builder` draws into one Axes; `figure_builder` (small multiples) makes a whole Figure.
    Candidate = Struct.new(:chart, :score, :reasons, :builder, :figure_builder, keyword_init: true) do
      def name = CHART_NAMES.fetch(chart, chart.to_s)
      def to_h = { chart: chart, name: name, score: score, reasons: reasons }
    end

    class Recommendation
      attr_reader :candidates, :rejected, :fields, :intent, :roles

      def initialize(candidates:, rejected:, fields:, intent:, roles:)
        @candidates = candidates
        @rejected = rejected
        @fields = fields
        @intent = intent
        @roles = roles
      end

      def best = @candidates.first

      # Builds the Figure for a candidate (the best one by default).
      def figure(index = 0, width: 720, height: 420, theme: nil, **opts)
        cand = @candidates.fetch(index) { raise ArgumentError, "no candidate ##{index}" }
        return cand.figure_builder.call(width: width, height: height, theme: theme) if cand.figure_builder

        fig = Rbplot.figure(width: width, height: height, **(theme ? { theme: theme } : {}), **opts)
        cand.builder.call(fig.gca)
        fig.auto_rationale = cand.reasons.join(" ") if fig.respond_to?(:auto_rationale=)
        fig
      end

      def to_h
        { intent: @intent, roles: @roles, fields: @fields.map(&:to_h),
          candidates: @candidates.map(&:to_h), rejected: @rejected }
      end

      def to_markdown
        lines = ["**Intent:** #{@intent}  **Fields:** #{@roles.compact.map { |k, v| "#{k}=#{v}" }.join(", ")}", ""]
        @candidates.each_with_index do |c, i|
          lines << "#{i + 1}. **#{c.name}** (#{c.score}) — #{c.reasons.join("; ")}"
        end
        unless @rejected.empty?
          lines << "" << "Not recommended:"
          @rejected.each { |r| lines << "- #{CHART_NAMES.fetch(r[:chart], r[:chart])}: #{r[:reason]}" }
        end
        lines.join("\n")
      end
    end

    module_function

    def recommend(data, intent: :auto, measure: nil, dimension: nil, time: nil, x: nil, y: nil, top: nil)
      intent = (intent || :auto).to_sym
      raise ArgumentError, "unknown intent #{intent.inspect}; use one of #{INTENTS.join(", ")}" unless INTENTS.include?(intent)

      rows = normalize_rows(data)
      raise ArgumentError, "recommend needs at least one row of data" if rows.empty?

      fields = profile(rows)
      roles = assign_roles(fields, measure: measure || y, dimension: dimension, time: time, x: x)
      intent = infer_intent(roles, fields) if intent == :auto

      cands = []
      rejected = []
      enumerate(rows, fields, roles, intent) do |chart, score, reasons, builder, reject|
        if reject
          rejected << { chart: chart, reason: reject }
        else
          bonus = INTENT_FIT.fetch(intent, []).index(chart)
          if bonus
            score += 30 - 4 * bonus
            reasons = ["Fits the #{intent.to_s.tr("_", " ")} intent", *reasons]
          end
          fb = builder.is_a?(Hash) ? builder[:figure] : nil
          ax_builder = builder.is_a?(Hash) ? builder[:axes] : builder
          cands << Candidate.new(chart: chart, score: score.clamp(0, 100), reasons: reasons, builder: ax_builder, figure_builder: fb)
        end
      end
      cands.sort_by! { |c| [-c.score, CHART_NAMES.keys.index(c.chart) || 99] }
      cands = cands.first(top) if top
      raise ArgumentError, "no chart fits these fields: #{rejected.map { |r| r[:reason] }.uniq.join("; ")}" if cands.empty?

      Recommendation.new(candidates: cands, rejected: rejected, fields: fields, intent: intent, roles: roles)
    end

    # The top candidates side by side, each titled with its rank and score.
    def explore(data, top: 4, width: 1100, height: nil, **opts)
      rec = recommend(data, **opts)
      picks = rec.candidates.reject(&:figure_builder).first(top)
      cols = picks.length > 2 ? 2 : picks.length
      rows = (picks.length / cols.to_f).ceil
      fig, axes = Figure.subplots(rows, cols, figsize: nil, width: width, height: height || 330 * rows)
      axes = Array(axes).flatten
      picks.each_with_index do |c, i|
        c.builder.call(axes[i])
        axes[i].title = "#{i + 1}. #{c.name} · #{c.score}"
        axes[i].subtitle = c.reasons.first(2).join(". ")
      end
      axes[picks.length..]&.each { |ax| ax.visible = false if ax.respond_to?(:visible=) }
      fig.suptitle("Chart options for #{rec.intent.to_s.tr("_", " ")}")
      fig
    end

    # --- profiling ----------------------------------------------------------------------------

    def normalize_rows(data)
      data = data.to_a if data.respond_to?(:to_a) && !data.is_a?(Hash) && !data.is_a?(Array)
      case data
      when Array
        if data.first.is_a?(Hash)
          data.map { |r| r.transform_keys(&:to_s) }
        elsif data.all? { |v| v.is_a?(Numeric) || v.nil? }
          data.map { |v| { "value" => v } }
        elsif data.first.is_a?(Array)
          data.map { |k, v| { "key" => k, "value" => v } }
        else
          raise ArgumentError, "recommend expects rows (Array of Hashes), columns (Hash of Arrays), a Hash of key => value, or numbers"
        end
      when Hash
        cols = data.transform_keys(&:to_s)
        if cols.values.all? { |v| v.is_a?(Array) } && cols.values.map(&:length).uniq.length == 1
          n = cols.values.first.length
          (0...n).map { |i| cols.to_h { |k, v| [k, v[i]] } }
        else
          data.map { |k, v| { "key" => k.is_a?(Array) ? k.join(" / ") : k, "value" => v } }
        end
      else
        raise ArgumentError, "unsupported data: #{data.class}"
      end
    end

    TIME_NAME = /\A(date|day|week|month|quarter|year|time|period|created_at|updated_at|timestamp)\z|_(at|on|date)\z/i

    def profile(rows)
      names = rows.flat_map(&:keys).uniq
      names.map do |name|
        vals = rows.map { |r| r[name] }
        present = vals.compact
        type = if present.empty? then :empty
               elsif present.all? { |v| temporal?(v) } then :temporal
               elsif present.all? { |v| v.is_a?(Numeric) }
                 name.match?(TIME_NAME) && present.all? { |v| v.is_a?(Integer) } ? :temporal : :quantitative
               elsif present.all? { |v| v.is_a?(String) && v.match?(/\A\d{4}(-Q[1-4]|-\d{2}(-\d{2})?)?\z/) } then :temporal
               else :nominal
               end
        nums = type == :quantitative ? present.select { |v| v.is_a?(Numeric) && (!v.is_a?(Float) || v.finite?) } : []
        Field.new(name: name, type: type, cardinality: present.uniq.length, missing: vals.length - present.length,
                  min: nums.min, max: nums.max, values: vals)
      end
    end

    def temporal?(v)
      v.is_a?(::Date) || v.is_a?(::Time) || (defined?(::ActiveSupport::TimeWithZone) && v.is_a?(::ActiveSupport::TimeWithZone))
    end

    def assign_roles(fields, measure:, dimension:, time:, x:)
      by_name = fields.to_h { |f| [f.name, f] }
      pick = ->(name) { name && (by_name[name.to_s] || raise(ArgumentError, "no column named #{name.inspect}; have #{by_name.keys.join(", ")}")) }
      m = pick.call(measure)
      t = pick.call(time)
      d = pick.call(dimension)
      xf = pick.call(x)
      t ||= xf if xf&.type == :temporal
      d ||= xf if xf && xf.type == :nominal
      quants = fields.select { |f| f.type == :quantitative }
      m ||= quants.find { |f| f != xf } || quants.first
      t ||= fields.find { |f| f.type == :temporal }
      d ||= fields.find { |f| f.type == :nominal && f.cardinality <= 60 && f != t }
      second = fields.find { |f| f.type == :nominal && f != d && f.cardinality <= 12 }
      x2 = xf if xf&.type == :quantitative && xf != m
      x2 ||= quants.find { |f| f != m }
      { measure: m&.name, dimension: d&.name, time: t&.name, second_dimension: second&.name, x_measure: x2&.name }
    end

    def infer_intent(roles, fields)
      if roles[:time] && roles[:measure] then roles[:dimension] ? :compare_growth : :trend
      elsif roles[:dimension] && roles[:measure] then :compare
      elsif roles[:measure] && roles[:x_measure] then :relationship
      elsif roles[:measure] then :distribution
      elsif fields.any? { |f| f.type == :nominal } then :composition
      else :compare
      end
    end

    # --- enumeration ---------------------------------------------------------------------------

    def enumerate(rows, fields, roles, intent)
      f = fields.to_h { |fl| [fl.name, fl] }
      m = roles[:measure] && f[roles[:measure]]
      d = roles[:dimension] && f[roles[:dimension]]
      t = roles[:time] && f[roles[:time]]
      d2 = roles[:second_dimension] && f[roles[:second_dimension]]
      xq = roles[:x_measure] && f[roles[:x_measure]]
      how = m && m.name.match?(/rate|ratio|pct|percent|share|avg|average|mean|median|score|price/i) ? :mean : :sum

      if m && t
        periods = t.cardinality
        if d.nil?
          yield :line, 68, ["Shows #{m.name} across #{periods} #{t.name} values", "Position on a common scale reads change precisely"], line_builder(rows, t, m, nil, how), nil
        elsif d.cardinality <= 7
          yield :multi_line, 70, ["One line per #{d.name} (#{d.cardinality}) over #{periods} periods", "Direct labels can replace the legend"], line_builder(rows, t, m, d, how), nil
        else
          yield :multi_line, 0, [], nil, "#{d.cardinality} #{d.name} values would make a tangle of lines; use small multiples or highlight a few"
        end
        if d && d.cardinality.between?(2, 16)
          yield :small_multiples, 60 + (d.cardinality > 7 ? 10 : 0), ["One small panel per #{d.name} with a shared y axis", "Works for #{d.cardinality} groups without overlap"],
                { axes: highlight_builder(rows, t, m, d, how), figure: multiples_figure(rows, t, m, d, how) }, nil
        elsif d
          yield :small_multiples, 0, [], nil, "#{d.cardinality} panels is too many to compare"
        end
        if d && d.cardinality >= 3
          yield :highlight_line, 50 + (d.cardinality > 7 ? 18 : 0), ["The leading #{d.name} in colour, the other #{d.cardinality - 1} in grey for context", "Avoids a tangle of #{d.cardinality} coloured lines"],
                highlight_builder(rows, t, m, d, how), nil
        end
        if d && periods == 2
          yield :dumbbell, 66, ["Two periods: the gap between dots is the change per #{d.name}"], dumbbell_builder(rows, t, m, d, how), nil
          if d.cardinality <= 12
            yield :slope, 62, ["Two periods: slope shows direction and size of change per #{d.name}"], slope_builder(rows, t, m, d, how), nil
          end
        elsif intent == :change || intent == :compare_growth
          yield :dumbbell, 0, [], nil, "#{t.name} has #{periods} values; a dumbbell compares exactly two" if d
        end
        if d && periods <= 6 && d.cardinality <= 8
          yield :grouped_bar, 52, ["Few periods (#{periods}) and groups (#{d.cardinality}): bars compare exact values per period"], grouped_builder(rows, t, d, m, how), nil
        end
        if d && m.min.to_f >= 0 && d.cardinality <= 8 && periods <= 24
          yield :stacked_bar, 48 + (intent == :composition ? 10 : 0), ["Shows each #{d.name}'s share of the total per #{t.name}"], stacked_builder(rows, t, d, m, how), nil
        end
      end

      if m && d && (t.nil? || intent == :compare || intent == :rank || intent == :composition)
        n = d.cardinality
        long = d.values.compact.map(&:to_s).map(&:length).max.to_i > 12
        if n <= 12 && !long
          yield :bar, 64, ["#{n} #{d.name} values compared by bar length from zero", "#{how == :mean ? "Average" : "Total"} #{m.name} per #{d.name}"], bar_builder(rows, d, m, how, horizontal: false), nil
        else
          yield :bar, 0, [], nil, long ? "long #{d.name} labels would rotate or truncate; use horizontal bars" : "#{n} vertical bars are hard to label"
        end
        if n <= 40
          yield :barh_sorted, 60 + (n > 12 || long ? 8 : 0), ["Sorted so rank reads top to bottom", "Horizontal bars keep #{d.name} labels readable"], bar_builder(rows, d, m, how, horizontal: true), nil
        else
          yield :barh_sorted, 0, [], nil, "#{n} categories; show the top 20 and group the rest as Other"
        end
        if m.min.to_f.negative?
          yield :pie, 0, [], nil, "#{m.name} has negative values, which a pie can't show"
        elsif n > 5
          yield :pie, 0, [], nil, "#{n} slices; angles are hard to compare beyond about 5"
        else
          yield :pie, 40 + (intent == :composition ? 12 : 0), ["#{n} parts of a whole", "Readers judge angles less precisely than lengths"], pie_builder(rows, d, m, how), nil
        end
        if d2
          cells = d.cardinality * d2.cardinality
          if cells >= 20
            yield :heatmap, 50 + (intent == :relationship ? 10 : 0), ["#{d.cardinality} × #{d2.cardinality} grid of #{m.name}", "Colour shows patterns across both dimensions"], heatmap_builder(rows, d, d2, m, how), nil
          else
            yield :grouped_bar, 54, ["#{d.name} by #{d2.name} (#{cells} bars)"], grouped_builder(rows, d2, d, m, how), nil
          end
        end
        if (5..).cover?(rows.length / [n, 1].max) && n <= 12 && (intent == :distribution || intent == :compare)
          yield :boxplot, 46 + (intent == :distribution ? 12 : 0), ["Shows spread, not just the #{how}, of #{m.name} per #{d.name}"], box_builder(rows, d, m), nil
        end
      end

      if m && xq
        pts = rows.count { |r| r[m.name].is_a?(Numeric) && r[xq.name].is_a?(Numeric) }
        yield :scatter, 62 + (intent == :relationship ? 8 : 0), ["#{pts} points of #{xq.name} against #{m.name}", pts > 2000 ? "Dense: drawn as a density image" : "Each point is one row"], scatter_builder(rows, xq, m, d), nil
      end

      if m && (intent == :distribution || (!t && !d && !xq))
        n = m.values.count { |v| v.is_a?(Numeric) }
        if n >= 20
          yield :histogram, 64, ["#{n} values of #{m.name}", "Bin width from the Freedman–Diaconis rule"], hist_builder(m), nil
        else
          yield :histogram, 0, [], nil, "only #{n} values; show them as points instead"
        end
      end
    end

    # --- aggregation helpers ---------------------------------------------------------------------

    def aggregate(rows, keys, measure, how)
      groups = Hash.new { |h, k| h[k] = [] }
      rows.each do |r|
        v = r[measure]
        next unless v.is_a?(Numeric) && (!v.is_a?(Float) || v.finite?)

        groups[keys.map { |k| r[k] }] << v
      end
      groups.transform_values { |vs| how == :mean ? vs.sum.fdiv(vs.length) : vs.sum }
    end

    def ordered(values)
      vals = values.compact.uniq
      vals.all? { |v| v.is_a?(Comparable) } ? (vals.sort rescue vals) : vals
    end

    def to_time(v)
      case v
      when ::Date, ::Time then v
      when Integer then ::Date.new(v, 1, 1)
      when /\A(\d{4})-Q([1-4])\z/ then ::Date.new($1.to_i, ($2.to_i - 1) * 3 + 1, 1)
      when /\A\d{4}-\d{2}\z/ then ::Date.parse("#{v}-01")
      when String then ::Date.parse(v)
      else v
      end
    end

    def ylabel(m, how, total: false)
      return "Average #{m.name}" if how == :mean

      total ? "Total #{m.name}" : m.name.to_s
    end

    # --- builders ----------------------------------------------------------------------------------

    def line_builder(rows, t, m, d, how)
      lambda do |ax|
        if d
          agg = aggregate(rows, [d.name, t.name], m.name, how)
          ordered(d.values).each do |g|
            pts = agg.select { |(gg, _), _| gg == g }.map { |(_, tt), v| [to_time(tt), v] }.sort_by(&:first)
            ax.plot(pts.map(&:first), pts.map(&:last), label: g.to_s) unless pts.empty?
          end
          ax.direct_labels = true if ax.respond_to?(:direct_labels=)
        else
          pts = aggregate(rows, [t.name], m.name, how).map { |(tt), v| [to_time(tt), v] }.sort_by(&:first)
          ax.plot(pts.map(&:first), pts.map(&:last), label: m.name.to_s)
        end
        ax.ylabel = ylabel(m, how)
      end
    end

    def multiples_figure(rows, t, m, d, how)
      lambda do |width:, height:, theme:|
        agg = aggregate(rows, [d.name, t.name], m.name, how)
        data = agg.map { |(g, tt), v| { d.name => g.to_s, t.name => to_time(tt), m.name => v } }.sort_by { |r| r[t.name] }
        _ = [width, height]
        Rbplot.facet(data, col: d.name, kind: :line, x: t.name, y: m.name, col_wrap: [d.cardinality, 3].min,
                     title: "#{ylabel(m, how)} by #{d.name}", **(theme ? { theme: theme } : {}))
      end
    end

    def highlight_builder(rows, t, m, d, how)
      lambda do |ax|
        agg = aggregate(rows, [d.name, t.name], m.name, how)
        totals = agg.group_by { |(g, _), _| g }.transform_values { |kv| kv.sum { |_, v| v } }
        top = totals.max_by { |_, v| v }&.first
        ordered(d.values).each do |g|
          pts = agg.select { |(gg, _), _| gg == g }.map { |(_, tt), v| [to_time(tt), v] }.sort_by(&:first)
          next if pts.empty?

          ax.plot(pts.map(&:first), pts.map(&:last), label: g == top ? g.to_s : nil,
                  color: g == top ? :default : "#a1a1aa", alpha: g == top ? 1.0 : 0.55, linewidth: g == top ? 2.4 : 1.2)
        end
        ax.direct_labels = true if ax.respond_to?(:direct_labels=)
        ax.ylabel = ylabel(m, how)
      end
    end

    def dumbbell_builder(rows, t, m, d, how)
      lambda do |ax|
        agg = aggregate(rows, [d.name, t.name], m.name, how)
        p0, p1 = ordered(t.values).first(2)
        groups = ordered(d.values).select { |g| agg.key?([g, p0]) && agg.key?([g, p1]) }
        groups = groups.sort_by { |g| agg[[g, p1]] - agg[[g, p0]] }
        groups.each_with_index do |g, i|
          ax.plot([agg[[g, p0]], agg[[g, p1]]], [i, i], color: "#9ca3af", linewidth: 2.5)
        end
        ys = (0...groups.length).to_a
        ax.scatter(groups.map { |g| agg[[g, p0]] }, ys, label: p0.to_s, s: 60)
        ax.scatter(groups.map { |g| agg[[g, p1]] }, ys, label: p1.to_s, s: 60)
        ax.set_yticks(ys, groups.map(&:to_s)) if ax.respond_to?(:set_yticks)
        ax.xlabel = ylabel(m, how)
      end
    end

    def slope_builder(rows, t, m, d, how)
      lambda do |ax|
        agg = aggregate(rows, [d.name, t.name], m.name, how)
        p0, p1 = ordered(t.values).first(2)
        ordered(d.values).each do |g|
          next unless agg.key?([g, p0]) && agg.key?([g, p1])

          ax.plot([0, 1], [agg[[g, p0]], agg[[g, p1]]], label: g.to_s, marker: :solid_circle)
        end
        ax.set_xticks([0, 1], [p0.to_s, p1.to_s]) if ax.respond_to?(:set_xticks)
        ax.direct_labels = true if ax.respond_to?(:direct_labels=)
        ax.ylabel = ylabel(m, how)
      end
    end

    def grouped_builder(rows, cat, group, m, how)
      lambda do |ax|
        agg = aggregate(rows, [group.name, cat.name], m.name, how)
        cats = ordered(cat.values)
        data = ordered(group.values).to_h { |g| [g.to_s, cats.map { |c| agg[[g, c]] || 0 }] }
        ax.grouped_bar(data, categories: cats.map(&:to_s))
        ax.ylabel = ylabel(m, how)
      end
    end

    def stacked_builder(rows, cat, group, m, how)
      lambda do |ax|
        agg = aggregate(rows, [group.name, cat.name], m.name, how)
        cats = ordered(cat.values)
        data = ordered(group.values).to_h { |g| [g.to_s, cats.map { |c| agg[[g, c]] || 0 }] }
        ax.stacked_bar(data, categories: cats.map(&:to_s))
        ax.ylabel = ylabel(m, how)
      end
    end

    def bar_builder(rows, d, m, how, horizontal:)
      lambda do |ax|
        agg = aggregate(rows, [d.name], m.name, how).map { |(k), v| [k.to_s, v] }
        if horizontal
          agg = agg.sort_by { |_, v| v }
          ax.barh(agg.map(&:first), agg.map(&:last))
          ax.xlabel = ylabel(m, how, total: rows.length > agg.length)
        else
          agg = agg.sort_by { |k, _| ordered(d.values).index { |x| x.to_s == k } || 0 }
          ax.bar(agg.map(&:first), agg.map(&:last))
          ax.ylabel = ylabel(m, how, total: rows.length > agg.length)
        end
      end
    end

    def pie_builder(rows, d, m, how)
      lambda do |ax|
        agg = aggregate(rows, [d.name], m.name, how).sort_by { |_, v| -v }
        ax.pie(agg.map(&:last), labels: agg.map { |(k), _| k.to_s })
      end
    end

    def heatmap_builder(rows, d, d2, m, how)
      lambda do |ax|
        agg = aggregate(rows, [d.name, d2.name], m.name, how)
        r = ordered(d.values)
        c = ordered(d2.values)
        matrix = r.map { |a| c.map { |b| agg[[a, b]] || 0 } }
        ax.heatmap(matrix, xticklabels: c.map(&:to_s), yticklabels: r.map(&:to_s))
      rescue ArgumentError
        ax.heatmap(matrix)
      end
    end

    def box_builder(rows, d, m)
      lambda do |ax|
        groups = ordered(d.values)
        sets = groups.map { |g| rows.select { |r| r[d.name] == g }.map { |r| r[m.name] }.select { |v| v.is_a?(Numeric) } }
        ax.boxplot(sets, labels: groups.map(&:to_s))
        ax.ylabel = m.name.to_s
      end
    end

    def scatter_builder(rows, xq, m, d)
      lambda do |ax|
        pts = rows.select { |r| r[m.name].is_a?(Numeric) && r[xq.name].is_a?(Numeric) }
        if d && d.cardinality <= 7
          ordered(d.values).each do |g|
            sel = pts.select { |r| r[d.name] == g }
            ax.scatter(sel.map { |r| r[xq.name] }, sel.map { |r| r[m.name] }, label: g.to_s) unless sel.empty?
          end
        else
          ax.scatter(pts.map { |r| r[xq.name] }, pts.map { |r| r[m.name] })
        end
        ax.xlabel = xq.name.to_s
        ax.ylabel = m.name.to_s
      end
    end

    def hist_builder(m)
      lambda do |ax|
        ax.hist(m.values.select { |v| v.is_a?(Numeric) })
        ax.xlabel = m.name.to_s
        ax.ylabel = "Count"
      end
    end
  end

  def self.recommend(data, **opts) = Recommend.recommend(data, **opts)
  def self.explore(data, **opts) = Recommend.explore(data, **opts)
end
