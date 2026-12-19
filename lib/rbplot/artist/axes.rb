# frozen_string_literal: true

require_relative "base"
require_relative "axes/transforms"
require_relative "axes/layout_engine"
require_relative "axes/renderers"
require_relative "axes/plotting_dsl"
require_relative "axes/model_plots"
require_relative "axes/novel_plots"
require_relative "../color"
require_relative "../data"
require_relative "../mathtext"
require_relative "../scale"
require_relative "../ticker"
require_relative "../theme"

module Rbplot
  # Axes represents a single coordinate system / subplot within a Figure.
  # Composed idiomatically from cohesive mixins:
  # - `Axes::PlottingDSL`  (40+ 2D, statistical, SaaS, polar, and 3D plot methods)
  # - `Axes::LayoutEngine` (dynamic tight-layout, x-tick thinning, direct label collision solver)
  # - `Axes::Renderers`    (Cartesian, Polar, and 3D painter's-algorithm rendering)
  class Axes
    include PlottingDSL
    include ModelPlots
    include NovelPlots
    include LayoutEngine
    include Renderers

    attr_reader :figure, :subplot_spec, :series, :annotations, :twin_axes, :twin_x_axes,
                :spines, :projection, :insets, :elev, :azim
    attr_accessor :title, :subtitle, :caption, :xlabel, :ylabel, :zlabel,
                  :xlim, :ylim, :zlim, :xformatter, :yformatter, :zformatter,
                  :xtick_rotation, :facecolor, :x_tick_count, :y_tick_count,
                  :x_margin, :y_margin, :font_family, :direct_labels,
                  :hide_xticklabels, :hide_yticklabels, :inset_bounds,
                  # Time zone for date axes (nil = Rbplot.config.time_zone, else UTC).
                  :time_zone,
                  # Fiscal year start month for date axes (nil = Rbplot.config.fiscal_year_start).
                  :fiscal_year_start, :fiscal_year_label

    # Backward-compatible attribute aliases
    alias x_title xlabel
    alias x_title= xlabel=
    alias y_title ylabel
    alias y_title= ylabel=

    def initialize(figure:, subplot_spec:, twin_of: nil, twin_axis: :y,
                   projection: :rectilinear, inset_bounds: nil)
      @figure = figure
      @subplot_spec = subplot_spec
      @twin_of = twin_of
      @twin_axis = twin_axis
      @projection = (projection || :rectilinear).to_sym
      @inset_bounds = inset_bounds
      reset_state!
    end

    def clear
      reset_state!
      self
    end
    alias clear! clear

    def theme
      @figure.theme
    end

    def identity
      @subplot_spec&.identity
    end

    def polar?
      @projection == :polar
    end

    def three_d?
      @projection == :"3d"
    end

    def inset?
      !@inset_bounds.nil?
    end

    # --- Fluent Matplotlib-style Configuration Setters ---

    def set_title(text)
      @title = text&.to_s
      self
    end

    def set_subtitle(text)
      @subtitle = text&.to_s
      self
    end

    def set_caption(text)
      @caption = text&.to_s
      self
    end

    def set_xlabel(text)
      @xlabel = text&.to_s
      self
    end

    def set_ylabel(text)
      @ylabel = text&.to_s
      self
    end

    def set_zlabel(text)
      @zlabel = text&.to_s
      self
    end

    def set_xlim(xmin = nil, xmax = nil)
      @xlim = parse_limit_pair(xmin, xmax)
      self
    end

    def set_ylim(ymin = nil, ymax = nil)
      @ylim = parse_limit_pair(ymin, ymax)
      self
    end

    def set_zlim(zmin = nil, zmax = nil)
      @zlim = parse_limit_pair(zmin, zmax)
      self
    end

    # Configures 3D camera elevation and azimuth angles in degrees (matching Matplotlib `ax.view_init`).
    def view_init(elev: nil, azim: nil)
      @elev = elev.to_f if elev
      @azim = azim.to_f if azim
      self
    end

    def invert_xaxis
      @invert_x = !@invert_x
      self
    end

    def invert_yaxis
      @invert_y = !@invert_y
      self
    end

    def xaxis_inverted?
      @invert_x
    end

    def yaxis_inverted?
      @invert_y
    end

    attr_reader :aspect

    def set_aspect(aspect)
      @aspect = aspect
      self
    end

    def minorticks_on
      @minor_ticks = true
      self
    end

    def minorticks_off
      @minor_ticks = false
      self
    end

    def minorticks?
      @minor_ticks
    end

    def set_theta_zero_location(loc)
      @theta_offset = case loc.to_s.upcase
                      when "N" then Math::PI / 2.0
                      when "W" then Math::PI
                      when "S" then -Math::PI / 2.0
                      when "NE" then Math::PI / 4.0
                      when "NW" then 3.0 * Math::PI / 4.0
                      when "SW" then -3.0 * Math::PI / 4.0
                      when "SE" then -Math::PI / 4.0
                      else 0.0
                      end
      self
    end

    def set_theta_direction(dir)
      @theta_direction = dir.to_i >= 0 ? 1 : -1
      self
    end

    def set_rlim(rmin = 0.0, rmax = nil)
      set_ylim(rmin, rmax)
    end

    def set_rticks(ticks)
      @custom_yticks = Data.to_array(ticks).map(&:to_f)
      self
    end

    def set_thetagrids(angles_deg, labels = nil)
      @polar_theta_deg = Data.to_array(angles_deg).map(&:to_f)
      @polar_theta_labels = labels ? Data.to_array(labels).map(&:to_s) : nil
      self
    end

    attr_reader :xscale, :yscale

    def set_xscale(scale, **opts)
      @xscale = Scale.build(scale, **opts)
      self
    end
    alias xscale= set_xscale

    def set_yscale(scale, **opts)
      @yscale = Scale.build(scale, **opts)
      self
    end
    alias yscale= set_yscale

    # Ticks set with set_xticks/set_yticks (not those plotting methods choose), as given.
    def explicit_ticks
      @explicit_ticks ||= {}
    end

    def set_xticks(ticks, labels = nil, rotation: nil)
      explicit_ticks[:x] = { values: Data.to_array(ticks), labels: labels && Data.to_array(labels).map(&:to_s) }
      @custom_xticks = Data.to_array(ticks).map { |t| Scale::DateTime.temporal?(t) ? Scale::DateTime.to_epoch(t) : t.to_f }
      @custom_xticklabels = labels ? Data.to_array(labels).map(&:to_s) : nil
      @xtick_rotation = rotation.to_f if rotation
      self
    end

    def set_yticks(ticks, labels = nil)
      explicit_ticks[:y] = { values: Data.to_array(ticks), labels: labels && Data.to_array(labels).map(&:to_s) }
      @custom_yticks = Data.to_array(ticks).map(&:to_f)
      @custom_yticklabels = labels ? Data.to_array(labels).map(&:to_s) : nil
      self
    end

    def grid(visible = true, which: :major, axis: nil, color: nil, linestyle: nil, alpha: nil)
      w = which.to_sym
      cfg = {
        visible: visible,
        axis: axis,
        color: color ? Color.resolve(color) : nil,
        dasharray: linestyle ? Artist::StyleParser.normalize_linestyle(linestyle) : nil,
        alpha: alpha
      }
      if w == :minor
        @minor_grid_override = cfg
        @minor_ticks = true if visible
      elsif w == :both
        @grid_override = cfg
        @minor_grid_override = cfg
        @minor_ticks = true if visible
      else
        @grid_override = cfg
      end
      self
    end

    def grid=(visible)
      grid(visible)
    end

    def grid_enabled?
      @grid_override ? !!@grid_override[:visible] : theme.grid_axis != :none
    end

    def spine(side, visible: nil, color: nil, width: nil)
      s = @spines[side.to_sym]
      raise InvalidStyleError, "Unknown spine #{side.inspect}" unless s

      s[:visible] = visible unless visible.nil?
      s[:color] = Color.resolve(color) if color
      s[:width] = width.to_f if width
      self
    end

    def legend(visible = true, loc: :auto, title: nil, frame: nil)
      @legend_config = { visible: visible, loc: loc.to_sym, title: title, frame: frame }
      self
    end

    def colorbar(visible = true, label: nil, cmap: nil, vmin: nil, vmax: nil)
      @colorbar_config = { visible: visible, label: label, cmap: cmap, vmin: vmin, vmax: vmax }
      self
    end

    def twinx
      @twin_axes ||= Axes.new(figure: @figure, subplot_spec: @subplot_spec, twin_of: self, twin_axis: :y)
    end

    def twiny
      @twin_x_axes ||= Axes.new(figure: @figure, subplot_spec: @subplot_spec, twin_of: self, twin_axis: :x)
    end

    def inset_axes(bounds, projection: :rectilinear)
      raise LayoutError, "inset_axes requires [x, y, width, height]" unless bounds.is_a?(Array) && bounds.length == 4

      child = Axes.new(
        figure: @figure, subplot_spec: @subplot_spec,
        projection: projection, inset_bounds: bounds.map(&:to_f)
      )
      @insets << child
      yield(child) if block_given?
      child
    end

    def indicate_inset_zoom(inset_ax, edgecolor: nil, alpha: 0.7)
      @inset_zoom_indicators << { inset: inset_ax, edgecolor: edgecolor, alpha: alpha }
      self
    end

    # --- Data Limit & Tick Computation ---

    def compute_limits(axis)
      explicit = case axis
                 when :x then @xlim
                 when :y then @ylim
                 else @zlim
                 end
      scale = axis == :x ? @xscale : (axis == :y ? @yscale : Scale::Linear.new)
      margin = axis == :x ? @x_margin : (axis == :y ? @y_margin : 0.05)

      min_key = :"#{axis}min"
      max_key = :"#{axis}max"

      bounds = @series.filter_map(&:data_bounds)
      data_min = bounds.filter_map { |b| b[min_key] }.select { |v| scale.valid_value?(v) }.min
      data_max = bounds.filter_map { |b| b[max_key] }.select { |v| scale.valid_value?(v) }.max

      if polar? && axis == :y
        lo = explicit&.at(0) || 0.0
        hi = explicit&.at(1) || (data_max ? data_max * 1.12 : 1.0)
        hi = lo + 1.0 if (hi - lo).abs < 1e-12
        return [lo, hi]
      end

      if scale.is_a?(Scale::Log)
        lo = explicit&.at(0) || data_min || 1.0
        hi = explicit&.at(1) || data_max || 10.0
        lo = [lo.to_f, 1e-12].max
        hi = [hi.to_f, lo * scale.base].max if hi <= lo
        if explicit.nil?
          t_lo = scale.transform(lo)
          t_hi = scale.transform(hi)
          pad = (t_hi - t_lo) * margin
          lo = scale.inverse(t_lo - pad)
          hi = [scale.inverse(t_hi + pad), Float::MAX].min
        end
        return [lo, hi]
      end

      lo = explicit&.at(0) || data_min
      hi = explicit&.at(1) || data_max
      return [0.0, 1.0] if lo.nil? || hi.nil?

      # A flat series (relative to its size: 1e-27..3e-27 is not flat).
      if (hi - lo).abs <= [lo.abs, hi.abs].max * 1e-12
        delta = lo.zero? ? 1.0 : lo.abs * 0.1
        return [lo - delta, hi + delta]
      end

      pad_lo = explicit&.at(0) ? 0.0 : (hi - lo) * margin
      pad_hi = explicit&.at(1) ? 0.0 : (hi - lo) * margin

      if axis == :y && explicit&.at(0).nil? && lo == 0.0 && has_zero_anchored_series?
        pad_lo = 0.0
      end

      if axis == :y && explicit&.at(1).nil? && has_value_labeled_bars?(:vertical)
        pad_hi = (hi - lo) * [margin, 0.14].max
      elsif axis == :x && explicit&.at(1).nil? && has_value_labeled_bars?(:horizontal)
        pad_hi = (hi - lo) * [margin, 0.16].max
      end

      padded = [lo - pad_lo, hi + pad_hi]
      # Values near Float::MAX overflow when padded; fall back to the raw data range.
      padded.all?(&:finite?) && (padded[1] - padded[0]).finite? ? padded : [lo, hi]
    end

    def compute_ticks(axis, limits)
      scale = axis == :x ? @xscale : @yscale
      custom = axis == :x ? @custom_xticks : @custom_yticks
      return custom if custom

      lo, hi = limits.minmax
      target = axis == :x ? @x_tick_count : @y_tick_count
      target = [target, 4].min if inset?

      if scale.is_a?(Scale::Log)
        Ticker.log_ticks(lo, hi, base: scale.base)
      elsif scale.is_a?(Scale::Symlog)
        Ticker.symlog_ticks(lo, hi, scale, target_count: target)
      elsif scale.is_a?(Scale::DateTime)
        Ticker.datetime_ticks(lo, hi, target_count: target, tz: @time_zone, fiscal_start: fiscal_start_month)
      else
        Ticker.linear_ticks(lo, hi, target_count: target)
      end
    end

    # Fiscal start month when fiscal years are on (axes or global setting), else nil.
    def fiscal_start_month
      m = @fiscal_year_start || Rbplot.config.fiscal_year_start
      m && Fiscal.start_month(m) != 1 ? Fiscal.start_month(m) : (m ? 1 : nil)
    end

    def compute_minor_ticks(axis, major_ticks, limits)
      scale = axis == :x ? @xscale : @yscale
      lo, hi = limits.minmax
      if scale.is_a?(Scale::Log)
        Ticker.log_minor_ticks(lo, hi, base: scale.base)
      elsif scale.is_a?(Scale::Linear)
        Ticker.linear_minor_ticks(major_ticks, lo, hi, subdivisions: 5)
      else
        []
      end
    end

    private

    def reset_state!
      @series = []
      @annotations = []
      @twin_axes = nil
      @twin_x_axes = nil
      @insets = []
      @inset_zoom_indicators = []
      @title = nil
      @subtitle = nil
      @caption = nil
      @xlabel = nil
      @ylabel = nil
      @zlabel = nil
      @xlim = nil
      @ylim = nil
      @zlim = nil
      @elev = 28.0
      @azim = -58.0
      @invert_x = false
      @invert_y = false
      @aspect = :auto
      @minor_ticks = false
      @theta_offset = 0.0
      @theta_direction = 1
      @polar_theta_deg = nil
      @polar_theta_labels = nil
      @xscale = Scale::Linear.new
      @yscale = Scale::Linear.new
      @custom_xticks = nil
      @custom_xticklabels = nil
      @custom_yticks = nil
      @custom_yticklabels = nil
      @xformatter = :auto
      @yformatter = :auto
      @zformatter = :auto
      @xtick_rotation = 0.0
      @x_tick_count = 6
      @y_tick_count = 6
      @x_margin = 0.05
      @y_margin = 0.07
      @grid_override = nil
      @minor_grid_override = nil
      @legend_config = nil
      @colorbar_config = nil
      @facecolor = nil
      @font_family = nil
      @direct_labels = false
      @hide_xticklabels = false
      @hide_yticklabels = false
      @color_index = 0
      @spines = {
        top: { visible: nil, color: nil, width: nil },
        right: { visible: nil, color: nil, width: nil },
        bottom: { visible: nil, color: nil, width: nil },
        left: { visible: nil, color: nil, width: nil }
      }
    end

    def parse_limit_pair(first, second)
      if first.is_a?(Array)
        [normalize_bound(first[0]), normalize_bound(first[1])]
      elsif first.is_a?(Range)
        [normalize_bound(first.begin), normalize_bound(first.end)]
      else
        [normalize_bound(first), normalize_bound(second)]
      end
    end

    def next_color
      offset = @twin_of ? 1 : 0
      col = theme.color_at(@color_index + offset)
      @color_index += 1
      col
    end

    def active_font_family
      @font_family || theme.font_family
    end

    def normalize_bound(v)
      return nil if v.nil?

      Scale::DateTime.temporal?(v) ? Scale::DateTime.to_epoch(v) : v.to_f
    end

    def normalize_marker_px(val)
      v = val.to_f
      return [v * 3.2, 2.8].max if v <= 2.0
      return Math.sqrt(v) if v > 18.0

      v
    end

    def first_present(*vals)
      vals.find { |v| !v.nil? && v != :default }
    end

    def scale_name(sc)
      case sc
      when Scale::Log then :log
      when Scale::Symlog then :symlog
      when Scale::DateTime then :datetime
      else :linear
      end
    end

    # Quantities with units (ruby-units, Unitwise): the first series fixes each axis's unit,
    # later series are converted into it, and axis labels gain "(unit)".
    def apply_unit_hints!(norm)
      { x: [:x_unit, :x_raw], y: [:y_unit, :y_raw] }.each do |axis, (ukey, rkey)|
        next unless norm[ukey]

        current = axis == :x ? @x_unit : @y_unit
        if current.nil?
          axis == :x ? @x_unit = norm[ukey] : @y_unit = norm[ukey]
        elsif current != norm[ukey]
          norm[axis].replace(Data.convert_units(norm[rkey], current).map { |v| v.nil? ? Float::NAN : v })
        end
      end
    end

    def display_xlabel
      label_with_unit(@xlabel, @x_unit)
    end

    def display_ylabel
      label_with_unit(@ylabel, @y_unit)
    end

    def label_with_unit(label, unit)
      return label if unit.nil? || unit.empty?
      return unit if label.nil? || label.empty?

      label.include?(unit) ? label : "#{label} (#{unit})"
    end

    def apply_data_axis_hints!(norm)
      apply_unit_hints!(norm)
      if norm[:temporal]
        @xscale = Scale::DateTime.new
        # ActiveSupport::TimeWithZone values (e.g. groupdate keys) bring their zone along.
        first = norm[:raw_x]&.first
        @time_zone ||= first.time_zone if first.respond_to?(:time_zone) && first.time_zone.respond_to?(:local)
      elsif norm[:categories]
        @custom_xticks = norm[:x]
        @custom_xticklabels = norm[:categories]
      end
    end

    def has_zero_anchored_series?
      @series.any? do |s|
        (s.is_a?(Artist::BarSeries) && s.orientation == :vertical) ||
          s.is_a?(Artist::StackedBarSeries) ||
          s.is_a?(Artist::HistogramSeries) ||
          (s.respond_to?(:zero_anchored?) && s.zero_anchored?)
      end
    end

    def has_value_labeled_bars?(orientation)
      @series.any? do |s|
        (s.is_a?(Artist::BarSeries) && s.orientation == orientation && s.show_values) ||
          (s.respond_to?(:show_values) && s.show_values && orientation == :vertical)
      end
    end

    def direct_label_series_labels
      @series.filter_map do |s|
        next unless s.respond_to?(:direct_label_anchor) && s.label && !s.label.to_s.empty?

        s.label.to_s
      end
    end

    def series_dom_id(artist, idx)
      base = artist.label && !artist.label.to_s.empty? ? artist.label.to_s.downcase.gsub(/[^a-z0-9]+/, "-") : "s#{idx}"
      "s-#{idx}-#{base[0, 20]}"
    end

    def minor_grid_enabled?
      @minor_grid_override && @minor_grid_override[:visible]
    end

    def resolved_legend_loc
      if @legend_config && @legend_config[:loc] && @legend_config[:loc] != :auto
        @legend_config[:loc]
      elsif theme.legend_style == :top_inline && !inset?
        :top_inline
      else
        :upper_right
      end
    end

    def resolved_colorbar_spec
      return nil if @colorbar_config && @colorbar_config[:visible] == false

      cm_series = @series.find { |s| s.respond_to?(:colormapped?) && s.colormapped? }
      auto_cb = cm_series && (cm_series.is_a?(Artist::HeatmapSeries) || (cm_series.respond_to?(:auto_colorbar?) && cm_series.auto_colorbar?))
      return nil unless @colorbar_config || auto_cb

      cfg = @colorbar_config || {}
      {
        cmap: (cfg[:cmap] || cm_series&.cmap || :viridis).to_sym,
        vmin: cfg[:vmin] || cm_series&.vmin || 0.0,
        vmax: cfg[:vmax] || cm_series&.vmax || 1.0,
        label: cfg[:label]
      }
    end

    def collect_legend_entries
      entries = []
      @series.each_with_index do |s, idx|
        sid = series_dom_id(s, idx)
        s.legend_entries.each { |e| entries << e.merge(series_id: sid) }
      end
      if @twin_axes
        @twin_axes.series.each_with_index do |s, idx|
          s.legend_entries.each { |e| entries << e.merge(series_id: "twin-y-#{idx}") }
        end
      end
      if @twin_x_axes
        @twin_x_axes.series.each_with_index do |s, idx|
          s.legend_entries.each { |e| entries << e.merge(series_id: "twin-x-#{idx}") }
        end
      end
      entries
    end

    def legend_visible?(entries)
      return false if entries.empty?
      return @legend_config[:visible] if @legend_config

      !inset?
    end
  end
end
