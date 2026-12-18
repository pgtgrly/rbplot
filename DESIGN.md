# DESIGN.md — Rbplot Visual & Data-Visualization System

Grounded in [impeccable.style](https://impeccable.style/) craft principles adapted specifically for analytical data visualization.

## Visual Philosophy
Charts are **reading instruments**, not decorative widgets. Data carries the ink; chrome recedes. Every pixel of axis line, gridline, label, and color earns its place by making the numbers faster to compare and harder to misread.

## Typography System
- **Editorial Default (`:impeccable` / `:default`)**: Clean humanist/grotesk sans with strict optical hierarchy and `font-variant-numeric: tabular-nums` on every tick, value label, colorbar tick, and heatmap cell so digits align vertically.
- **Role Hierarchy**:
  - **Title**: Left-aligned with the figure margin (not awkwardly centered over the offset plot box), `16px`, weight `700`, tight tracking (`-0.02em`), strong primary ink.
  - **Subtitle**: Left-aligned immediately beneath the title (`12px`, weight `400`, muted secondary ink) — explains units, scope, or takeaway so y-axis labels can often be dropped or kept crisp.
  - **Axis Labels**: `11.5px`, weight `500`, secondary ink.
  - **Tick Labels**: `10.5px`, weight `400`, `tabular-nums`, muted ink with guaranteed `>= 4.5:1` contrast against canvas background.
  - **Source / Caption Footer**: Bottom-left `9.5px`, muted ink (`>= 4.5:1` contrast) for attribution and sample sizes.
  - **Math & Units**: Inline superscripts (`10^3`, `R^2`), subscripts (`CO_2`, `p_99`), and Greek symbols (`\alpha`, `\sigma`, `\mu`, `\pm`, `\Delta`) render natively via `<tspan>` / Unicode across backends.

## Color & Contrast Law
- **No AI-slop defaults**: No generic Tailwind indigo-violet gradients (`#4f46e5` / `#7c3aed`) as the default look, no washed-out gray text on colored surfaces, no pure `#000000` on pure `#ffffff` glare.
- **OKLCH Perceptual Palettes**: Built-in series palettes are derived in OKLCH space with controlled lightness and chroma so every series has equal visual weight and remains distinguishable under deuteranopia/protanopia.
- **Flagship Editorial Palette (`:impeccable` / `:default`)**:
  - Ground: Warm Alabaster `#faf9f6` | Plot Surface: `#faf9f6` (seamless, zero nested box!)
  - Primary Ink: Deep Charcoal `#18181b` (contrast `> 16:1`)
  - Secondary Ink: Warm Slate `#52525b` (contrast `> 7.0:1`)
  - Hairline Grid: `#e4e2dc` (horizontal only by default, `0.75px` solid)
  - Zero Baseline: `#71717a` (`1.0px`)
  - Series Cycle (high-contrast editorial): Deep Teal `#0f766e`, Terracotta Vermilion `#c2410c`, Cobalt `#1d4ed8`, Ochre Amber `#b45309`, Plum `#7e22ce`, Forest `#15803d`, Crimson `#be123c`, Steel `#475569`
- **Dark Mode (`:dark`)**: Explicitly composed obsidian elevation (`#111318` canvas, `#171a21` plot surface, `#e5e7eb` primary ink, `#9ca3af` muted ink `>= 6.5:1`, OKLCH-lifted desaturated accents, bumped stroke readability) — never a mechanical inversion of light mode.
- **WCAG AA Verification**: Every theme's `text_color`, `title_color`, and `axis_color` against `figure_facecolor` and `axes_facecolor` MUST pass `>= 4.5:1` contrast, verified automatically in the test suite via `Rbplot::Color.contrast_ratio`.
- **Non-Color Redundancy**: Multi-series plots combine color with marker shapes, line dash styles, and optional **direct end-of-line labels** (`direct_labels: true`) with collision avoidance.

## Spatial & Chrome Rules
- **Data-Ink Discipline**: Top and right spines off by default (except `:matplotlib` theme), horizontal-only subtle gridlines for vertical comparison charts, clean zero-line anchoring for bars/areas.
- **Generous Optical Breathing Room**: More space above titles and between subplots than between a title and its subtitle (`spacing rhythm`).
- **No Nested Chrome**: No heavy bordered boxes around legends unless explicitly requested (`frame: false` top-aligned horizontal legend or direct series labels by default on `:impeccable` and `:rails` themes).
- **Anti-Slop Showcase Rules**: Documentation galleries and HTML dashboards must avoid nested cards-in-cards, eyebrow kickers above every heading, numbered `01 / 02 / 03` markers, pure-decorative gradients, and fake KPI metric boxes.
