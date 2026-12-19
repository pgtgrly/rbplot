# frozen_string_literal: true

module Rbplot
  class Theme
    MONO = "'JetBrains Mono', 'IBM Plex Mono', 'SFMono-Regular', Menlo, Consolas, monospace"
    GROTESK = "'Helvetica Neue', Helvetica, 'Inter', Arial, sans-serif"
    SERIF = "'Iowan Old Style', 'Palatino Linotype', Palatino, Georgia, serif"
    DIDONE = "'Bodoni Moda', 'Didot', 'Bodoni 72', 'Playfair Display', Georgia, serif"
    ROUNDED = "'Nunito', 'Quicksand', 'Varela Round', 'Arial Rounded MT Bold', system-ui, sans-serif"
    CONDENSED = "'Oswald', 'Bebas Neue', 'Arial Narrow', 'Helvetica Neue Condensed', Impact, sans-serif"
    HUMANIST = "'Source Sans 3', 'Segoe UI', 'Gill Sans', Calibri, system-ui, sans-serif"
    HAND = "'Patrick Hand', 'Comic Neue', 'Segoe Print', 'Bradley Hand', cursive"

    # Design languages, not just palettes: each sets surfaces, type, grid, spines and, where
    # the style calls for it, effects drawn by Backends::Effects (outlines, offset shadows,
    # hatching, glow, wobble, textures, frames). Every one keeps text at WCAG AA contrast
    # (checked in test/test_design_styles.rb).
    #
    #   Rbplot.figure(theme: :brutalist)   Rbplot.style.use(:risograph)   theme: "synthwave"
    RAW_DESIGN_STYLES = {
      # Raw structure: monospace, black rules, square corners, a hard shadow, nothing soft.
      brutalist: {
        figure_facecolor: "#ffffff", axes_facecolor: "#ffffff", text_color: "#000000", title_color: "#000000",
        subtitle_color: "#1a1a1a", caption_color: "#1a1a1a", axis_color: "#000000", spine_color: "#000000",
        spine_width: 2.0, spines_visible: { top: true, right: true, bottom: true, left: true },
        zero_line_color: "#000000", zero_line_width: 2.0, grid_visible: false, font_family: MONO,
        title_align: :left, title_tracking: "0", title_case: :upper, title_weight: 800,
        palette: %w[#0000ff #ff0000 #000000 #00a651 #ff6600 #6600cc], line_width: 2.6, legend_style: :top_inline,
        legend_facecolor: "#ffffff", legend_edgecolor: "#000000", area_gradient: false,
        effects: { outline: { color: "#000000", width: 2.0 }, shadow: { dx: 5, dy: 5, color: "#000000" }, radius: 0.0,
                   frame: { color: "#000000", width: 3.0, inset: 4.0 } }
      },
      # Neo-brutalism: the same hard edges with candy fills and rounded corners.
      neo_brutalist: {
        figure_facecolor: "#fff4e0", axes_facecolor: "#fff4e0", text_color: "#111111", title_color: "#111111",
        subtitle_color: "#2b2b2b", caption_color: "#2b2b2b", axis_color: "#111111", spine_color: "#111111",
        spine_width: 2.0, grid_color: "#ead9b8", font_family: GROTESK, title_weight: 800,
        palette: %w[#ffd23f #ff6b6b #3bceac #5e60ce #f78c3b #0ead69], line_width: 3.0, area_gradient: false,
        legend_facecolor: "#fff4e0", legend_edgecolor: "#111111",
        effects: { outline: { color: "#111111", width: 2.2 }, shadow: { dx: 4, dy: 4, color: "#111111" }, radius: 6.0,
                   shadow_lines: true }
      },
      # Punk zine: photocopied newsprint, ransom-note shouting, tilted headline, hatched ink.
      punk: {
        figure_facecolor: "#f1eee4", axes_facecolor: "#f1eee4", text_color: "#0a0a0a", title_color: "#0a0a0a",
        subtitle_color: "#1f1f1f", caption_color: "#1f1f1f", axis_color: "#0a0a0a", spine_color: "#0a0a0a",
        spine_width: 2.4, zero_line_color: "#0a0a0a", zero_line_width: 2.4, grid_visible: false,
        font_family: CONDENSED, title_size: 22.0, suptitle_size: 26.0, title_case: :upper, title_weight: 900,
        title_rotate: -2.5, title_tracking: "0.02em",
        palette: %w[#e4006d #0a0a0a #c8a600 #1d4ed8 #e85d04 #6b7280], line_width: 3.2, area_gradient: false,
        legend_facecolor: "#f1eee4", legend_edgecolor: "#0a0a0a",
        effects: { outline: { color: "#0a0a0a", width: 2.2 }, hatch: { spacing: 5.0, color: "#0a0a0a", width: 1.0, alpha: 0.35 },
                   sketch: { amplitude: 1.6 }, texture: :grain, texture_alpha: 0.22, radius: 0.0 }
      },
      # Boho: warm earth and botanical tones, soft corners, airy dotted grid, serif type.
      boho: {
        figure_facecolor: "#f6eee3", axes_facecolor: "#f6eee3", text_color: "#4a3426", title_color: "#3b2a1e",
        subtitle_color: "#6b4f3a", caption_color: "#6b4f3a", axis_color: "#6b4f3a", spine_color: "#c9b49b",
        grid_color: "#dcc9b0", grid_dasharray: "1,5", grid_width: 1.1, font_family: SERIF, title_weight: 600,
        title_tracking: "0.01em",
        palette: %w[#b5532c #8a8f4a #c28a2c #9c5b6b #4f6d5f #7a4a2b], line_width: 2.6, marker_size: 5.0,
        legend_facecolor: "#f6eee3", legend_edgecolor: "#dcc9b0",
        effects: { radius: 10.0, texture: :grain, texture_color: "#8a6a4f", texture_alpha: 0.10 }
      },
      # International Typographic Style: grotesque type, strict grid, black and signal red.
      swiss: {
        figure_facecolor: "#ffffff", axes_facecolor: "#ffffff", text_color: "#111111", title_color: "#000000",
        subtitle_color: "#3a3a3a", caption_color: "#3a3a3a", axis_color: "#111111", spine_color: "#000000",
        spine_width: 1.2, grid_color: "#e6e6e6", grid_width: 0.8, grid_axis: :both, font_family: GROTESK,
        title_size: 18.0, title_weight: 700, title_tracking: "-0.03em",
        palette: %w[#e30613 #000000 #8c8c8c #005ca9 #f4a000 #4d4d4d], line_width: 2.4, area_gradient: false,
        effects: { radius: 0.0 }
      },
      # Bauhaus: primary colours, geometry, a heavy frame and confident sans type.
      bauhaus: {
        figure_facecolor: "#f2ead8", axes_facecolor: "#f2ead8", text_color: "#151515", title_color: "#151515",
        subtitle_color: "#2e2e2e", caption_color: "#2e2e2e", axis_color: "#151515", spine_color: "#151515",
        spine_width: 2.0, grid_visible: false, font_family: GROTESK, title_case: :upper, title_weight: 800,
        title_tracking: "0.08em",
        palette: %w[#c8102e #1f3b8f #e0a800 #151515 #2e8b57 #7a5c3e], line_width: 3.0, area_gradient: false,
        legend_facecolor: "#f2ead8", legend_edgecolor: "#151515",
        effects: { radius: 0.0, outline: { color: "#151515", width: 1.6 }, frame: { color: "#151515", width: 5.0, inset: 0.0 } }
      },
      # Memphis: 1980s pattern-and-pop, black outlines, confetti dots.
      memphis: {
        figure_facecolor: "#fffaf0", axes_facecolor: "#fffaf0", text_color: "#1b1b1b", title_color: "#1b1b1b",
        subtitle_color: "#333333", caption_color: "#333333", axis_color: "#1b1b1b", spine_color: "#1b1b1b",
        spine_width: 2.0, grid_visible: false, font_family: ROUNDED, title_weight: 800,
        palette: %w[#ff4f9a #00a6a6 #f6c000 #7b4cff #ff7a00 #1b1b1b], line_width: 3.2, area_gradient: false,
        effects: { outline: { color: "#1b1b1b", width: 2.0 }, radius: 3.0, texture: :dots, texture_color: "#ff4f9a", texture_alpha: 0.22,
                   shadow: { dx: 3, dy: 3, color: "#00a6a6" } }
      },
      # Art deco: black lacquer, gold rules, Didone capitals with wide tracking, centred.
      art_deco: {
        figure_facecolor: "#111111", axes_facecolor: "#111111", text_color: "#e8dcc0", title_color: "#e0c27a",
        subtitle_color: "#cdbd98", caption_color: "#cdbd98", axis_color: "#cdbd98", spine_color: "#b8973f",
        spine_width: 1.0, zero_line_color: "#b8973f", grid_color: "#2b2617", font_family: DIDONE, title_align: :center,
        title_case: :upper, title_weight: 500, title_tracking: "0.2em",
        palette: %w[#d4af37 #2e8b77 #e8dcc0 #a8423d #6c8ebf #b07d4f], line_width: 1.8, area_gradient: false,
        legend_facecolor: "#111111", legend_edgecolor: "#b8973f", minor_grid_color: "#1c1a12",
        effects: { radius: 0.0, frame: { color: "#b8973f", width: 1.2, inset: 8.0 } }
      },
      # Synthwave: night sky, neon lines with a glow, scanlines.
      synthwave: {
        figure_facecolor: "#1a1033", axes_facecolor: "#1a1033", text_color: "#e9ddff", title_color: "#ffe1f4",
        subtitle_color: "#cbb7ef", caption_color: "#cbb7ef", axis_color: "#cbb7ef", spine_color: "#7a3fa0",
        zero_line_color: "#a05ad0", grid_color: "#3b2160", grid_axis: :both, font_family: CONDENSED,
        title_case: :upper, title_tracking: "0.12em",
        palette: %w[#ff3cac #2bd2ff #ffb86c #b4ff6b #c77dff #ff6e6e], line_width: 2.6, area_gradient: true,
        legend_facecolor: "#1a1033", legend_edgecolor: "#7a3fa0", minor_grid_color: "#25163f",
        effects: { glow: { width: 4.5, alpha: 0.22 }, texture: :scanlines, texture_color: "#000000", texture_alpha: 0.18, radius: 2.0 }
      },
      # Terminal: phosphor green on black, monospace, lowercase, scanlines.
      terminal: {
        figure_facecolor: "#0b0f0b", axes_facecolor: "#0b0f0b", text_color: "#9dff9d", title_color: "#c8ffc8",
        subtitle_color: "#7fd77f", caption_color: "#7fd77f", axis_color: "#7fd77f", spine_color: "#2f6b2f",
        zero_line_color: "#3f8f3f", grid_color: "#163016", grid_dasharray: "2,4", font_family: MONO,
        title_case: :lower, title_weight: 700, title_tracking: "0",
        palette: %w[#33ff66 #ffb000 #00e5ff #ff5f87 #d7ff5f #b0b0ff], line_width: 1.8, area_gradient: false,
        legend_facecolor: "#0b0f0b", legend_edgecolor: "#2f6b2f", minor_grid_color: "#0f200f",
        effects: { glow: { width: 3.5, alpha: 0.16 }, texture: :scanlines, texture_color: "#000000", texture_alpha: 0.35, radius: 0.0 }
      },
      # Newsprint: grey paper, black ink, serif headlines, one red accent.
      newsprint: {
        figure_facecolor: "#f3f0e8", axes_facecolor: "#f3f0e8", text_color: "#1c1c1c", title_color: "#0f0f0f",
        subtitle_color: "#3d3d3d", caption_color: "#4a4a4a", axis_color: "#3d3d3d", spine_color: "#1c1c1c",
        grid_color: "#d8d3c7", font_family: SERIF, title_size: 18.0, title_weight: 700, title_tracking: "-0.01em",
        palette: %w[#1c1c1c #b3261e #6b6b6b #2f5d8c #9a7b2f #4f7a4a], line_width: 2.0, area_gradient: false,
        effects: { texture: :grain, texture_alpha: 0.08, radius: 0.0 }
      },
      # Blueprint: white technical lines on drafting blue, grid paper, outlined hatched bars.
      blueprint: {
        figure_facecolor: "#0f3d7a", axes_facecolor: "#0f3d7a", text_color: "#e8f1ff", title_color: "#ffffff",
        subtitle_color: "#c9dcf7", caption_color: "#c9dcf7", axis_color: "#c9dcf7", spine_color: "#c9dcf7",
        zero_line_color: "#ffffff", grid_visible: false, font_family: MONO, title_case: :upper, title_tracking: "0.1em",
        palette: %w[#ffffff #9fd3ff #ffd479 #ff9f9f #b8ffcf #d9b8ff], line_width: 1.6, area_gradient: false,
        legend_facecolor: "#0f3d7a", legend_edgecolor: "#c9dcf7",
        effects: { texture: :grid_paper, texture_color: "#ffffff", texture_alpha: 0.12, outline: { color: "#ffffff", width: 1.2 },
                   hatch: { spacing: 4.0, color: "#ffffff", width: 0.7, alpha: 0.5 }, radius: 0.0 }
      },
      # Risograph: fluorescent spot inks on cream, multiply-style overlaps, misregistration.
      risograph: {
        figure_facecolor: "#f7f2e7", axes_facecolor: "#f7f2e7", text_color: "#1d2b53", title_color: "#1d2b53",
        subtitle_color: "#33406a", caption_color: "#33406a", axis_color: "#33406a", spine_color: "#1d2b53",
        grid_visible: false, font_family: GROTESK, title_weight: 800,
        palette: %w[#ff48b0 #0078bf #00a95c #ffb511 #765ba7 #ff6c2f], line_width: 3.0, area_gradient: false,
        effects: { shadow: { dx: 2.5, dy: -2, color: "#0078bf", alpha: 0.45 }, texture: :halftone, texture_color: "#ff48b0",
                   texture_alpha: 0.10, radius: 0.0, shadow_lines: true }
      },
      # Wabi-sabi: sumi ink on washi, muted earth, quiet type, plenty of space, no grid.
      wabi_sabi: {
        figure_facecolor: "#f3efe6", axes_facecolor: "#f3efe6", text_color: "#3a3631", title_color: "#2b2825",
        subtitle_color: "#5d574f", caption_color: "#5d574f", axis_color: "#5d574f", spine_color: "#b7ad9e",
        spine_width: 0.6, grid_visible: false, font_family: SERIF, title_weight: 500, title_tracking: "0.04em",
        palette: %w[#2b2825 #a85d4a #4a6a8a #c49a3a #5d7a6e #8c6a4f], line_width: 1.6, area_gradient: false,
        effects: { radius: 1.0, sketch: { amplitude: 0.6 }, texture: :grain, texture_color: "#6b5d4b", texture_alpha: 0.08 }
      },
      # Y2K: chrome lavender, bubble corners, icy pinks and blues.
      y2k: {
        figure_facecolor: "#eef0ff", axes_facecolor: "#eef0ff", text_color: "#2a2a5a", title_color: "#1d1d4f",
        subtitle_color: "#4b4b7a", caption_color: "#4b4b7a", axis_color: "#4b4b7a", spine_color: "#a6a8d8",
        grid_color: "#d9dcff", font_family: ROUNDED, title_weight: 800, title_tracking: "0.01em",
        palette: %w[#ff4fd8 #2f7dff #00b3a1 #9b5cff #ff8a3d #00a3ff], line_width: 3.0, marker_size: 5.5,
        effects: { radius: 14.0, outline: { color: "#ffffff", width: 1.6 }, shadow: { dx: 0, dy: 3, color: "#7b7fd6", alpha: 0.35 } }
      },
      # Cyberpunk: black asphalt, hazard yellow and neon magenta, glow, hard edges.
      cyberpunk: {
        figure_facecolor: "#0d0d12", axes_facecolor: "#0d0d12", text_color: "#e6e6f0", title_color: "#fcee0a",
        subtitle_color: "#b8b8c8", caption_color: "#b8b8c8", axis_color: "#b8b8c8", spine_color: "#fcee0a",
        spine_width: 1.4, zero_line_color: "#fcee0a", grid_color: "#1f1f2b", font_family: MONO, title_case: :upper,
        title_tracking: "0.08em",
        palette: %w[#fcee0a #00f0ff #ff2a6d #05ffa1 #b967ff #ff8c00], line_width: 2.2, area_gradient: false,
        legend_facecolor: "#0d0d12", legend_edgecolor: "#fcee0a", minor_grid_color: "#16161f",
        effects: { glow: { width: 4.0, alpha: 0.2 }, radius: 0.0, frame: { color: "#fcee0a", width: 1.5, inset: 6.0 } }
      },
      # Nordic: pale and airy, muted pastels, thin lines, rounded corners.
      nordic: {
        figure_facecolor: "#fbfbf9", axes_facecolor: "#fbfbf9", text_color: "#34393f", title_color: "#23272b",
        subtitle_color: "#5b636b", caption_color: "#5b636b", axis_color: "#5b636b", spine_color: "#d3d6d9",
        grid_color: "#ecedee", font_family: HUMANIST, title_weight: 600,
        palette: %w[#4f7194 #c97b63 #3e6b55 #c9a35a #8e7aa8 #6f8f9b], line_width: 2.0,
        effects: { radius: 5.0 }
      },
      # Seventies: brown, orange, mustard and avocado on cream; chunky rounded shapes.
      retro70s: {
        figure_facecolor: "#f5e9d0", axes_facecolor: "#f5e9d0", text_color: "#4a2c17", title_color: "#3d230f",
        subtitle_color: "#6b4426", caption_color: "#6b4426", axis_color: "#6b4426", spine_color: "#c9a77a",
        grid_color: "#e6d3ad", font_family: SERIF, title_size: 18.0, title_weight: 900,
        palette: %w[#b84a12 #2b7a8a #e0b13a #4a2a12 #7a3a7a #6b8e23], line_width: 3.4,
        effects: { radius: 9.0, shadow: { dx: 0, dy: 3, color: "#8b4513", alpha: 0.35 } }
      },
      # Kawaii: pastel candy, bubble corners, dotted paper, rounded type.
      kawaii: {
        figure_facecolor: "#fff4f8", axes_facecolor: "#fff4f8", text_color: "#5a3d55", title_color: "#4a2f45",
        subtitle_color: "#7a5a74", caption_color: "#7a5a74", axis_color: "#7a5a74", spine_color: "#f2c6da",
        grid_color: "#f8dbe7", grid_dasharray: "2,4", font_family: ROUNDED, title_weight: 800,
        palette: %w[#e05a9a #3aa0d8 #8bc34a #9c6ade #f08a24 #26a69a], line_width: 3.0, marker_size: 6.0,
        effects: { radius: 16.0, outline: { color: "#5a3d55", width: 1.4 }, texture: :dots, texture_color: "#e05a9a", texture_alpha: 0.12 }
      },
      # Noir: black, white and grey, one red; high contrast, serif, no ornament.
      noir: {
        figure_facecolor: "#0c0c0c", axes_facecolor: "#0c0c0c", text_color: "#e8e8e8", title_color: "#ffffff",
        subtitle_color: "#b5b5b5", caption_color: "#b5b5b5", axis_color: "#b5b5b5", spine_color: "#555555",
        zero_line_color: "#e8e8e8", grid_color: "#222222", font_family: DIDONE, title_weight: 700, title_tracking: "0.02em",
        palette: %w[#e8e8e8 #d0021b #8a8a8a #5a5a5a #bdbdbd #a3a3a3], line_width: 2.2, area_gradient: false,
        legend_facecolor: "#0c0c0c", legend_edgecolor: "#555555", minor_grid_color: "#161616",
        effects: { texture: :grain, texture_color: "#ffffff", texture_alpha: 0.06, radius: 0.0 }
      },
      # Academic journal: white, full box, serif, greyscale-safe with hatching for print.
      academic: {
        figure_facecolor: "#ffffff", axes_facecolor: "#ffffff", text_color: "#111111", title_color: "#000000",
        subtitle_color: "#333333", caption_color: "#333333", axis_color: "#111111", spine_color: "#111111",
        spine_width: 0.8, spines_visible: { top: true, right: true, bottom: true, left: true }, grid_visible: false,
        font_family: "'Times New Roman', 'Nimbus Roman', 'STIX Two Text', Times, serif", title_size: 13.0,
        title_align: :center, title_weight: 700, title_tracking: "0",
        palette: %w[#000000 #555555 #999999 #1f4e79 #7f2704 #2b6a2b], line_width: 1.4, area_gradient: false,
        effects: { outline: { color: "#000000", width: 0.8 }, hatch: { spacing: 4.0, color: "#000000", width: 0.6, alpha: 0.45 }, radius: 0.0 }
      },
      # Sketchbook: hand-drawn wobble, handwriting type, pencil on paper.
      sketch: {
        figure_facecolor: "#fdfcf7", axes_facecolor: "#fdfcf7", text_color: "#2d2d2d", title_color: "#1f1f1f",
        subtitle_color: "#454545", caption_color: "#454545", axis_color: "#454545", spine_color: "#2d2d2d",
        spine_width: 1.4, grid_color: "#e8e4d8", grid_dasharray: "3,4", font_family: HAND, title_size: 19.0,
        title_weight: 700, title_rotate: -1.0,
        palette: %w[#1f6fb2 #d1495b #2a9d8f #e9a03b #6a4c93 #3d3d3d], line_width: 2.2, area_gradient: false,
        effects: { sketch: { amplitude: 1.8 }, outline: { color: "#2d2d2d", width: 1.4 },
                   hatch: { spacing: 6.0, color: "#2d2d2d", width: 0.8, alpha: 0.3 }, radius: 0.0, texture: :grain, texture_alpha: 0.07 }
      },
      # Botanical: herbarium greens and pressed-flower pinks on linen.
      botanical: {
        figure_facecolor: "#f4f1e6", axes_facecolor: "#f4f1e6", text_color: "#2f3b2b", title_color: "#24301f",
        subtitle_color: "#4c5a45", caption_color: "#4c5a45", axis_color: "#4c5a45", spine_color: "#b8b49c",
        grid_color: "#e1dcc6", font_family: SERIF, title_weight: 600, title_tracking: "0.02em",
        palette: %w[#3f6b3a #b0527a #8a9a3b #c98a2e #5a7f9a #7d5a3c], line_width: 2.2,
        effects: { radius: 7.0, texture: :grain, texture_color: "#5c6b3c", texture_alpha: 0.08 }
      },
      # Monochrome: one ink, many tints; for print and for calm.
      monochrome: {
        figure_facecolor: "#ffffff", axes_facecolor: "#ffffff", text_color: "#1f2937", title_color: "#111827",
        subtitle_color: "#4b5563", caption_color: "#4b5563", axis_color: "#4b5563", spine_color: "#9ca3af",
        grid_color: "#eef0f3", font_family: HUMANIST, title_weight: 700,
        palette: %w[#1e3a5f #3d6a99 #7aa1c9 #b5cbe2 #0f1f33 #5b84b0], line_width: 2.2,
        effects: { radius: 2.0 }
      }
    }.freeze

    # Moves a colour's OKLCH lightness away from the background, keeping hue and chroma,
    # until it reaches `min` contrast (WCAG 1.4.11 asks 3:1 for chart marks).
    def self.with_contrast(color, bg, min)
      return color if Color.contrast_ratio(color, bg) >= min

      l, c, h = Color.to_oklch(color)
      darker = Color.relative_luminance(bg) > 0.4
      40.times do
        l += darker ? -0.012 : 0.012
        candidate = Color.oklch(l.clamp(0.0, 1.0), c, h)
        return candidate if Color.contrast_ratio(candidate, bg) >= min
      end
      Color.oklch(l.clamp(0.0, 1.0), c, h)
    end

    # Each style's palette, ordered so the first colours stay distinguishable with colour
    # blindness, and (unless marks carry an ink outline) at 3:1 against the background.
    DESIGN_STYLES = RAW_DESIGN_STYLES.to_h do |name, cfg|
      outlined = cfg.dig(:effects, :outline)
      pal = cfg[:palette].map { |col| outlined ? col : with_contrast(col, cfg[:figure_facecolor], 3.0) }
      [name, cfg.merge(palette: cvd_order(pal).freeze).freeze]
    end.freeze

    def self.design_styles
      DESIGN_STYLES.keys
    end
  end
end
