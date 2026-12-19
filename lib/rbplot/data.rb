# frozen_string_literal: true

require_relative "errors"
require_relative "scale"

module Rbplot
  # Normalizes Ruby & Rails data inputs — Arrays, Hashes, ActiveRecord::Relation,
  # Enumerable of records/Hashes, Polars/Rover/Daru DataFrames, Numo::NArray, Matrix —
  # into clean plot-ready structures with zero runtime dependencies.
  #
  # Also provides pure-Ruby LTTB downsampling (100k+ points in milliseconds) and
  # Fritsch-Carlson monotone cubic spline interpolation (overshoot-free smooth curves).
  module Data
    module_function

    # Converts a 1D input (Array, Range, Enumerable, Numo::NArray, Polars::Series) to a Ruby Array.
    # [min, max] over the finite numeric values of `values` (NaN, Infinity, nil skipped),
    # or [nil, nil] when there are none. Safe replacement for Array#minmax on user data.
    def finite_minmax(values)
      if Native.enabled? && (fast = Native.finite_minmax(values))
        return fast
      end

      # Fast path: a finite Float sum means every element is a finite number, so the
      # C-level minmax gives the same answer as the loop below (first of equal values).
      if values.is_a?(Array) && values.length > 32 && all_finite?(values)
        return values.minmax
      end

      lo = nil
      hi = nil
      values.each do |v|
        next unless v.is_a?(Numeric) && v.finite?

        lo = v if lo.nil? || v < lo
        hi = v if hi.nil? || v > hi
      end
      [lo, hi]
    end

    # { xmin:, xmax:, ymin:, ymax: } over the finite values of two columns, or nil.
    def xy_bounds(xs, ys)
      xmin, xmax = finite_minmax(xs)
      return nil if xmin.nil?

      ymin, ymax = finite_minmax(ys)
      return nil if ymin.nil?

      { xmin: xmin, xmax: xmax, ymin: ymin, ymax: ymax }
    end

    # Describe.series_stats for equal-length columns of finite numbers (the big-data case): the
    # same numbers from the same expressions, without the index arrays and block calls
    # of the general version. Returns nil for anything else.
    def dense_xy_summary(xs, ys, median: true)
      return nil unless xs.is_a?(Array) && ys.is_a?(Array) && xs.length == ys.length && xs.length >= 64

      sum_x = finite_sum(xs) or return nil
      sum_y = finite_sum(ys) or return nil
      n = ys.length
      mean = sum_y / n.to_f
      dev2 = ys.sum { |v| (v - mean)**2 }
      var = dev2 / n.to_f
      std = Math.sqrt(var)
      mx = sum_x / n.to_f
      x_min, x_max = xs.minmax
      if median
        sorted = ys.sort
        lo = sorted.first
        hi = sorted.last
        mid = n / 2
        med = n.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
        outliers = n < 5 || std < 1e-9 ? 0 : sorted_outliers(sorted, mean, std)
      else
        lo, hi = ys.minmax
        outliers = n < 5 || std < 1e-9 ? 0 : ys.count { |v| ((v - mean).abs / std) > 2.5 }
      end
      i = -1
      {
        count: n, first_index: 0, last_index: n - 1, peak_index: ys.index(hi), trough_index: ys.index(lo),
        x_min: x_min, x_max: x_max, min: lo, max: hi, median: med,
        mean: mean, var: var, mx: mx, my: mean,
        sxx: xs.sum { |x| (x - mx)**2 }, syy: dev2,
        sxy: xs.sum { |x| (x - mx) * (ys[i += 1] - mean) },
        outliers: outliers
      }
    end

    # Sum of a column when every value is a finite number, else nil.
    def finite_sum(values)
      sum = values.sum
      sum.is_a?(Numeric) && !sum.is_a?(Complex) && sum.finite? ? sum : nil
    rescue TypeError, NoMethodError, ArgumentError
      nil
    end

    # Number of values with |v - mean| / std > 2.5 in a sorted column, by binary search
    # on each side of the mean (the test is monotone there).
    def sorted_outliers(sorted, mean, std)
      far = ->(v) { ((v - mean).abs / std) > 2.5 }
      low = sorted.bsearch_index { |v| !(v < mean && far.call(v)) } || sorted.length
      high = sorted.bsearch_index { |v| v >= mean && far.call(v) } || sorted.length
      low + (sorted.length - high)
    end

    # True when every element of the Array is a Float.
    def float_column?(values)
      return Native.all_float?(values) if Native.enabled? && Native.respond_to?(:all_float?)

      values.all?(Float)
    end

    # True when every element is a finite Integer or Float, checked at C speed: the
    # Float sum of the values is finite only if no element is NaN, Infinite or
    # non-numeric (a non-numeric element raises, an overflow just takes the slow path).
    def all_finite?(values)
      sum = values.sum(0.0)
      sum.is_a?(Float) && sum.finite?
    rescue TypeError, NoMethodError, ArgumentError
      false
    end

    # Converts a 2D input (nested Arrays, Numo::NArray, Matrix, DataFrame-like rows)
    # into an Array of Float Arrays.
    def to_matrix(obj)
      rows = obj.is_a?(Array) ? obj : (obj.respond_to?(:to_a) ? obj.to_a : obj)
      raise InvalidDataError, "Expected a 2D array, got #{obj.class}" unless rows.is_a?(Array)

      rows.map { |row| to_array(row).map(&:to_f) }
    end

    # Plain Ruby Arrays (nested for 2D) from Numo::NArray / Matrix-like inputs; other objects unchanged.
    def plain(obj)
      return obj if obj.nil? || obj.is_a?(Array) || obj.is_a?(Hash) || obj.is_a?(String)

      obj.respond_to?(:to_a) ? obj.to_a : obj
    end

    def to_array(obj)
      return [] if obj.nil?
      return obj if obj.is_a?(Array)
      return obj.to_a if obj.respond_to?(:to_a)

      raise InvalidDataError, "Expected Array or Enumerable, got #{obj.class}"
    end

    # Detects whether an object looks like a tabular source (ActiveRecord::Relation,
    # DataFrame, or Array of Hashes/records) suitable for `x: :col, y: :col` extraction.
    def tabular?(obj)
      return false if obj.nil? || obj.is_a?(Numeric) || obj.is_a?(String) || obj.is_a?(Symbol)
      return true if sql_result_like?(obj)
      return true if dataframe_like?(obj)
      return true if activerecord_relation_like?(obj)
      return true if obj.is_a?(Hash) && !obj.empty? && obj.values.all? { |v| v.is_a?(Array) || v.respond_to?(:to_a) }

      obj.is_a?(Array) && !obj.empty? && (obj.first.is_a?(Hash) || record_like?(obj.first))
    end

    # Extracts named columns `{ col => Array }` from any tidy tabular Ruby/Rails source.
    # Supports ActiveRecord::Relation (`#pluck`), ActiveRecord::Result, DuckDB::Result,
    # Polars/Rover/Daru DataFrames, columnar Hashes, and Arrays of Hashes/Structs.
    def extract_columns(source, *cols)
      requested = cols.compact
      raise InvalidDataError, "At least one column name is required" if requested.empty?

      # Polars frames also answer #rows: read their columns directly (no row Arrays).
      if sql_result_like?(source) && !columnar_frame?(source)
        return extract_sql_result_columns(source, requested)
      end

      if activerecord_relation_like?(source) && requested.all? { |c| c.is_a?(Symbol) || c.is_a?(String) }
        plucked = source.pluck(*requested)
        if requested.length == 1
          return { requested.first => plucked }
        end

        return requested.each_with_index.each_with_object({}) do |(col, idx), out|
          out[col] = plucked.map { |row| row[idx] }
        end
      end

      if dataframe_like?(source)
        return requested.each_with_object({}) do |col, out|
          out[col] = to_array(fetch_df_column(source, col))
        end
      end

      if source.is_a?(Hash)
        return requested.each_with_object({}) do |col, out|
          val = source.key?(col) ? source[col] : (source[col.to_s] || source[col.to_sym])
          raise InvalidDataError, "Column #{col.inspect} not found in Hash" if val.nil?

          out[col] = to_array(val)
        end
      end

      rows = to_array(source)
      requested.each_with_object({}) do |col, out|
        out[col] = rows.map { |row| fetch_row_value(row, col) }
      end
    end

    # Groups tabular rows by `hue:` preserving first-seen category order.
    # Returns `{ group_label => { x: [...], y: [...], size: [...] | nil } }`.
    def group_by_hue(source, x:, y:, hue:, size: nil)
      cols = extract_columns(source, x, y, hue, size)
      xs = cols[x]
      ys = cols[y]
      hues = cols[hue]
      sizes = size ? cols[size] : nil

      groups = {}
      hues.each_with_index do |hv, i|
        key = hv.nil? ? "nil" : hv.to_s
        bucket = (groups[key] ||= { x: [], y: [], size: sizes ? [] : nil })
        bucket[:x] << xs[i]
        bucket[:y] << ys[i]
        bucket[:size] << sizes[i] if sizes
      end
      groups
    end

    # Normalizes `(x, y)` inputs where users may pass:
    #   - `(x_array, y_array)`
    #   - `(y_array)` -> auto-generates `x = [0, 1, ..., n-1]`
    #   - `({ label_or_date => value })` -> splits into keys and values
    #   - `(tabular_source, x: :col_x, y: :col_y)` -> extracts columns via Data.extract_columns
    # Returns `{ x: [...], y: [...], categories: [...] | nil, temporal: Boolean }`.
    def normalize_xy(x_or_y, y = nil, x_col: nil, y_col: nil)
      if x_col && y_col
        cols = extract_columns(x_or_y, x_col, y_col)
        xs = cols[x_col]
        ys = cols[y_col]
      elsif y.nil? && x_or_y.is_a?(Hash)
        xs = x_or_y.keys
        ys = x_or_y.values
      elsif y.nil?
        ys = to_array(x_or_y)
        xs = (0...ys.length).to_a
      else
        xs = to_array(x_or_y)
        ys = to_array(y)
      end

      if xs.length != ys.length
        raise InvalidDataError, "x and y lengths must match (got #{xs.length} vs #{ys.length})"
      end

      return { x: [], y: [], categories: nil, temporal: false } if xs.empty?

      units = {}
      if (u = unit_of(ys))
        units[:y_unit] = u
        units[:y_raw] = ys
        ys = convert_units(ys, u)
      end
      if (u = unit_of(xs))
        units[:x_unit] = u
        units[:x_raw] = xs
        xs = convert_units(xs, u)
      end
      # All-Float columns (the usual case for big data, Numo and Polars included) are
      # shared copy-on-write instead of being rebuilt element by element.
      numeric_y = float_column?(ys) ? ys.dup : ys.map { |v| v.nil? ? Float::NAN : v.to_f }

      if float_column?(xs)
        { x: xs.dup, y: numeric_y, categories: nil, temporal: false }
      elsif xs.all? { |v| Scale::DateTime.temporal?(v) }
        {
          x: xs.map { |v| Scale::DateTime.to_epoch(v) },
          y: numeric_y,
          categories: nil,
          temporal: true,
          raw_x: xs.first(1)
        }
      elsif xs.any? { |v| v.is_a?(String) || v.is_a?(Symbol) }
        {
          x: (0...xs.length).map(&:to_f),
          y: numeric_y,
          categories: xs.map(&:to_s),
          temporal: false
        }
      else
        {
          x: xs.map(&:to_f),
          y: numeric_y,
          categories: nil,
          temporal: false
        }
      end.merge(units)
    end

    # Unit of the first quantity in values (ruby-units Unit or Unitwise::Measurement), or nil.
    def unit_of(values)
      v = values.find { |x| !x.nil? }
      if v.respond_to?(:scalar) && v.respond_to?(:units) && v.respond_to?(:convert_to)
        v.units.to_s
      elsif v.respond_to?(:value) && v.respond_to?(:unit) && v.respond_to?(:convert_to)
        v.unit.to_s
      end
    end

    # Plain floats in `unit` (nil stays nil).
    def convert_units(values, unit)
      values.map do |v|
        next nil if v.nil?

        q = v.convert_to(unit)
        # ruby-units: #scalar in the unit; Unitwise: #value (its #scalar is in base units).
        (q.respond_to?(:units) ? q.scalar : q.value).to_f
      end
    end

    # Normalizes bar-like `(x_or_values, values = nil)` inputs, including tidy `x:, y:` tables.
    def normalize_categorical(x_or_values, values = nil, x_col: nil, y_col: nil)
      if x_col && y_col
        cols = extract_columns(x_or_values, x_col, y_col)
        return normalize_categorical(cols[x_col], cols[y_col])
      end

      if values.nil? && x_or_values.is_a?(Hash)
        labels = x_or_values.keys.map(&:to_s)
        vals = x_or_values.values.map { |v| bar_value(v) }
        { positions: (0...vals.length).map(&:to_f), values: vals, labels: labels }
      elsif values.nil?
        vals = to_array(x_or_values).map { |v| bar_value(v) }
        { positions: (0...vals.length).map(&:to_f), values: vals, labels: nil }
      else
        xs = to_array(x_or_values)
        vals = to_array(values).map { |v| bar_value(v) }
        if xs.length != vals.length
          raise InvalidDataError, "labels/x and values lengths must match (#{xs.length} vs #{vals.length})"
        end

        if xs.any? { |v| v.is_a?(String) || v.is_a?(Symbol) }
          { positions: (0...vals.length).map(&:to_f), values: vals, labels: xs.map(&:to_s) }
        elsif !xs.empty? && xs.all? { |v| Scale::DateTime.temporal?(v) }
          # Bars over dates sit on a date axis (monthly revenue, daily orders).
          { positions: xs.map { |v| Scale::DateTime.to_epoch(v) }, values: vals, labels: nil, temporal: true, raw_x: xs }
        else
          { positions: xs.map(&:to_f), values: vals, labels: nil }
        end
      end
    end

    # A missing bar value stays missing (NaN, not drawn) instead of becoming a zero-height bar.
    def bar_value(v)
      v.nil? ? Float::NAN : v.to_f
    end

    # M4 aggregation (Jugel et al., 2014): per bucket keep the first, last, minimum and
    # maximum points, in x order. Exact min/max envelope at pixel resolution, so spikes
    # are never lost; best for noisy telemetry. Assumes xs is sorted.
    def downsample_minmax(xs, ys, buckets: 1000)
      n = xs.length
      return [xs, ys] if n <= buckets * 4
      if Native.enabled? && (fast = Native.minmax(xs, ys, buckets.to_i))
        return fast
      end

      fast = minmax_buckets_fast(xs, ys, n, buckets)
      return fast if fast

      size = n.to_f / buckets
      out_x = []
      out_y = []
      buckets.times do |b|
        lo = (b * size).floor
        hi = [((b + 1) * size).floor, n].min - 1
        next if hi < lo

        idxs = [lo, hi]
        min_i = lo
        max_i = lo
        (lo..hi).each do |i|
          y = ys[i]
          next unless y.is_a?(Numeric) && y.finite?

          min_i = i if !ys[min_i].finite? || y < ys[min_i]
          max_i = i if !ys[max_i].finite? || y > ys[max_i]
        end
        (idxs + [min_i, max_i]).uniq.sort.each do |i|
          out_x << xs[i]
          out_y << ys[i]
        end
      end
      [out_x, out_y]
    end

    # The M4 loop above for Float/Integer y without per-bucket Arrays: same buckets, same
    # tie-breaking (first minimum / maximum wins, non-finite values skipped), same output.
    # Returns nil when ys holds anything else, and the generic loop runs instead.
    def minmax_buckets_fast(xs, ys, n, buckets)
      return nil unless ys.is_a?(Array) && xs.is_a?(Array)

      size = n.to_f / buckets
      out_x = []
      out_y = []
      inf = Float::INFINITY
      b = 0
      while b < buckets
        lo = (b * size).floor
        hi = ((b + 1) * size).floor
        hi = n if hi > n
        hi -= 1
        if hi >= lo
          first = ys[lo]
          finite = first > -inf && first < inf
          min_i = max_i = lo
          min_v = finite ? first : inf
          max_v = finite ? first : -inf
          found = finite
          i = lo + 1
          while i <= hi
            y = ys[i]
            if y > -inf && y < inf
              if !found
                min_i = max_i = i
                min_v = max_v = y
                found = true
              elsif y < min_v
                min_i = i
                min_v = y
              elsif y > max_v
                max_i = i
                max_v = y
              end
            end
            i += 1
          end
          a = lo
          c = min_i < max_i ? min_i : max_i
          d = min_i < max_i ? max_i : min_i
          [a, c, d, hi].each_with_index do |idx, k|
            next if k.positive? && idx == [a, c, d, hi][k - 1]

            out_x << xs[idx]
            out_y << ys[idx]
          end
        end
        b += 1
      end
      [out_x, out_y]
    rescue NoMethodError, ArgumentError, TypeError
      nil
    end

    # Steinarsson's Largest-Triangle-Three-Buckets (LTTB) downsampling algorithm.
    # Preserves visual peaks, valleys, and endpoints while reducing 100k+ points to `threshold`.
    #
    # The global minimum and maximum (first of equal finite y values) are always kept: each
    # replaces the point LTTB chose in its bucket, or is added in index order when that
    # point is the other extreme, so the output has at most threshold + 1 points and a
    # spike can never vanish from a downsampled line.
    def downsample_lttb(xs, ys, threshold: 1000)
      n = xs.length
      limit = [threshold.to_i, 3].max
      return [xs, ys] if n <= limit
      if Native.enabled? && (fast = Native.lttb(xs, ys, limit))
        return fast
      end

      gmin, gmax = finite_extrema_indices(ys, n)
      chosen = Array.new(limit)
      chosen[0] = 0
      chosen[limit - 1] = n - 1
      bmin = bmax = nil

      bucket_size = (n - 2).to_f / (limit - 2)
      prev_idx = 0

      (0...(limit - 2)).each do |i|
        # Next bucket average point (C)
        next_start = ((i + 1) * bucket_size).floor + 1
        next_end = [((i + 2) * bucket_size).floor + 1, n].min
        avg_x = 0.0
        avg_y = 0.0
        count = 0
        idx = next_start
        while idx < next_end
          xv = xs[idx]
          yv = ys[idx]
          if xv.finite? && yv.finite?
            avg_x += xv
            avg_y += yv
            count += 1
          end
          idx += 1
        end
        if count > 0
          avg_x /= count
          avg_y /= count
        else
          avg_x = xs[next_start] || 0.0
          avg_y = ys[next_start] || 0.0
        end

        # Current bucket range
        cur_start = (i * bucket_size).floor + 1
        cur_end = [((i + 1) * bucket_size).floor + 1, n - 1].min
        bmin = i if gmin && gmin >= cur_start && gmin < cur_end
        bmax = i if gmax && gmax >= cur_start && gmax < cur_end
        ax = xs[prev_idx]
        ay = ys[prev_idx]

        max_area = -1.0
        best_idx = cur_start
        j = cur_start
        while j < cur_end
          bx = xs[j]
          by = ys[j]
          if bx.finite? && by.finite?
            area = ((ax - avg_x) * (by - ay) - (ax - bx) * (avg_y - ay)).abs
            if area > max_area
              max_area = area
              best_idx = j
            end
          end
          j += 1
        end

        chosen[i + 1] = best_idx
        prev_idx = best_idx
      end

      keep_extremum!(chosen, gmin, bmin, gmax)
      keep_extremum!(chosen, gmax, bmax, gmin)
      chosen.sort! if chosen.length > limit
      [chosen.map { |k| xs[k] }, chosen.map { |k| ys[k] }]
    end

    # Indices of the first minimum and first maximum finite y (nil, nil when none).
    def finite_extrema_indices(ys, n)
      lo = hi = nil
      i = 0
      while i < n
        y = ys[i]
        if y.is_a?(Numeric) && y.finite?
          lo = i if lo.nil? || y < ys[lo]
          hi = i if hi.nil? || y > ys[hi]
        end
        i += 1
      end
      [lo, hi]
    end

    # Puts extreme index `e` (found in LTTB bucket `bucket`) into `chosen`: it takes the
    # place of the bucket's pick unless that pick is the other extreme, then it is appended.
    def keep_extremum!(chosen, e, bucket, other)
      return if e.nil? || chosen.include?(e)
      return if bucket.nil? # index 0 or n - 1: always kept

      slot = bucket + 1
      if chosen[slot] == other
        chosen << e
      else
        chosen[slot] = e
      end
    end

    # Fritsch-Carlson monotone cubic Hermite spline interpolation.
    # Produces smooth editorial curves without synthetic overshoot or negative dips.
    def monotone_spline(points, samples_per_segment: 8)
      n = points.length
      return points if n < 3

      xs = points.map(&:first)
      ys = points.map(&:last)
      return points unless (xs + ys).all? { |v| v.is_a?(Numeric) && v.finite? }
      # Require strictly increasing x for monotone Hermite; otherwise fall back cleanly
      return points unless xs.each_cons(2).all? { |a, b| b > a + 1e-12 }

      h = Array.new(n - 1) { |i| xs[i + 1] - xs[i] }
      delta = Array.new(n - 1) { |i| (ys[i + 1] - ys[i]) / h[i] }

      m = Array.new(n, 0.0)
      m[0] = delta[0]
      m[n - 1] = delta[n - 2]
      (1...(n - 1)).each do |i|
        if delta[i - 1] * delta[i] <= 0.0
          m[i] = 0.0
        else
          w1 = 2.0 * h[i] + h[i - 1]
          w2 = h[i] + 2.0 * h[i - 1]
          m[i] = (w1 + w2) / (w1 / delta[i - 1] + w2 / delta[i])
        end
      end

      # Clamp tangents to prevent overshoot on steep transitions
      (0...(n - 1)).each do |i|
        if delta[i].abs < 1e-12
          m[i] = 0.0
          m[i + 1] = 0.0
        else
          a = m[i] / delta[i]
          b = m[i + 1] / delta[i]
          r = Math.hypot(a, b)
          if r > 3.0
            tau = 3.0 / r
            m[i] = tau * a * delta[i]
            m[i + 1] = tau * b * delta[i]
          end
        end
      end

      steps = [samples_per_segment.to_i, 2].max
      out = []
      (0...(n - 1)).each do |i|
        hi = h[i]
        steps.times do |s|
          t = s.to_f / steps
          t2 = t * t
          t3 = t2 * t
          h00 = 2.0 * t3 - 3.0 * t2 + 1.0
          h10 = t3 - 2.0 * t2 + t
          h01 = -2.0 * t3 + 3.0 * t2
          h11 = t3 - t2
          px = xs[i] + t * hi
          py = h00 * ys[i] + h10 * hi * m[i] + h01 * ys[i + 1] + h11 * hi * m[i + 1]
          out << [px, py]
        end
      end
      out << points.last
      out
    end

    # Computes basic 5-number summary + outliers for box plots.
    def boxplot_stats(values, whis: 1.5)
      arr = to_array(values).compact.map(&:to_f).select(&:finite?).sort
      raise InvalidDataError, "Boxplot requires at least one finite value" if arr.empty?

      q1 = percentile(arr, 25.0)
      med = percentile(arr, 50.0)
      q3 = percentile(arr, 75.0)
      iqr = q3 - q1
      low_fence = q1 - whis * iqr
      high_fence = q3 + whis * iqr

      inliers = arr.select { |v| v >= low_fence && v <= high_fence }
      whisker_low = inliers.first || arr.first
      whisker_high = inliers.last || arr.last
      outliers = arr.reject { |v| v >= low_fence && v <= high_fence }

      {
        q1: q1,
        median: med,
        q3: q3,
        whisker_low: whisker_low,
        whisker_high: whisker_high,
        outliers: outliers,
        min: arr.first,
        max: arr.last
      }
    end

    def percentile(sorted, p)
      return sorted.first if sorted.length == 1

      rank = (p / 100.0) * (sorted.length - 1)
      lo = rank.floor
      hi = rank.ceil
      return sorted[lo] if lo == hi

      sorted[lo] + (sorted[hi] - sorted[lo]) * (rank - lo)
    end

    WEEKDAY_ORDER = {
      "mon" => 0, "monday" => 0, "tue" => 1, "tues" => 1, "tuesday" => 1,
      "wed" => 2, "wednesday" => 2, "thu" => 3, "thur" => 3, "thurs" => 3, "thursday" => 3,
      "fri" => 4, "friday" => 4, "sat" => 5, "saturday" => 5, "sun" => 6, "sunday" => 6
    }.freeze

    MONTH_ORDER = {
      "jan" => 0, "january" => 0, "feb" => 1, "february" => 1, "mar" => 2, "march" => 2,
      "apr" => 3, "april" => 3, "may" => 4, "jun" => 5, "june" => 5,
      "jul" => 6, "july" => 6, "aug" => 7, "august" => 7, "sep" => 8, "sept" => 8, "september" => 8,
      "oct" => 9, "october" => 9, "nov" => 10, "november" => 10, "dec" => 11, "december" => 11
    }.freeze

    ORDINAL_SCALES = [
      WEEKDAY_ORDER,
      MONTH_ORDER,
      { "q1" => 0, "q2" => 1, "q3" => 2, "q4" => 3 },
      { "xs" => 0, "s" => 1, "m" => 2, "l" => 3, "xl" => 4, "xxl" => 5, "2xl" => 5 },
      { "low" => 0, "med" => 1, "medium" => 1, "high" => 2, "critical" => 3, "urgent" => 3 }
    ].freeze

    # Sorts categorical labels using semantic calendar/ordinal ordering when detected
    # (Mon..Sun, Jan..Dec, Q1..Q4, Low..Critical, XS..XXL, or natural numeric suffixes),
    # preventing Vega-Lite's classic alphabetical "Fri, Mon, Sat..." failure mode (arXiv:2610.01873).
    def natural_sort_categories(labels)
      strs = labels.map(&:to_s)
      return strs if strs.length <= 1

      lowers = strs.map { |s| s.strip.downcase }
      ORDINAL_SCALES.each do |scale_map|
        if lowers.all? { |s| scale_map.key?(s) }
          return strs.sort_by { |s| scale_map[s.strip.downcase] }
        end
      end

      # Quarter + Year (e.g. "Q1 2025", "2026-Q2")
      if lowers.all? { |s| /\A(?:q([1-4])\s*(\d{2,4})|(\d{2,4})[-\s]?q([1-4]))\z/.match?(s) }
        return strs.sort_by do |s|
          m = /\A(?:q([1-4])\s*(\d{2,4})|(\d{2,4})[-\s]?q([1-4]))\z/i.match(s.strip)
          q = (m[1] || m[4]).to_i
          yr = (m[2] || m[3]).to_i
          yr += 2000 if yr < 100
          [yr, q]
        end
      end

      # Preserve insertion order for general arbitrary category labels unless natural numeric tokens match
      if strs.all? { |s| /\d/.match?(s) }
        return strs.sort_by do |s|
          s.scan(/\d+|\D+/).map { |tok| /\A\d+\z/.match?(tok) ? [0, tok.to_i] : [1, tok.downcase] }
        end
      end

      strs
    end

    # Normalizes any tabular source (Array<Hash>, columnar Hash, DuckDB::Result, ActiveRecord::Result,
    # ActiveRecord::Relation, Polars/Rover DataFrame) into an Array of symbol-keyed Hashes.
    def to_rows(source)
      return [] if source.nil?

      if sql_result_like?(source)
        cols = sql_result_columns(source).map(&:to_sym)
        return sql_result_rows(source).map do |r|
          r.is_a?(Hash) ? r.transform_keys(&:to_sym) : cols.zip(r).to_h
        end
      end

      if source.is_a?(Array) && !source.empty? && source.first.is_a?(Hash)
        return source.map { |r| r.transform_keys(&:to_sym) }
      end

      if source.is_a?(Hash) && source.values.all? { |v| v.is_a?(Array) }
        keys = source.keys.map(&:to_sym)
        len = source.values.map(&:length).min || 0
        return (0...len).map { |i| keys.each_with_object({}) { |k, h| h[k] = source[k] ? source[k][i] : source[k.to_s][i] } }
      end

      if dataframe_like?(source)
        keys = (source.respond_to?(:columns) ? source.columns : source.vectors.to_a).map(&:to_sym)
        cols = keys.each_with_object({}) { |k, h| h[k] = to_array(fetch_df_column(source, k)) }
        len = cols.values.map(&:length).min || 0
        return (0...len).map { |i| keys.each_with_object({}) { |k, h| h[k] = cols[k][i] } }
      end

      if activerecord_relation_like?(source) && source.respond_to?(:column_names)
        keys = source.column_names.map(&:to_sym)
        return source.pluck(*keys).map { |row| keys.zip(row).to_h }
      end

      []
    end

    # Duck-types DuckDB::Result (`.columns` + `.each`), ActiveRecord::Result (`.columns` + `.rows`),
    # and SQLite3/PG result sets without requiring any external database gems.
    def sql_result_like?(obj)
      return false if obj.is_a?(Hash) || obj.is_a?(Array)

      (obj.respond_to?(:columns) && obj.respond_to?(:rows)) ||
        (obj.respond_to?(:columns) && obj.respond_to?(:each) && !obj.respond_to?(:[])) ||
        (obj.class.name.to_s.include?("DuckDB::Result") && obj.respond_to?(:columns))
    end

    def sql_result_columns(res)
      res.columns.map { |c| c.respond_to?(:name) ? c.name.to_s : c.to_s }
    end

    def sql_result_rows(res)
      if res.respond_to?(:rows)
        res.rows
      elsif res.respond_to?(:to_a)
        res.to_a
      else
        arr = []
        res.each { |r| arr << r }
        arr
      end
    end

    def extract_sql_result_columns(res, requested)
      col_names = sql_result_columns(res)
      raw_rows = sql_result_rows(res)
      requested.each_with_object({}) do |col, out|
        idx = col_names.index(col.to_s)
        raise InvalidDataError, "Column #{col.inspect} not found in SQL result (#{col_names.join(', ')})" unless idx

        out[col] = raw_rows.map { |r| r.is_a?(Hash) ? (r[col.to_s] || r[col.to_sym]) : r[idx] }
      end
    end

    # Frames that store columns (Polars::DataFrame): column access is cheap, rows are not.
    def columnar_frame?(obj)
      obj.respond_to?(:get_column) && obj.respond_to?(:columns)
    end

    def activerecord_relation_like?(obj)
      obj.respond_to?(:pluck) && !obj.is_a?(Array) && !obj.is_a?(Hash)
    end

    def dataframe_like?(obj)
      return false if obj.is_a?(Hash) || obj.is_a?(Array)

      (obj.respond_to?(:columns) || obj.respond_to?(:vectors)) && obj.respond_to?(:[])
    end

    def record_like?(obj)
      !obj.nil? && !obj.is_a?(Numeric) && !obj.is_a?(String) && !obj.is_a?(Symbol) && !obj.is_a?(Array) && !Scale::DateTime.temporal?(obj)
    end

    def fetch_df_column(df, col)
      return df[col.to_s] if df.respond_to?(:columns) && df.columns.include?(col.to_s)
      return df[col.to_sym] if df.respond_to?(:columns) && df.columns.include?(col.to_sym)

      df[col]
    rescue StandardError
      df[col.to_s]
    end

    def fetch_row_value(row, col)
      if row.is_a?(Hash)
        return row[col] if row.key?(col)
        return row[col.to_sym] if row.key?(col.to_sym)
        return row[col.to_s] if row.key?(col.to_s)

        raise InvalidDataError, "Column #{col.inspect} missing from row hash"
      elsif row.respond_to?(col)
        row.public_send(col)
      elsif row.respond_to?(:[])
        row[col]
      else
        raise InvalidDataError, "Cannot extract column #{col.inspect} from #{row.class}"
      end
    end
  end
end
