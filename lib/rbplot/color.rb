# frozen_string_literal: true

require_relative "errors"
require_relative "xkcd_colors"
require_relative "css_colors"

module Rbplot
  module Color
    # Preserved default contrasting palette for 2018 backward compatibility
    CONTRASTING_COLORS = [
      "#e6194b", "#3cb44b", "#ffe119", "#0082c8", "#f58231",
      "#911eb4", "#46f0f0", "#f032e6", "#d2f53c", "#fabebe",
      "#008080", "#e6beff", "#aa6e28", "#fffac8", "#800000",
      "#aaffc3", "#808000", "#ffd8b1", "#000080", "#808080"
    ].freeze

    # Impeccable editorial palette: high-contrast, colorblind-conscious, no AI-slop indigo defaults.
    # Every swatch passes >= 4.5:1 contrast on warm alabaster (#faf9f6) and white (#ffffff).
    # Ordered so the first colours stay far apart (OKLab distance >= 0.105 for any four, and
    # >= 0.068 under deuteranopia and protanopia); terracotta and ochre are never neighbours.
    IMPECCABLE_PALETTE = [
      "#0f766e", # deep teal (primary data ink)
      "#c2410c", # burnt terracotta vermilion
      "#1d4ed8", # crisp cobalt
      "#475569", # steel slate
      "#7e22ce", # editorial plum
      "#be123c", # carmine crimson
      "#b45309", # warm ochre amber
      "#15803d"  # forest green
    ].freeze

    # Matplotlib classic Tab10 palette
    TAB10 = [
      "#1f77b4", "#ff7f0e", "#2ca02c", "#d62728", "#9467bd",
      "#8c564b", "#e377c2", "#7f7f7f", "#bcbd22", "#17becf"
    ].freeze

    # Rails dashboard palette (inherits Impeccable editorial clarity)
    RAILS_PALETTE = IMPECCABLE_PALETTE

    # Colorblind-safe Okabe-Ito publication palette
    OKABE_ITO = [
      "#0072b2", "#d55e00", "#009e73", "#cc79a7",
      "#0284c7", "#b45309", "#6d28d9", "#18181b"
    ].freeze

    # Explicitly composed dark-mode palette tuned for obsidian (#111318 / #171a21) surfaces
    DARK_PALETTE = [
      "#2dd4bf", # luminous teal
      "#fb923c", # warm amber-terracotta
      "#60a5fa", # crisp sky blue
      "#94a3b8", # cool slate
      "#c084fc", # soft orchid
      "#fb7185", # coral rose
      "#fbbf24", # gold ochre
      "#4ade80"  # mint emerald
    ].freeze

    # Matplotlib single-letter and cycle color shortcuts
    SHORT_CODES = {
      b: "#1f77b4",
      g: "#2ca02c",
      r: "#d62728",
      c: "#17becf",
      m: "#e377c2",
      y: "#bcbd22",
      k: "#000000",
      w: "#ffffff",
      C0: "#1f77b4", C1: "#ff7f0e", C2: "#2ca02c", C3: "#d62728", C4: "#9467bd",
      C5: "#8c564b", C6: "#e377c2", C7: "#7f7f7f", C8: "#bcbd22", C9: "#17becf"
    }.freeze

    # 16 perceptually uniform, sequential, and diverging colormaps
    COLORMAPS = {
      viridis: [
        [68, 1, 84], [72, 40, 120], [62, 74, 137], [49, 104, 142],
        [38, 130, 142], [31, 158, 137], [53, 183, 121], [109, 205, 89],
        [180, 222, 44], [253, 231, 37]
      ],
      plasma: [
        [13, 8, 135], [75, 3, 161], [125, 3, 168], [168, 34, 150],
        [203, 70, 121], [229, 107, 93], [248, 148, 65], [253, 195, 40],
        [240, 249, 33]
      ],
      inferno: [
        [0, 0, 4], [40, 11, 84], [101, 21, 110], [159, 42, 99],
        [212, 72, 66], [245, 125, 21], [250, 193, 39], [252, 255, 164]
      ],
      magma: [
        [0, 0, 4], [28, 16, 68], [79, 18, 123], [129, 37, 129],
        [181, 54, 122], [229, 80, 100], [251, 135, 97], [254, 194, 135],
        [252, 253, 191]
      ],
      cividis: [
        [0, 32, 76], [25, 56, 107], [65, 77, 107], [102, 105, 112],
        [139, 135, 121], [178, 166, 119], [218, 198, 105], [253, 234, 69]
      ],
      turbo: [
        [48, 18, 59], [70, 107, 227], [40, 188, 235], [50, 242, 152],
        [164, 252, 60], [238, 207, 58], [251, 126, 33], [208, 47, 5], [122, 4, 3]
      ],
      coolwarm: [
        [59, 76, 192], [103, 136, 238], [154, 186, 255], [201, 215, 240],
        [237, 209, 194], [247, 168, 137], [226, 105, 82], [180, 4, 38]
      ],
      rdylbu: [
        [165, 0, 38], [215, 48, 39], [244, 109, 67], [253, 174, 97],
        [254, 224, 144], [224, 243, 248], [171, 217, 233], [116, 173, 209],
        [69, 117, 180], [49, 54, 149]
      ],
      spectral: [
        [158, 1, 66], [213, 62, 79], [244, 109, 67], [253, 174, 97],
        [254, 224, 139], [230, 245, 152], [171, 221, 164], [102, 194, 165],
        [50, 136, 189], [94, 79, 162]
      ],
      ylgnbu: [
        [255, 255, 217], [237, 248, 177], [199, 233, 180], [127, 205, 187],
        [65, 182, 196], [29, 145, 192], [34, 94, 168], [37, 52, 148], [8, 29, 88]
      ],
      rocket: [
        [3, 5, 26], [48, 23, 58], [97, 31, 83], [151, 28, 91],
        [203, 27, 79], [236, 76, 62], [245, 136, 96], [246, 193, 159], [250, 235, 221]
      ],
      mako: [
        [11, 4, 5], [46, 30, 59], [65, 61, 123], [55, 101, 158],
        [52, 141, 167], [64, 183, 173], [112, 214, 178], [181, 237, 202], [222, 245, 229]
      ],
      blues: [
        [247, 251, 255], [222, 235, 247], [198, 219, 239], [158, 202, 225],
        [107, 174, 214], [66, 146, 198], [33, 113, 181], [8, 81, 156], [8, 48, 107]
      ],
      greens: [
        [247, 252, 245], [229, 245, 224], [199, 233, 192], [161, 217, 155],
        [116, 196, 118], [65, 171, 93], [35, 139, 69], [0, 109, 44], [0, 68, 27]
      ],
      reds: [
        [255, 245, 240], [254, 224, 210], [252, 187, 161], [252, 146, 114],
        [251, 106, 74], [239, 59, 44], [203, 24, 29], [165, 15, 21], [103, 0, 13]
      ],
      greys: [
        [255, 255, 255], [217, 217, 217], [150, 150, 150], [82, 82, 82], [0, 0, 0]
      ]
    }.freeze

    HEX3_RE = /\A#([0-9a-fA-F])([0-9a-fA-F])([0-9a-fA-F])\z/.freeze
    HEX6_RE = /\A#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})\z/.freeze
    HEX8_RE = /\A#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})\z/.freeze

    module_function

    def resolve(color, fallback: nil)
      return fallback if color.nil? || color == :default || color == :none || color == "none"

      case color
      when Symbol
        return SHORT_CODES[color] if SHORT_CODES.key?(color)
        return COLOR_INDEX[color] if COLOR_INDEX.key?(color)

        lower = color.to_s.downcase.to_sym
        return COLOR_INDEX[lower] if COLOR_INDEX.key?(lower)
        return EXTRA_NAMES[lower] if EXTRA_NAMES.key?(lower)

        raise InvalidColorError, "Unknown color symbol: #{color.inspect}"
      when String
        str = color.strip
        return str if str == "none" || str == "transparent"
        return str.downcase if HEX6_RE.match?(str)

        if (m = HEX3_RE.match(str))
          return "##{m[1] * 2}#{m[2] * 2}#{m[3] * 2}".downcase
        end

        if (m = HEX8_RE.match(str))
          return "##{m[1]}#{m[2]}#{m[3]}".downcase
        end

        sym = str.to_sym
        return SHORT_CODES[sym] if SHORT_CODES.key?(sym)

        lower = str.downcase.tr(" -", "_").to_sym
        return COLOR_INDEX[lower] if COLOR_INDEX.key?(lower)
        return EXTRA_NAMES[str.downcase.to_sym] if EXTRA_NAMES.key?(str.downcase.to_sym)
        return EXTRA_NAMES[lower] if EXTRA_NAMES.key?(lower)

        raise InvalidColorError, "Invalid color string: #{color.inspect}"
      else
        raise InvalidColorError, "Unsupported color type #{color.class}: #{color.inspect}"
      end
    end

    def valid?(color)
      resolve(color)
      true
    rescue InvalidColorError
      false
    end

    def hex_to_rgb(color)
      hex = resolve(color)
      m = HEX6_RE.match(hex)
      raise InvalidColorError, "Expected hex color, got #{color.inspect}" unless m

      [m[1].to_i(16), m[2].to_i(16), m[3].to_i(16)]
    end

    def rgb_to_hex(r, g, b)
      format("#%02x%02x%02x", r.round.clamp(0, 255), g.round.clamp(0, 255), b.round.clamp(0, 255))
    end

    def hex_to_rgb_float(color)
      hex_to_rgb(color).map { |c| c / 255.0 }
    end

    # Converts OKLCH (L in 0..1, C >= 0, H in degrees 0..360) to clamped sRGB `#rrggbb`.
    def oklch(lightness, chroma, hue_deg)
      l = lightness.to_f.clamp(0.0, 1.0)
      c = [chroma.to_f, 0.0].max
      h = hue_deg.to_f * Math::PI / 180.0
      a = c * Math.cos(h)
      b = c * Math.sin(h)

      # OKLab -> LMS' -> linear sRGB
      l_ = l + 0.3963377774 * a + 0.2158037573 * b
      m_ = l - 0.1055613458 * a - 0.0638541728 * b
      s_ = l - 0.0894841775 * a - 1.2914855480 * b

      l3 = l_**3
      m3 = m_**3
      s3 = s_**3

      r_lin = +4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
      g_lin = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
      b_lin = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3

      rgb_to_hex(
        linear_to_srgb(r_lin) * 255.0,
        linear_to_srgb(g_lin) * 255.0,
        linear_to_srgb(b_lin) * 255.0
      )
    end

    # Converts a color to OKLCH: [lightness 0..1, chroma, hue degrees].
    def to_oklch(color)
      r, g, b = hex_to_rgb_float(resolve(color)).map { |c| srgb_to_linear(c) }
      l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
      m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
      s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
      ll = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
      aa = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
      bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
      chroma = Math.sqrt(aa * aa + bb * bb)
      hue = (Math.atan2(bb, aa) * 180.0 / Math::PI) % 360.0
      [ll, chroma, hue]
    end

    # Generates a perceptually uniform OKLCH ramp with tapered chroma near white/black
    # (following impeccable.style colorize.md guidance).
    def oklch_ramp(hue_deg, steps: 7, light_range: 0.32..0.88, max_chroma: 0.16)
      n = [steps.to_i, 2].max
      (0...n).map do |i|
        t = i.to_f / (n - 1)
        l = light_range.begin + (light_range.end - light_range.begin) * t
        # Taper chroma smoothly near extremes so highlights/shadows stay crisp, not neon
        chroma_scale = Math.sin(l * Math::PI)**1.15
        oklch(l, max_chroma * chroma_scale, hue_deg)
      end
    end

    # Blends two colors linearly in sRGB space (`t = 0.0` -> c1, `t = 1.0` -> c2).
    def blend(c1, c2, t)
      r1, g1, b1 = hex_to_rgb(c1)
      r2, g2, b2 = hex_to_rgb(c2)
      f = t.to_f.clamp(0.0, 1.0)
      rgb_to_hex(r1 + (r2 - r1) * f, g1 + (g2 - g1) * f, b1 + (b2 - b1) * f)
    end

    # WCAG 2.1 relative luminance (0.0 black .. 1.0 white).
    def relative_luminance(color)
      r, g, b = hex_to_rgb_float(color).map { |c| srgb_to_linear(c) }
      0.2126 * r + 0.7152 * g + 0.0722 * b
    end

    def luminance(color)
      relative_luminance(color)
    end

    # WCAG 2.1 contrast ratio between foreground and background (1.0 .. 21.0).
    def contrast_ratio(fg, bg)
      l1 = relative_luminance(fg)
      l2 = relative_luminance(bg)
      lighter = [l1, l2].max
      darker = [l1, l2].min
      (lighter + 0.05) / (darker + 0.05)
    end

    def wcag_aa?(fg, bg, large: false)
      contrast_ratio(fg, bg) >= (large ? 3.0 : 4.5)
    end

    # Picks the highest-contrast readable ink on any surface color.
    #
    # With the :adaptive theme, palette colours swap to lighter variants in dark mode
    # while colormap colours do not. Text on a palette fill uses the theme's ink and
    # paper (which swap with it); text on any other fill uses fixed near-black and
    # near-white, so a heatmap cell stays readable in both modes.
    def accessible_text_on(bg, dark: nil, light: nil)
      adaptive_fill = defined?(Backends::SvgBackend::ADAPTIVE_COLOR_MAP) &&
                      Backends::SvgBackend::ADAPTIVE_COLOR_MAP.key?(resolve(bg))
      dark ||= adaptive_fill ? "#18181b" : "#141416"
      light ||= adaptive_fill ? "#faf9f6" : "#fdfdfb"
      contrast_ratio(dark, bg) >= contrast_ratio(light, bg) ? dark : light
    end

    # Samples a named colormap at normalized value t in [0.0, 1.0].
    def colormap(name, t)
      stops = COLORMAPS[name.to_sym]
      raise InvalidStyleError, "Unknown colormap #{name.inspect}. Available: #{COLORMAPS.keys.join(', ')}" unless stops

      clamped = t.to_f.clamp(0.0, 1.0)
      scaled = clamped * (stops.length - 1)
      idx = scaled.floor
      return rgb_to_hex(*stops.last) if idx >= stops.length - 1

      frac = scaled - idx
      c0 = stops[idx]
      c1 = stops[idx + 1]
      rgb_to_hex(
        c0[0] + (c1[0] - c0[0]) * frac,
        c0[1] + (c1[1] - c0[1]) * frac,
        c0[2] + (c1[2] - c0[2]) * frac
      )
    end

    # Converts sRGB color to Björn Ottosson's perceptual OKLab `[L, a, b]`.
    def rgb_to_oklab(color)
      r, g, b = hex_to_rgb_float(color).map { |c| srgb_to_linear(c) }
      l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
      m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
      s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b

      l_ = Math.cbrt(l)
      m_ = Math.cbrt(m)
      s_ = Math.cbrt(s)

      [
        0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
        1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
        0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
      ]
    end

    # Euclidean perceptual distance in OKLab space (~0.00 identical, >= 0.08 clearly distinct).
    def delta_e(c1, c2)
      l1, a1, b1 = rgb_to_oklab(c1)
      l2, a2, b2 = rgb_to_oklab(c2)
      Math.sqrt((l1 - l2)**2 + (a1 - a2)**2 + (b1 - b2)**2)
    end

    # Viénot/Machado linear-sRGB Color Vision Deficiency (CVD) simulation matrices.
    CVD_MATRICES = {
      deuteranopia: [
        [0.367322, 0.860646, -0.227968],
        [0.280085, 0.672501,  0.047413],
        [-0.011820, 0.042940, 0.968881]
      ],
      protanopia: [
        [0.152286, 1.052583, -0.204868],
        [0.114503, 0.786281,  0.099216],
        [-0.003882, -0.048116, 1.051998]
      ],
      tritanopia: [
        [1.255528, -0.076749, -0.178779],
        [-0.078411, 0.930809,  0.147602],
        [0.004733,  0.691367,  0.303900]
      ]
    }.freeze

    # Simulates how `color` appears under `:deuteranopia`, `:protanopia`, or `:tritanopia`.
    def simulate_cvd(color, type = :deuteranopia)
      mat = CVD_MATRICES[type.to_sym]
      raise InvalidStyleError, "Unknown CVD simulation type #{type.inspect}" unless mat

      r, g, b = hex_to_rgb_float(color).map { |c| srgb_to_linear(c) }
      rr = mat[0][0] * r + mat[0][1] * g + mat[0][2] * b
      gg = mat[1][0] * r + mat[1][1] * g + mat[1][2] * b
      bb = mat[2][0] * r + mat[2][1] * g + mat[2][2] * b

      rgb_to_hex(
        linear_to_srgb(rr) * 255.0,
        linear_to_srgb(gg) * 255.0,
        linear_to_srgb(bb) * 255.0
      )
    end

    # Checks whether every pair of colors remains perceptually separable under normal + CVD vision.
    def cvd_safe_palette?(colors, min_delta_e: 0.055, types: %i[deuteranopia protanopia])
      hexes = colors.map { |c| resolve(c) }.uniq
      return true if hexes.length < 2

      ([nil] + types).all? do |cvd|
        mapped = cvd ? hexes.map { |h| simulate_cvd(h, cvd) } : hexes
        mapped.combination(2).all? { |a, b| delta_e(a, b) >= min_delta_e }
      end
    end

    def srgb_to_linear(c)
      c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4
    end

    def linear_to_srgb(c)
      v = c.clamp(0.0, 1.0)
      v <= 0.0031308 ? 12.92 * v : 1.055 * (v**(1.0 / 2.4)) - 0.055
    end
  end
end
