# frozen_string_literal: true

module Rbplot
  # Aggregation in the database for ActiveRecord relations, so big tables chart without
  # loading rows:
  #
  #   ax.hist(Order.all, column: :total, bins: 40)                 # one GROUP BY
  #   ax.boxplot(Order.all, column: :total, by: :plan)              # quantiles per plan
  #   ax.datashade(Ride.all, x: :pickup_lng, y: :pickup_lat)        # 2-D bins at pixel size
  #
  # Column names must exist on the model (or be Arel.sql expressions you wrote), so user
  # input never reaches SQL unquoted. Works on PostgreSQL, MySQL and SQLite; PostgreSQL
  # uses percentile_cont for quantiles, others a portable ORDER BY ... OFFSET query.
  module SQL
    module_function

    def relation?(obj)
      !obj.is_a?(Array) && !obj.is_a?(Hash) && obj.respond_to?(:to_sql) && obj.respond_to?(:connection) &&
        obj.respond_to?(:where) && obj.respond_to?(:pluck)
    end

    def column(rel, name)
      return name.to_s if defined?(::Arel::Nodes::SqlLiteral) && name.is_a?(::Arel::Nodes::SqlLiteral)

      n = name.to_s
      unless rel.klass.column_names.include?(n)
        raise InvalidDataError, "#{rel.klass.name} has no column #{n.inspect} (pass Arel.sql(\"...\") for an expression)"
      end

      conn = rel.connection
      "#{conn.quote_table_name(rel.klass.table_name)}.#{conn.quote_column_name(n)}"
    end

    def adapter(rel)
      rel.connection.adapter_name.to_s.downcase
    end

    def sql(text)
      defined?(::Arel) ? ::Arel.sql(text) : text
    end

    def num(v)
      f = v.to_f
      raise InvalidDataError, "non-finite bound #{v.inspect}" unless f.finite?

      format("%.17g", f)
    end

    # floor() for a non-negative expression on every adapter (SQLite's CAST truncates).
    def floor(rel, expr)
      adapter(rel).include?("sqlite") ? "CAST((#{expr}) AS INTEGER)" : "FLOOR(#{expr})"
    end

    def non_null(rel, *cols)
      cols.reduce(rel) { |r, c| r.where(sql("#{c} IS NOT NULL")) }
    end

    def minmax(rel, name)
      c = column(rel, name)
      lo, hi = non_null(rel, c).pick(sql("MIN(#{c})"), sql("MAX(#{c})"))
      [lo&.to_f, hi&.to_f]
    end

    # { edges: [...], counts: [...] } with the same binning as Axes#hist.
    def histogram(rel, name, bins: :auto, range: nil)
      c = column(rel, name)
      lo, hi = range ? range.map(&:to_f) : minmax(rel, name)
      raise InvalidDataError, "Histogram requires at least one value in #{name}" if lo.nil?

      if (hi - lo).abs < 1e-12
        lo -= 0.5
        hi += 0.5
      end
      scoped = non_null(rel, c).where(sql("#{c} >= #{num(lo)} AND #{c} <= #{num(hi)}"))
      nbins = if bins == :auto
                [(Math.log2([scoped.count, 1].max).ceil + 1), 5].max.clamp(5, 40)
              else
                [bins.to_i, 1].max
              end
      width = (hi - lo) / nbins.to_f
      edges = (0..nbins).map { |i| i == nbins ? hi : lo + i * width }
      expr = "CASE WHEN #{c} >= #{num(hi)} THEN #{nbins - 1} ELSE #{floor(rel, "(#{c} - #{num(lo)}) / #{num(width)}")} END"
      counts = Array.new(nbins, 0)
      scoped.group(sql(expr)).pluck(sql(expr), sql("COUNT(*)")).each do |b, n|
        i = b.to_i.clamp(0, nbins - 1)
        counts[i] += n.to_i
      end
      { edges: edges, counts: counts }
    end

    # Counts on a w x h pixel grid over the given limits (row 0 at the top), as datashade uses.
    def bin2d(rel, x, y, xlim:, ylim:, width:, height:)
      cx = column(rel, x)
      cy = column(rel, y)
      x0, x1 = xlim.map(&:to_f)
      y0, y1 = ylim.map(&:to_f)
      bx = floor(rel, "(#{cx} - #{num(x0)}) / #{num((x1 - x0) / width)}")
      by = floor(rel, "(#{num(y1)} - #{cy}) / #{num((y1 - y0) / height)}")
      scoped = non_null(rel, cx, cy).where(sql("#{cx} >= #{num(x0)} AND #{cx} < #{num(x1)} AND #{cy} > #{num(y0)} AND #{cy} <= #{num(y1)}"))
      counts = Array.new(width * height, 0)
      scoped.group(sql(bx), sql(by)).pluck(sql(bx), sql(by), sql("COUNT(*)")).each do |i, j, n|
        i = i.to_i
        j = j.to_i
        counts[j * width + i] += n.to_i if i >= 0 && j >= 0 && i < width && j < height
      end
      counts
    end

    # Box-plot statistics like Data.boxplot_stats, per group of `by` (or one group).
    def box_stats(rel, name, by: nil, whis: 1.5, max_groups: 50, max_outliers: 1000)
      c = column(rel, name)
      base = non_null(rel, c)
      return [[nil, one_box(base, c, whis, max_outliers)]] unless by

      g = column(rel, by)
      groups = base.where(sql("#{g} IS NOT NULL")).distinct.order(sql(g)).limit(max_groups + 1).pluck(sql(g))
      raise InvalidDataError, "More than #{max_groups} groups in #{by}; filter the relation first" if groups.length > max_groups

      groups.map { |key| [key, one_box(base.where(sql("#{g} = #{rel.connection.quote(key)}")), c, whis, max_outliers)] }
    end

    def one_box(rel, c, whis, max_outliers)
      n = rel.count
      raise InvalidDataError, "Boxplot requires at least one value" if n.zero?

      q1, med, q3 = quantiles(rel, c, [0.25, 0.5, 0.75], n)
      iqr = q3 - q1
      lf = q1 - whis * iqr
      hf = q3 + whis * iqr
      mn, mx = rel.pick(sql("MIN(#{c})"), sql("MAX(#{c})")).map(&:to_f)
      wl = rel.where(sql("#{c} >= #{num(lf)}")).pick(sql("MIN(#{c})"))&.to_f || mn
      wh = rel.where(sql("#{c} <= #{num(hf)}")).pick(sql("MAX(#{c})"))&.to_f || mx
      outliers = rel.where(sql("#{c} < #{num(lf)} OR #{c} > #{num(hf)}")).order(sql(c)).limit(max_outliers).pluck(sql(c)).map(&:to_f)
      { q1: q1, median: med, q3: q3, whisker_low: wl, whisker_high: wh, outliers: outliers, min: mn, max: mx }
    end

    # Linear-interpolated quantiles (the definition Data.percentile and percentile_cont share).
    def quantiles(rel, c, probs, n = nil)
      if adapter(rel).include?("postgres")
        list = probs.map { |p| num(p) }.join(",")
        return rel.pick(sql("percentile_cont(ARRAY[#{list}]) WITHIN GROUP (ORDER BY #{c})")).map(&:to_f)
      end

      n ||= rel.count
      ordered = rel.reorder(sql(c))
      probs.map do |p|
        rank = p * (n - 1)
        lo = rank.floor
        hi = rank.ceil
        a = ordered.offset(lo).limit(1).pluck(sql(c)).first.to_f
        next a if lo == hi

        b = ordered.offset(hi).limit(1).pluck(sql(c)).first.to_f
        a + (b - a) * (rank - lo)
      end
    end
  end
end
