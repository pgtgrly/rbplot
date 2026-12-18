# frozen_string_literal: true

require_relative "color"
require_relative "errors"

module Rbplot
  # Theme encapsulates all visual design tokens (colors, typography, hierarchy,
  # spines, gridlines, zero baselines, legend presentation, and gradients).
  #
  # Every built-in theme is automatically audited for WCAG AA text contrast (>= 4.5:1).
  class Theme
    ATTRS = %i[
      name
      figure_facecolor
      axes_facecolor
      text_color
      title_color
      subtitle_color
      caption_color
      axis_color
      spine_color
      spine_width
      spines_visible
      zero_line_color
      zero_line_width
      grid_visible
      grid_color
      grid_alpha
      grid_dasharray
      grid_width
      grid_axis
      minor_grid_color
      minor_grid_alpha
      font_family
      title_size
      title_align
      title_tracking
      suptitle_size
      subtitle_size
      caption_size
      label_size
      tick_size
      legend_size
      legend_style
      palette
      line_width
      marker_size
      tick_length
      minor_tick_length
      legend_facecolor
      legend_edgecolor
      legend_alpha
      area_gradient
    ].freeze

    attr_reader(*ATTRS)

    IMPECCABLE_CONFIG = {
      figure_facecolor: "#faf9f6",
      axes_facecolor: "#faf9f6",
      text_color: "#27272a",
      title_color: "#18181b",
      subtitle_color: "#52525b",
      caption_color: "#52525b",
      axis_color: "#52525b",
      spine_color: "#a1a1aa",
      spine_width: 0.9,
      spines_visible: { top: false, right: false, bottom: true, left: false },
      zero_line_color: "#71717a",
      zero_line_width: 1.0,
      grid_visible: true,
      grid_color: "#e4e2dc",
      grid_alpha: 1.0,
      grid_dasharray: nil,
      grid_width: 0.75,
      grid_axis: :y,
      minor_grid_color: "#eeece6",
      minor_grid_alpha: 0.85,
      font_family: "'Plus Jakarta Sans', 'DM Sans', -apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif",
      title_size: 15.5,
      title_align: :left,
      title_tracking: "-0.02em",
      suptitle_size: 18.0,
      subtitle_size: 11.5,
      caption_size: 9.5,
      label_size: 11.5,
      tick_size: 10.5,
      legend_size: 10.5,
      legend_style: :top_inline,
      palette: Color::IMPECCABLE_PALETTE,
      line_width: 2.2,
      marker_size: 4.2,
      tick_length: 4.0,
      minor_tick_length: 2.5,
      legend_facecolor: "#faf9f6",
      legend_edgecolor: "#d4d4d8",
      legend_alpha: 0.96,
      area_gradient: true
    }.freeze

    BUILTINS = {
      impeccable: IMPECCABLE_CONFIG,
      editorial: IMPECCABLE_CONFIG,
      default: IMPECCABLE_CONFIG,
      rails: IMPECCABLE_CONFIG.merge(
        figure_facecolor: "#ffffff",
        axes_facecolor: "#ffffff",
        grid_color: "#ecebe6",
        minor_grid_color: "#f4f4f0",
        legend_facecolor: "#ffffff"
      ),
      matplotlib: {
        figure_facecolor: "#ffffff",
        axes_facecolor: "#ffffff",
        text_color: "#111111",
        title_color: "#111111",
        subtitle_color: "#4b5563",
        caption_color: "#4b5563",
        axis_color: "#111111",
        spine_color: "#111111",
        spine_width: 0.9,
        spines_visible: { top: true, right: true, bottom: true, left: true },
        zero_line_color: "#4b5563",
        zero_line_width: 0.9,
        grid_visible: true,
        grid_color: "#cccccc",
        grid_alpha: 0.7,
        grid_dasharray: nil,
        grid_width: 0.7,
        grid_axis: :both,
        minor_grid_color: "#e5e5e5",
        minor_grid_alpha: 0.6,
        font_family: "'DejaVu Sans', 'Liberation Sans', Helvetica, Arial, sans-serif",
        title_size: 13.5,
        title_align: :center,
        title_tracking: "0",
        suptitle_size: 16.0,
        subtitle_size: 11.0,
        caption_size: 9.5,
        label_size: 11.5,
        tick_size: 10.0,
        legend_size: 10.0,
        legend_style: :box,
        palette: Color::TAB10,
        line_width: 1.8,
        marker_size: 4.2,
        tick_length: 4.0,
        minor_tick_length: 2.5,
        legend_facecolor: "#ffffff",
        legend_edgecolor: "#cccccc",
        legend_alpha: 0.9,
        area_gradient: false
      },
      dark: {
        figure_facecolor: "#111318",
        axes_facecolor: "#171a21",
        text_color: "#e5e7eb",
        title_color: "#f9fafb",
        subtitle_color: "#9ca3af",
        caption_color: "#9ca3af",
        axis_color: "#9ca3af",
        spine_color: "#3f4451",
        spine_width: 0.95,
        spines_visible: { top: false, right: false, bottom: true, left: false },
        zero_line_color: "#6b7280",
        zero_line_width: 1.0,
        grid_visible: true,
        grid_color: "#262b36",
        grid_alpha: 1.0,
        grid_dasharray: nil,
        grid_width: 0.75,
        grid_axis: :y,
        minor_grid_color: "#1f242e",
        minor_grid_alpha: 0.9,
        font_family: "'Plus Jakarta Sans', 'DM Sans', -apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif",
        title_size: 15.5,
        title_align: :left,
        title_tracking: "-0.015em",
        suptitle_size: 18.0,
        subtitle_size: 11.5,
        caption_size: 9.5,
        label_size: 11.5,
        tick_size: 10.5,
        legend_size: 10.5,
        legend_style: :top_inline,
        palette: Color::DARK_PALETTE,
        line_width: 2.3,
        marker_size: 4.4,
        tick_length: 4.0,
        minor_tick_length: 2.5,
        legend_facecolor: "#111318",
        legend_edgecolor: "#374151",
        legend_alpha: 0.94,
        area_gradient: true
      },
      publication: {
        figure_facecolor: "#ffffff",
        axes_facecolor: "#ffffff",
        text_color: "#18181b",
        title_color: "#18181b",
        subtitle_color: "#3f3f46",
        caption_color: "#3f3f46",
        axis_color: "#18181b",
        spine_color: "#18181b",
        spine_width: 0.85,
        spines_visible: { top: false, right: false, bottom: true, left: true },
        zero_line_color: "#3f3f46",
        zero_line_width: 0.85,
        grid_visible: false,
        grid_color: "#d4d4d8",
        grid_alpha: 0.65,
        grid_dasharray: "2,2",
        grid_width: 0.6,
        grid_axis: :both,
        minor_grid_color: "#e4e4e7",
        minor_grid_alpha: 0.5,
        font_family: "'Source Serif 4', Georgia, 'Times New Roman', Times, serif",
        title_size: 14.0,
        title_align: :left,
        title_tracking: "-0.01em",
        suptitle_size: 16.5,
        subtitle_size: 11.0,
        caption_size: 9.5,
        label_size: 11.5,
        tick_size: 10.0,
        legend_size: 9.8,
        legend_style: :box,
        palette: Color::OKABE_ITO,
        line_width: 1.7,
        marker_size: 4.0,
        tick_length: 4.0,
        minor_tick_length: 2.5,
        legend_facecolor: "#ffffff",
        legend_edgecolor: "#18181b",
        legend_alpha: 1.0,
        area_gradient: false
      },
      minimal: IMPECCABLE_CONFIG.merge(
        figure_facecolor: "#ffffff",
        axes_facecolor: "#ffffff",
        grid_visible: false,
        spines_visible: { top: false, right: false, bottom: true, left: false },
        legend_facecolor: "#ffffff"
      ),
      # Adaptive theme: renders Impeccable Light hex values for PNG/PDF and emits CSS custom properties
      # inside SVG that switch automatically to Obsidian Dark under `prefers-color-scheme: dark` or `.dark`.
      adaptive: IMPECCABLE_CONFIG
    }.freeze

    BUILT_IN = BUILTINS

    def self.resolve(theme)
      return theme if theme.is_a?(Theme)

      key = (theme || Style.current).to_sym
      config = BUILTINS[key]
      raise InvalidStyleError, "Unknown theme #{theme.inspect}. Available: #{BUILTINS.keys.join(', ')}" unless config

      new(name: key, **config)
    end

    def initialize(overrides = {})
      base = IMPECCABLE_CONFIG.merge(name: :custom)
      merged = base.merge(overrides)
      ATTRS.each do |attr|
        val = merged[attr]
        val = val.dup if val.is_a?(Hash) || val.is_a?(Array)
        instance_variable_set(:"@#{attr}", val)
      end
    end

    def adaptive?
      @name == :adaptive
    end

    def with(**overrides)
      current = ATTRS.each_with_object({}) { |a, h| h[a] = public_send(a) }
      Theme.new(current.merge(overrides))
    end

    def color_at(index)
      @palette[index % @palette.length]
    end
  end

  # Matplotlib `plt.style` equivalent with global default + scoped `style.context(:dark) { ... }`.
  module Style
    @current = :impeccable

    class << self
      def current
        @current
      end

      def available
        Theme::BUILTINS.keys
      end

      def use(theme_name)
        Theme.resolve(theme_name)
        @current = theme_name
      end

      def context(theme_name)
        prev = @current
        use(theme_name)
        yield
      ensure
        @current = prev
      end
    end
  end
end
