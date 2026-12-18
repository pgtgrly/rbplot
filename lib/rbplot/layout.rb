# frozen_string_literal: true

require_relative "errors"

module Rbplot
  # SubplotSpec represents a rectangular cell or span of cells within a GridSpec.
  class SubplotSpec
    attr_reader :gridspec, :row_range, :col_range

    def initialize(gridspec, row_range, col_range)
      @gridspec = gridspec
      @row_range = row_range
      @col_range = col_range
    end

    # Returns normalized figure box `{ left:, top:, width:, height: }` in [0, 1]
    # where (0, 0) is top-left of the figure canvas.
    def position
      @gridspec.cell_position(@row_range, @col_range)
    end

    def identity
      [@gridspec.nrows, @gridspec.ncols, @row_range, @col_range]
    end
  end

  # GridSpec lays out subplots in a grid with optional width/height ratios and spans.
  #
  #   gs = fig.add_gridspec(2, 2, height_ratios: [2, 1])
  #   ax_top = fig.add_subplot(gs[0, 0..1]) # spans both top columns
  #   ax_bl  = fig.add_subplot(gs[1, 0])
  #   ax_br  = fig.add_subplot(gs[1, 1])
  class GridSpec
    attr_reader :nrows, :ncols, :left, :right, :top, :bottom, :wspace, :hspace,
                :width_ratios, :height_ratios

    def initialize(nrows, ncols, left: 0.0, right: 1.0, top: 0.0, bottom: 1.0,
                   wspace: 0.04, hspace: 0.06, width_ratios: nil, height_ratios: nil)
      raise LayoutError, "nrows and ncols must be >= 1" if nrows.to_i < 1 || ncols.to_i < 1

      @nrows = nrows.to_i
      @ncols = ncols.to_i
      @left = left.to_f
      @right = right.to_f
      @top = top.to_f
      @bottom = bottom.to_f
      @wspace = wspace.to_f
      @hspace = hspace.to_f
      @width_ratios = normalize_ratios(width_ratios, @ncols)
      @height_ratios = normalize_ratios(height_ratios, @nrows)
    end

    # Indexes a cell or slice: `gs[0, 0]`, `gs[0, 0..1]`, `gs[0..1, 1]`.
    def [](row_idx, col_idx)
      r = normalize_slice(row_idx, @nrows, "row")
      c = normalize_slice(col_idx, @ncols, "column")
      SubplotSpec.new(self, r, c)
    end

    # Builds a SubplotSpec from Matplotlib's 1-indexed row-major `(nrows, ncols, index)`.
    def self.from_index(nrows, ncols, index)
      idx = index.to_i
      max = nrows.to_i * ncols.to_i
      if idx < 1 || idx > max
        raise LayoutError, "Subplot index #{idx} out of bounds for #{nrows}x#{ncols} grid (1..#{max})"
      end

      r = (idx - 1) / ncols.to_i
      c = (idx - 1) % ncols.to_i
      new(nrows, ncols)[r, c]
    end

    def cell_position(row_range, col_range)
      total_w = @right - @left - @wspace * (@ncols - 1)
      total_h = @bottom - @top - @hspace * (@nrows - 1)

      col_widths = @width_ratios.map { |r| r * total_w }
      row_heights = @height_ratios.map { |r| r * total_h }

      x0 = @left + col_widths[0...col_range.begin].sum + @wspace * col_range.begin
      x1 = @left + col_widths[0..col_range.end].sum + @wspace * col_range.end

      y0 = @top + row_heights[0...row_range.begin].sum + @hspace * row_range.begin
      y1 = @top + row_heights[0..row_range.end].sum + @hspace * row_range.end

      { left: x0, top: y0, width: x1 - x0, height: y1 - y0 }
    end

    private

    def normalize_ratios(ratios, count)
      arr = ratios ? ratios.map(&:to_f) : Array.new(count, 1.0)
      raise LayoutError, "Ratios length (#{arr.length}) must match #{count}" unless arr.length == count
      raise LayoutError, "Ratios must be positive" unless arr.all? { |v| v > 0 }

      sum = arr.sum
      arr.map { |v| v / sum }
    end

    def normalize_slice(slice, limit, axis_name)
      range = case slice
              when Integer
                idx = slice < 0 ? limit + slice : slice
                idx..idx
              when Range
                b = slice.begin.nil? ? 0 : (slice.begin < 0 ? limit + slice.begin : slice.begin)
                e = slice.end.nil? ? limit - 1 : (slice.end < 0 ? limit + slice.end : slice.end)
                e -= 1 if slice.exclude_end? && !slice.end.nil?
                b..e
              else
                raise LayoutError, "Invalid #{axis_name} index: #{slice.inspect}"
              end

      if range.begin < 0 || range.end >= limit || range.begin > range.end
        raise LayoutError, "#{axis_name.capitalize} slice #{slice.inspect} out of bounds for size #{limit}"
      end

      range
    end
  end
end
