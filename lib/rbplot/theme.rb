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
      title_case
      title_weight
      title_rotate
      effects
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
      area_gradient: true,
      title_case: :none,
      title_weight: 700,
      title_rotate: 0.0,
      effects: {}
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

    @registry = {}

    class << self
      # Registers a Theme (or config Hash) under a name usable anywhere a theme is accepted.
      def register(name, theme)
        @registry[name.to_sym] = theme.is_a?(Theme) ? theme : Theme.new(name: name.to_sym, **theme)
      end

      def registered
        @registry
      end

      # Derives a complete theme from one brand colour, in OKLCH:
      # - palette: the brand colour first, then hues spread around the wheel at matched
      #   lightness and chroma, each kept at >= 3:1 contrast with the background;
      # - neutrals: text, grid and spines tinted faintly toward the brand hue;
      # - dark: true builds the dark variant (never a mechanical inversion).
      #
      #   Rbplot::Theme.from_brand("#c2410c", name: :acme)  # then theme: :acme
      # Greedy reorder: keep the first colour, then repeatedly take the candidate whose
      # worst-case OKLab distance (normal, deuteranopia, protanopia) to those already
      # chosen is largest, so the first few series stay distinguishable for everyone.
      def cvd_order(colors)
        views = colors.to_h do |col|
          [col, [col, Color.simulate_cvd(col, :deuteranopia), Color.simulate_cvd(col, :protanopia)].map { |v| Color.to_oklch(v) }]
        end
        dist = lambda do |a, b|
          views[a].zip(views[b]).map do |(l1, c1, h1), (l2, c2, h2)|
            a1 = c1 * Math.cos(h1 * Math::PI / 180)
            b1 = c1 * Math.sin(h1 * Math::PI / 180)
            a2 = c2 * Math.cos(h2 * Math::PI / 180)
            b2 = c2 * Math.sin(h2 * Math::PI / 180)
            Math.sqrt((l1 - l2)**2 + (a1 - a2)**2 + (b1 - b2)**2)
          end.min
        end
        ordered = [colors.first]
        rest = colors[1..].to_a
        until rest.empty?
          best = rest.max_by { |c| ordered.map { |o| dist.call(c, o) }.min }
          ordered << best
          rest.delete(best)
        end
        ordered
      end

      def from_brand(color, dark: false, name: nil)
        _l, c, h = Color.to_oklch(color)
        c = c.clamp(0.06, 0.2)
        bg = dark ? Color.oklch(0.18, 0.012, h) : Color.oklch(0.985, 0.004, h)
        surface = dark ? Color.oklch(0.205, 0.014, h) : bg
        ink = dark ? Color.oklch(0.93, 0.01, h) : Color.oklch(0.2, 0.015, h)
        muted = dark ? Color.oklch(0.74, 0.015, h) : Color.oklch(0.44, 0.018, h)
        grid = dark ? Color.oklch(0.28, 0.012, h) : Color.oklch(0.91, 0.008, h)
        spine = dark ? Color.oklch(0.45, 0.012, h) : Color.oklch(0.72, 0.01, h)

        brand = Color.resolve(color)
        offsets = [0, 155, 235, 60, 300, 105, 195, 330]
        palette = offsets.each_with_index.map do |off, i|
          next brand if i.zero? && Color.contrast_ratio(brand, bg) >= 3.0

          light = (dark ? [0.74, 0.84, 0.66, 0.8, 0.7, 0.86, 0.64, 0.78] : [0.52, 0.64, 0.44, 0.6, 0.48, 0.68, 0.4, 0.56])[i]
          candidate = Color.oklch(light, [c, 0.12].max * 0.95, (h + off) % 360)
          5.times do
            break if Color.contrast_ratio(candidate, bg) >= 3.0

            light += dark ? 0.05 : -0.05
            candidate = Color.oklch(light, [c, 0.12].max * 0.95, (h + off) % 360)
          end
          candidate
        end
        palette = cvd_order(palette)

        theme = Theme.new(
          name: (name || :brand).to_sym,
          figure_facecolor: bg, axes_facecolor: surface,
          text_color: ink, title_color: ink, subtitle_color: muted, caption_color: muted,
          axis_color: muted, spine_color: spine, zero_line_color: muted,
          grid_color: grid, minor_grid_color: grid,
          legend_facecolor: surface, legend_edgecolor: spine,
          palette: palette
        )
        register(name, theme) if name
        theme
      end
    end

    def self.resolve(theme)
      return theme if theme.is_a?(Theme)

      key = (theme || Style.current).to_sym
      return @registry[key] if @registry.key?(key)

      config = BUILTINS[key] || DESIGN_STYLES[key]
      raise InvalidStyleError, "Unknown theme #{theme.inspect}. Available: #{(BUILTINS.keys + DESIGN_STYLES.keys).join(', ')}" unless config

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

    # A title as this theme sets it (upper or lower case for styles that shout or whisper).
    def title_text(str)
      return str if str.nil?

      case @title_case
      when :upper then str.to_s.upcase
      when :lower then str.to_s.downcase
      else str.to_s
      end
    end

    def effects?
      @effects.is_a?(Hash) && !@effects.empty?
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
        Theme::BUILTINS.keys + Theme::DESIGN_STYLES.keys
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

require_relative "theme_styles"
