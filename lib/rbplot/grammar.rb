# frozen_string_literal: true

require_relative "artist/figure"
require_relative "data"
require_relative "facet"

module Rbplot
  # Explicit Channel-Based Grammar of Graphics (`Rbplot.grammar(data).mark(:bar).encode(...)`).
  # Directly addresses the #1 LLM visualization failure mode documented in arXiv:2610.01873
  # (Encoding Mismatch) by separating Data, Mark, Channels (`x`, `y`, `color`, `size`, `label`, `facet`),
  # Aggregation (`sum`, `mean`, `median`, `count`, `min`, `max`), and Semantic Calendar/Natural Sorting.
  class Grammar
    SUPPORTED_MARKS = %i[line area bar barh scatter hist kde boxplot violin regplot pie].freeze
    SUPPORTED_AGGS = %i[sum mean median count min max].freeze

    def initialize(data, title: nil, subtitle: nil, caption: nil, theme: nil, width: 760, height: 440)
      @data = data
      @title = title
      @subtitle = subtitle
      @caption = caption
      @theme = theme
      @width = width
      @height = height
      @mark = :line
      @channels = {}
      @mark_opts = {}
    end

    def mark(type, **opts)
      sym = type.to_sym
      unless SUPPORTED_MARKS.include?(sym)
        raise InvalidStyleError, "Unknown Grammar mark #{type.inspect}. Supported: #{SUPPORTED_MARKS.join(', ')}"
      end

      @mark = sym
      @mark_opts = opts
      self
    end

    # Maps data columns to explicit visual encoding channels:
    #   x:, y:, color:, size:, label:, facet:, sort: (:calendar | :natural | :ascending | :descending | :none),
    #   aggregate: (:sum | :mean | :median | :count | :min | :max), xformatter:, yformatter:, direct_labels:
    def encode(**channels)
      @channels.merge!(channels)
      self
    end

    def title(text)
      @title = text.to_s
      self
    end

    def subtitle(text)
      @subtitle = text.to_s
      self
    end

    def caption(text)
      @caption = text.to_s
      self
    end

    def theme(name)
      @theme = name
      self
    end

    # Compiles the declarative Grammar specification into a full `Rbplot::Figure`.
    def to_figure
      return sql_figure if sql_distribution?

      rows = pushdown_rows || Data.to_rows(@data)
      raise InvalidDataError, "Grammar requires non-empty tabular data" if rows.empty?

      if @channels[:facet]
        return build_faceted(rows)
      end

      fig, ax = Figure.subplots(1, 1, width: @width, height: @height, theme: @theme, caption: @caption)
      ax.title = @title if @title
      ax.subtitle = @subtitle if @subtitle
      render_into_axes(ax, rows)
      fig
    end

    # The compiled chart as a Chart Spec v1 Hash (lossless; replay with Rbplot.from_spec).
    def to_spec
      to_figure.to_spec
    end

    def to_svg
      to_figure.to_svg
    end

    def to_interactive_html
      to_figure.to_interactive_html
    end

    def to_png(**opts)
      to_figure.to_png(**opts)
    end

    private

    def build_faceted(rows)
      facet_col = @channels[:facet]
      FacetGrid.build(
        rows,
        col: facet_col,
        col_wrap: (@channels[:col_wrap] || 3).to_i,
        theme: @theme,
        title: @title,
        subtitle: @subtitle,
        caption: @caption
      ) do |ax, subset, _key|
        render_into_axes(ax, subset)
      end
    end

    PUSHDOWN_MARKS = %i[bar barh line area pie].freeze
    PUSHDOWN_AGGS = { sum: :sum, mean: :average, count: :count, min: :minimum, max: :maximum }.freeze

    public

    # True when the chart's aggregation will run in the database.
    def pushdown?
      !pushdown_plan.nil? || sql_distribution?
    end

    private

    # Histograms and box plots of a relation are computed by Rbplot::SQL.
    def sql_distribution?
      %i[hist boxplot].include?(@mark) && !@channels[:facet] && SQL.relation?(@data)
    end

    def sql_figure
      fig, ax = Figure.subplots(1, 1, width: @width, height: @height, theme: @theme, caption: @caption)
      ax.title = @title if @title
      ax.subtitle = @subtitle if @subtitle
      if @mark == :hist
        ax.hist(@data, column: @channels[:x] || @channels[:y], **@mark_opts)
      else
        ax.boxplot(@data, column: @channels[:y], by: @channels[:x], **@mark_opts)
      end
      fig
    end

    # For an ActiveRecord relation with an aggregate encoding, runs the GROUP BY in SQL
    # and returns one row per group, so a billion-row table costs one query.
    def pushdown_rows
      plan = pushdown_plan
      return nil unless plan

      keys, agg, y_col = plan
      grouped = @data.group(*keys)
      result = agg == :count ? grouped.count : grouped.public_send(agg, y_col)
      @channels = @channels.merge(aggregate: :sum)
      result.map do |key, value|
        row = {}
        Array(key).each_with_index { |k, i| row[keys[i].to_sym] = k }
        row[(y_col || :count).to_sym] = value.to_f
        row
      end.tap { |rows| @channels[:y] ||= :count if y_col.nil? }
    end

    def pushdown_plan
      return nil if @channels[:facet] || !PUSHDOWN_MARKS.include?(@mark)
      return nil unless @data.respond_to?(:group) && @data.respond_to?(:pluck) && !@data.is_a?(Array) && !@data.is_a?(Hash)

      agg = @channels[:aggregate]&.to_sym
      return nil unless PUSHDOWN_AGGS.key?(agg)

      x_col = @channels[:x]
      color_col = @channels[:color] || @channels[:hue]
      return nil unless x_col

      keys = [x_col, (color_col if color_col && color_col.to_s != x_col.to_s)].compact.map(&:to_s)
      y_col = @channels[:y]&.to_s
      return nil if y_col.nil? && agg != :count

      [keys, PUSHDOWN_AGGS[agg], y_col]
    end

    def render_into_axes(ax, rows)
      x_col = @channels[:x]
      y_col = @channels[:y]
      color_col = @channels[:color] || @channels[:hue]
      size_col = @channels[:size]
      label_col = @channels[:label]
      sort_mode = (@channels[:sort] || :calendar).to_sym
      agg_mode = @channels[:aggregate]&.to_sym

      ax.xlabel = humanize(x_col) if x_col && ax.xlabel.nil?
      ax.ylabel = humanize(y_col) if y_col && ax.ylabel.nil?
      ax.xformatter = @channels[:xformatter].to_sym if @channels[:xformatter]
      ax.yformatter = @channels[:yformatter].to_sym if @channels[:yformatter]
      ax.direct_labels = true if @channels[:direct_labels]

      case @mark
      when :hist
        vals = rows.map { |r| fetch(r, x_col || y_col).to_f }
        ax.hist(vals, **@mark_opts)
      when :kde
        vals = rows.map { |r| fetch(r, x_col || y_col).to_f }
        ax.kde(vals, **@mark_opts)
      when :boxplot, :violin
        groups = group_values(rows, x_col || color_col, y_col, sort_mode)
        @mark == :violin ? ax.violinplot(groups, **@mark_opts) : ax.boxplot(groups, **@mark_opts)
      when :pie
        agg = aggregate_1d(rows, x_col || color_col, y_col, agg_mode || :sum, sort_mode)
        ax.pie(agg, **@mark_opts)
      when :bar, :barh
        render_bars(ax, rows, x_col, y_col, color_col, agg_mode || :sum, sort_mode)
      when :scatter
        render_scatter(ax, rows, x_col, y_col, color_col, size_col, label_col)
      when :regplot
        xs = rows.map { |r| fetch(r, x_col).to_f }
        ys = rows.map { |r| fetch(r, y_col).to_f }
        ax.regplot(xs, ys, show_r2: true, **@mark_opts)
      when :line, :area
        render_line_or_area(ax, rows, x_col, y_col, color_col, agg_mode, sort_mode)
      end
    end

    def render_bars(ax, rows, x_col, y_col, color_col, agg_mode, sort_mode)
      if color_col && color_col.to_s != x_col.to_s
        cats = ordered_categories(rows.map { |r| fetch(r, x_col).to_s }.uniq, sort_mode)
        hues = rows.map { |r| fetch(r, color_col).to_s }.uniq
        grouped = hues.each_with_object({}) do |h, out|
          out[h] = cats.map do |c|
            matched = rows.select { |r| fetch(r, x_col).to_s == c && fetch(r, color_col).to_s == h }
                          .map { |r| fetch(r, y_col).to_f }
            matched.empty? ? 0.0 : reduce_vals(matched, agg_mode)
          end
        end
        ax.grouped_bar(grouped, categories: cats, show_values: @mark_opts.fetch(:show_values, cats.length * hues.length <= 12))
      else
        agg = aggregate_1d(rows, x_col, y_col, agg_mode, sort_mode)
        if @mark == :barh
          ax.barh(agg, show_values: @mark_opts.fetch(:show_values, true), **@mark_opts.reject { |k, _| k == :show_values })
        else
          ax.bar(agg, show_values: @mark_opts.fetch(:show_values, true), **@mark_opts.reject { |k, _| k == :show_values })
        end
      end
    end

    def render_scatter(ax, rows, x_col, y_col, color_col, size_col, label_col)
      lbls = label_col ? rows.map { |r| fetch(r, label_col).to_s } : nil
      if color_col
        hues = rows.map { |r| fetch(r, color_col).to_s }.uniq
        hues.each do |h|
          sub = rows.select { |r| fetch(r, color_col).to_s == h }
          xs = sub.map { |r| fetch(r, x_col).to_f }
          ys = sub.map { |r| fetch(r, y_col).to_f }
          sz = size_col ? normalize_sizes(sub.map { |r| fetch(r, size_col).to_f }) : (@mark_opts[:s] || 5.2)
          pl = label_col ? sub.map { |r| fetch(r, label_col).to_s } : nil
          ax.scatter(xs, ys, s: sz, label: h, point_labels: pl, repel: !pl.nil?, **@mark_opts.reject { |k, _| k == :s })
        end
      else
        xs = rows.map { |r| fetch(r, x_col).to_f }
        ys = rows.map { |r| fetch(r, y_col).to_f }
        sz = size_col ? normalize_sizes(rows.map { |r| fetch(r, size_col).to_f }) : (@mark_opts[:s] || 5.2)
        ax.scatter(xs, ys, s: sz, point_labels: lbls, repel: !lbls.nil?, **@mark_opts.reject { |k, _| k == :s })
      end
    end

    def render_line_or_area(ax, rows, x_col, y_col, color_col, agg_mode, sort_mode)
      if color_col
        hues = rows.map { |r| fetch(r, color_col).to_s }.uniq
        hues.each do |h|
          sub = rows.select { |r| fetch(r, color_col).to_s == h }
          xs, ys = extract_ordered_xy(sub, x_col, y_col, agg_mode, sort_mode)
          if @mark == :area
            ax.area(xs, ys, label: h, **@mark_opts)
          else
            ax.plot(xs, ys, label: h, **@mark_opts)
          end
        end
      else
        xs, ys = extract_ordered_xy(rows, x_col, y_col, agg_mode, sort_mode)
        if @mark == :area
          ax.area(xs, ys, **@mark_opts)
        else
          ax.plot(xs, ys, **@mark_opts)
        end
      end
    end

    def extract_ordered_xy(rows, x_col, y_col, agg_mode, sort_mode)
      raw_xs = rows.map { |r| fetch(r, x_col) }
      if raw_xs.all? { |v| v.is_a?(String) || v.is_a?(Symbol) } && !raw_xs.all? { |v| Scale::DateTime.temporal?(v) }
        agg = aggregate_1d(rows, x_col, y_col, agg_mode || :mean, sort_mode)
        [agg.keys, agg.values]
      else
        pairs = rows.map { |r| [fetch(r, x_col), fetch(r, y_col).to_f] }
        pairs.sort_by! { |x, _| Scale::DateTime.temporal?(x) ? Scale::DateTime.to_epoch(x) : x.to_f } if sort_mode != :none
        [pairs.map(&:first), pairs.map(&:last)]
      end
    end

    def aggregate_1d(rows, key_col, val_col, agg_mode, sort_mode)
      buckets = Hash.new { |h, k| h[k] = [] }
      rows.each { |r| buckets[fetch(r, key_col).to_s] << (val_col ? fetch(r, val_col).to_f : 1.0) }
      reduced = buckets.transform_values { |vals| reduce_vals(vals, agg_mode) }

      keys = case sort_mode
             when :ascending then reduced.sort_by { |_, v| v }.map(&:first)
             when :descending then reduced.sort_by { |_, v| -v }.map(&:first)
             when :none then reduced.keys
             else ordered_categories(reduced.keys, sort_mode)
             end
      keys.each_with_object({}) { |k, h| h[k] = reduced[k] }
    end

    def group_values(rows, key_col, val_col, sort_mode)
      buckets = Hash.new { |h, k| h[k] = [] }
      rows.each { |r| buckets[fetch(r, key_col).to_s] << fetch(r, val_col).to_f }
      ordered_categories(buckets.keys, sort_mode).each_with_object({}) { |k, h| h[k] = buckets[k] }
    end

    def ordered_categories(keys, sort_mode)
      return keys if sort_mode == :none

      Data.natural_sort_categories(keys)
    end

    def reduce_vals(vals, agg)
      case agg
      when :sum then vals.sum
      when :mean then vals.sum / vals.length.to_f
      when :median
        s = vals.sort
        m = s.length / 2
        s.length.odd? ? s[m] : (s[m - 1] + s[m]) / 2.0
      when :count then vals.length.to_f
      when :min then vals.min
      when :max then vals.max
      else vals.sum
      end
    end

    def normalize_sizes(vals)
      lo, hi = vals.minmax
      return Array.new(vals.length, 5.5) if lo.nil? || (hi - lo).abs < 1e-12

      vals.map { |v| 4.0 + ((v - lo) / (hi - lo)) * 9.0 }
    end

    def fetch(row, col)
      return row[col] if row.key?(col)
      return row[col.to_sym] if row.key?(col.to_sym)

      row[col.to_s]
    end

    def humanize(col)
      col.to_s.tr("_", " ").split.map(&:capitalize).join(" ")
    end
  end
end
