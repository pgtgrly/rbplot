# frozen_string_literal: true

require_relative "artist/figure"
require_relative "data"

module Rbplot
  # Seaborn-grade Small Multiples / FacetGrid engine (`Rbplot.facet`).
  # Automatically partitions tabular data (Array<Hash>, columnar Hash, ActiveRecord::Relation,
  # Polars/Rover DataFrame) by `col:` and/or `row:` into a clean shared-axis GridSpec Figure.
  module FacetGrid
    module_function

    def build(data, col: nil, row: nil, col_wrap: 3, sharex: true, sharey: true,
              figsize: nil, theme: nil, title: nil, subtitle: nil, caption: nil,
              kind: nil, x: nil, y: nil, hue: nil, **plot_opts, &block)
      rows = normalize_rows(data)
      raise InvalidDataError, "Rbplot.facet requires tabular data (Array<Hash>, columnar Hash, or DataFrame)" if rows.empty?
      raise InvalidDataError, "Rbplot.facet requires at least one of `col:` or `row:`" unless col || row

      col_vals = col ? distinct_values(rows, col) : [nil]
      row_vals = row ? distinct_values(rows, row) : [nil]

      if col && row
        nrows = row_vals.length
        ncols = col_vals.length
        cells = row_vals.each_with_index.flat_map do |rv, r_idx|
          col_vals.each_with_index.map do |cv, c_idx|
            subset = rows.select { |rec| fetch_field(rec, row) == rv && fetch_field(rec, col) == cv }
            { r: r_idx, c: c_idx, key: { row => rv, col => cv }, label: "#{rv} · #{cv}", subset: subset }
          end
        end
      elsif col
        ncols = [col_vals.length, col_wrap.to_i].min.clamp(1, 8)
        nrows = (col_vals.length.to_f / ncols).ceil
        cells = col_vals.each_with_index.map do |cv, idx|
          subset = rows.select { |rec| fetch_field(rec, col) == cv }
          { r: idx / ncols, c: idx % ncols, key: cv, label: cv.to_s, subset: subset }
        end
      else
        nrows = row_vals.length
        ncols = 1
        cells = row_vals.each_with_index.map do |rv, idx|
          subset = rows.select { |rec| fetch_field(rec, row) == rv }
          { r: idx, c: 0, key: rv, label: rv.to_s, subset: subset }
        end
      end

      size = figsize || [[ncols * 3.4 + 0.8, 12.0].min, [nrows * 2.9 + 1.0, 10.0].min]
      fig = Figure.new(figsize: size, theme: theme, title: title, subtitle: subtitle, caption: caption)
      gs = fig.add_gridspec(nrows, ncols, wspace: 0.035, hspace: 0.07)
      grid = Array.new(nrows) { Array.new(ncols) }

      cells.each do |cell|
        ax = fig.add_subplot(gs[cell[:r], cell[:c]])
        ax.title = cell[:label]
        grid[cell[:r]][cell[:c]] = ax
        if block
          block.call(ax, cell[:subset], cell[:key])
        elsif kind
          dispatch_kind(ax, cell[:subset], kind: kind.to_sym, x: x, y: y, hue: hue, **plot_opts)
        end
      end

      # Share axes cleanly across populated panels
      populated = grid.map { |r| r.compact }.reject(&:empty?)
      if sharex
        # Hide a row's x tick labels only when every panel in it has a panel below, so all
        # panels in a row keep the same plot height and stay aligned.
        (0...(nrows - 1)).each do |r|
          next unless ncols.times.all? { |c| grid[r][c].nil? || grid[r + 1][c] }

          ncols.times { |c| grid[r][c].hide_xticklabels = true if grid[r][c] }
        end
        fig.instance_variable_get(:@sharex_groups) << populated.flatten
      end
      if sharey
        nrows.times do |r|
          (1...ncols).each { |c| grid[r][c].hide_yticklabels = true if grid[r][c] }
        end
        fig.instance_variable_get(:@sharey_groups) << populated.flatten
      end
      fig.instance_variable_set(:@share_config, { sharex: (sharex ? :all : false), sharey: (sharey ? :all : false) })

      fig
    end

    def dispatch_kind(ax, subset, kind:, x:, y:, hue:, **opts)
      return if subset.empty?

      case kind
      when :line
        ax.plot(subset, x: x, y: y, hue: hue, **opts)
        # One series per panel: the panel title names it, so no direct label is needed.
        if hue.nil? && !opts.key?(:label)
          ax.series.last.label = nil if ax.series.last.respond_to?(:label=)
          ax.direct_labels = false if ax.respond_to?(:direct_labels=)
        end
      when :area
        if hue
          distinct_values(subset, hue).each do |hv|
            grp = subset.select { |r| fetch_field(r, hue) == hv }
            ax.area(grp.map { |r| fetch_field(r, x) }, grp.map { |r| fetch_field(r, y).to_f }, label: hv.to_s, **opts)
          end
        else
          ax.area(subset.map { |r| fetch_field(r, x) }, subset.map { |r| fetch_field(r, y).to_f }, **opts)
        end
      when :scatter
        ax.scatter(subset, x: x, y: y, hue: hue, **opts)
      when :regplot
        ax.regplot(subset, x: x, y: y, **opts)
      when :bar
        xs = subset.map { |r| fetch_field(r, x) }
        ys = subset.map { |r| fetch_field(r, y).to_f }
        ax.bar(xs, ys, **opts)
      when :hist
        vals = subset.map { |r| fetch_field(r, x || y).to_f }
        ax.hist(vals, **opts)
      when :kde
        vals = subset.map { |r| fetch_field(r, x || y).to_f }
        ax.kde(vals, **opts)
      else
        raise InvalidStyleError, "Unsupported facet kind: #{kind.inspect}"
      end
    end

    def normalize_rows(data)
      if data.is_a?(Array) && data.first.is_a?(Hash)
        data
      elsif data.is_a?(Hash) && data.values.all? { |v| v.is_a?(Array) }
        keys = data.keys
        len = data.values.map(&:length).min || 0
        (0...len).map { |i| keys.each_with_object({}) { |k, h| h[k] = data[k][i] } }
      elsif data.respond_to?(:columns) && data.respond_to?(:[])
        keys = data.columns
        cols = keys.each_with_object({}) { |k, h| h[k] = Data.to_array(data[k]) }
        len = cols.values.map(&:length).min || 0
        (0...len).map { |i| keys.each_with_object({}) { |k, h| h[k] = cols[k][i] } }
      else
        []
      end
    end

    def distinct_values(rows, field)
      rows.map { |r| fetch_field(r, field) }.compact.uniq
    end

    def fetch_field(rec, field)
      return rec[field] if rec.key?(field)
      return rec[field.to_sym] if rec.key?(field.to_sym)

      rec[field.to_s]
    end
  end
end
