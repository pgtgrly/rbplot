# PRODUCT.md — Rbplot

## Product Purpose
Rbplot is a zero-dependency, publication-grade plotting library built natively for **Ruby and Rails**. It brings Matplotlib's complete 2D object-oriented architecture (`Figure`, `Axes`, `GridSpec`, `Scale`, `Ticker`, `Artist`, `Pyplot`) together with **Impeccable editorial visual defaults** and **multi-backend output** (`SVG`, `PDF`, `PNG`, interactive `HTML`, Braille `Terminal`, and `SceneGraph JSON`) — without requiring Python, Node.js, headless Chromium, or ImageMagick.

## Audience & Jobs to Be Done
1. **Rails Engineers (Operate mode)**: Render deterministic, fast charts inside ERB/ViewComponent/Hotwire views, ActionMailer emails (`to_png` / `to_data_uri`), scheduled PDF reports (`save("report.pdf")`), ActiveStorage jobs, and `rails console` (`to_terminal`).
2. **Data & Analytics Engineers in Ruby (Read / Experience mode)**: Create publication-ready statistical, scientific, and financial plots (contours, violins, KDE, hexbin, boxplots, candlesticks, polar charts, regression bands, error bars, heatmaps) with a single `gem "rbplot"`.
3. **AI Coding Agents**: Generate reliable, accessible, publication-grade visualizations via a predictable Ruby API documented in `llms.txt` instead of hand-coding fragile SVG coordinates.

## Non-Negotiable Constraints
- **Zero mandatory runtime dependencies**: `:svg`, `:pdf`, `:png`, `:html`, and `:terminal` backends run purely on the Ruby 3.1+ standard library.
- **Impeccable visual craft by default**: Every default chart must look like editorial publication work (*Financial Times*, *The Economist*, *Our World in Data*) — never generic AI-slop purple-on-slate or cramped 2003 chart defaults.
- **Deterministic & safe**: Strict XML escaping against XSS, unique `<defs>` IDs per chart on multi-chart Rails pages, WCAG AA contrast across all themes, no crashes on degenerate data (`min == max`, empty arrays, NaNs, negative log inputs).
- **Pure Ruby only**: No C extensions and no native-library backends. Faster paths may shell out to an optional system tool (`rsvg-convert`) but must always fall back to pure Ruby.
