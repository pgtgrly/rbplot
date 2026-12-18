# Changelog

All notable changes to `rbplot` are documented in this file.

## [0.1.0] - 2026-12-18

### Added
- **Zero-Dependency Core Engine**: 35+ Matplotlib-grade 2D, statistical, scientific, SaaS, polar, 3D, and animated plot types in 100% pure Ruby (no C extensions, no runtime gem dependencies).
- **6 + 1 Pluggable Backends**: Pure-Ruby `:svg`, `:pdf` (PDF 1.4 FlateDecode), `:png` (RGBA with anti-aliased vector typography), `:html` (zero-CDN interactive crosshair + legend toggles), `:terminal` (2×4 Unicode Braille + 24-bit ANSI Truecolor), `:scene_graph` (deterministic vector geometry JSON), plus optional `:gr` adapter.
- **Impeccable Design System & Color Engine**: 6 WCAG 2.1 AA verified themes (`:impeccable`, `:rails`, `:dark`, `:matplotlib`, `:publication`, `:minimal`), OKLCH color ramps, 16 colormaps, OKLab `delta_e`, and Viénot/Machado colorblind simulation (`:deuteranopia`, `:protanopia`, `:tritanopia`).
- **Agent-Native SOTA Capabilities**:
  - Declarative Chart Spec v1 (`Rbplot.from_spec`, `Rbplot.validate_spec`, `Rbplot.spec_schema`, `fig.to_spec`) with Draft 2020-12 JSON Schema and `DidYouMean` self-healing diagnostics.
  - Zero-vision-token visual craft auditor (`fig.critique` / `fig.audit`) checking 12 geometric, accessibility, baseline, density, and CVD rules, plus deterministic repair (`fig.auto_fix!`).
  - Deterministic statistical insight extraction & auto-injected WCAG `<desc>` alt-text (`fig.describe`).
  - Intent-driven auto-charting (`Rbplot.auto`) with transparent `fig.auto_rationale`.
  - Deterministic structural & RGBA pixel visual regression diffing (`Rbplot.diff`).
  - Universal AI tool schemas (`Rbplot.tool_definitions(format: :mcp | :openai | :anthropic | :gemini)`).
  - Built-in zero-dependency stdio MCP JSON-RPC 2.0 server (`rbplot mcp` / `Rbplot::MCP::Server`).
- **Rails Railtie & CLI**: 20+ ActionView / Hotwire / ActionMailer / ActionController helpers and `exe/rbplot` CLI (`version`, `demo`, `plot`, `render`, `audit`, `schema`, `mcp`).
