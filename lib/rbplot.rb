# frozen_string_literal: true

require_relative "rbplot/native"
require_relative "rbplot/version"
require_relative "rbplot/errors"
require_relative "rbplot/deprecation"
require_relative "rbplot/html_safety"
require_relative "rbplot/color"
require_relative "rbplot/theme"
require_relative "rbplot/theme_styles" # after theme.rb: it uses Theme.cvd_order at load
require_relative "rbplot/mathtext"
require_relative "rbplot/text_metrics"
require_relative "rbplot/fonts"
require_relative "rbplot/raster"
require_relative "rbplot/scale"
require_relative "rbplot/ticker"
require_relative "rbplot/data"
require_relative "rbplot/stats"
require_relative "rbplot/layout"
require_relative "rbplot/layout/repel"
require_relative "rbplot/history"
require_relative "rbplot/artist/base"
require_relative "rbplot/artist/primitives"
require_relative "rbplot/artist/advanced_primitives"
require_relative "rbplot/artist/saas_primitives"
require_relative "rbplot/artist/modern_primitives"
require_relative "rbplot/artist/statistical_extras"
require_relative "rbplot/artist/projection_3d"
require_relative "rbplot/artist/axes"
require_relative "rbplot/artist/figure"
require_relative "rbplot/extensions"
require_relative "rbplot/sparkline"
require_relative "rbplot/sentence"
require_relative "rbplot/responsive"
require_relative "rbplot/seaborn"
require_relative "rbplot/facet"
require_relative "rbplot/grammar"
require_relative "rbplot/dashboard"
require_relative "rbplot/report"
require_relative "rbplot/animation"
require_relative "rbplot/transition"
require_relative "rbplot/pyplot"
require_relative "rbplot/notebook"
require_relative "rbplot/backends/base"
require_relative "rbplot/backends/svg_backend"
require_relative "rbplot/backends/pdf_backend"
require_relative "rbplot/backends/png_backend"
require_relative "rbplot/backends/html_backend"
require_relative "rbplot/backends/webgl_backend"
require_relative "rbplot/backends/streaming_svg_backend"
require_relative "rbplot/backends/terminal_backend"
require_relative "rbplot/backends/scene_graph_backend"
require_relative "rbplot/backends/effects"
require_relative "rbplot/agent/critique"
require_relative "rbplot/agent/describe"
require_relative "rbplot/agent/ask"
require_relative "rbplot/agent/image_spec"
require_relative "rbplot/agent/vision"
require_relative "rbplot/agent/accessibility"
require_relative "rbplot/agent/spec"
require_relative "rbplot/agent/auto"
require_relative "rbplot/agent/patch"
require_relative "rbplot/agent/polish"
require_relative "rbplot/agent/json_patch"
require_relative "rbplot/agent/vega_lite"
require_relative "rbplot/translate/python"
require_relative "rbplot/agent/snapshot"
require_relative "rbplot/agent/critic"
require_relative "rbplot/agent/verify"
require_relative "rbplot/agent/recommend"
require_relative "rbplot/agent/tools"
require_relative "rbplot/integrations/ruby_llm"
require_relative "rbplot/integrations/dataframe"
require_relative "rbplot/mcp/server"
require_relative "rbplot/live"
require_relative "rbplot/sql"
require_relative "rbplot/sources"
require_relative "rbplot/fiscal"
require_relative "rbplot/catalog"
require_relative "rbplot/share"
require_relative "rbplot/design_tokens"
require_relative "rbplot/story"
require_relative "rbplot/rails/helpers"
require_relative "rbplot/rails/controller_helpers"
require_relative "rbplot/rails/components"
require_relative "rbplot/rails/railtie"

module Rbplot
  # Top-level convenience shortcut matching Matplotlib's `plt.subplots`.
  def self.subplots(nrows = 1, ncols = 1, **opts, &block)
    Figure.subplots(nrows, ncols, **opts, &block)
  end

  # Top-level convenience shortcut for creating a Figure.
  def self.figure(**opts, &block)
    fig = Figure.new(**opts)
    yield(fig) if block
    fig
  end

  # Minimalist inline sparkline helper (`Rbplot.sparkline(values, smooth: true).to_svg`).
  def self.sparkline(values, **opts)
    Sparkline.new(values, **opts)
  end

  # Seaborn-style bivariate joint distribution + marginal KDEs.
  def self.jointplot(x_or_data, y = nil, **opts)
    Seaborn.jointplot(x_or_data, y, **opts)
  end

  # Seaborn-style N x N pairwise scatter + diagonal KDE matrix.
  def self.pairplot(data, **opts)
    Seaborn.pairplot(data, **opts)
  end

  # Small multiples / facet grid (`Rbplot.facet(df, col: :region, kind: :line, x: :month, y: :mrr)`).
  def self.facet(data, **opts, &block)
    FacetGrid.build(data, **opts, &block)
  end

  # Explicit Channel-Based Grammar of Graphics (`Rbplot.grammar(rows).mark(:bar).encode(x: :day, y: :sales)`).
  def self.grammar(data, **opts)
    Grammar.new(data, **opts)
  end

  # Zero-CDN Mosaic-style client-side cross-filtering interactive dashboard (`Rbplot.dashboard(rows) { |d| ... }`).
  def self.dashboard(data, **opts, &block)
    dash = Dashboard.new(data, **opts)
    yield(dash) if block
    dash
  end

  # Pure-Ruby CSS SVG / GIF89a animation builder.
  def self.animate(frames:, fps: 8, **opts, &block)
    Animation.new(frames: frames, fps: fps, **opts, &block)
  end

  # Style manager matching Matplotlib's `plt.style` (`Rbplot.style.use(:dark)`, `Rbplot.style.context(:dark) { ... }`).
  def self.style
    Style
  end

  # --- Chart Spec and agent APIs ---

  # Compiles a declarative Chart Spec v1 (Hash or JSON string) into a full `Rbplot::Figure`.
  #
  # Specs often come from people or language models, so by default a spec cannot make rbplot
  # read local files: maps must be bundled names, names your app registered with
  # Rbplot::Geo.register, or inline GeoJSON. Pass `allow_files: true` for specs you wrote.
  def self.from_spec(spec, validate: true, allow_files: false)
    Agent::Spec.from_spec(spec, validate: validate, allow_files: allow_files)
  end

  # Validates a Chart Spec v1 Hash/JSON and returns structured diagnostics with DidYouMean suggestions.
  def self.validate_spec(spec)
    Agent::Spec.validate(spec)
  end

  # Returns the Draft 2020-12 JSON Schema for Chart Spec v1 (for structured LLM outputs & MCP).
  def self.spec_schema
    Agent::Spec.schema
  end

  # Smart intent-driven auto-charting: profiles raw Ruby/Rails/CSV/JSON data and builds a polished Figure.
  def self.auto(data, **opts)
    Agent::Auto.build(data, **opts)
  end

  class << self
    alias smart_plot auto
  end

  # Deterministic structural & optional pixel-level visual regression diff between two Figures.
  def self.diff(fig_a, fig_b, **opts)
    Agent::Snapshot.diff(fig_a, fig_b, **opts)
  end

  # Universal tool schema definitions (`:mcp`, `:openai`, `:anthropic`, `:gemini`) for agent frameworks.
  def self.tool_definitions(format: :mcp)
    Agent::Tools.definitions(format: format)
  end

  # Unified agent tool execution dispatcher (`rbplot_render`, `rbplot_auto_plot`, `rbplot_critique`, ...).
  def self.execute_tool(name, arguments = {})
    Agent::Tools.execute(name, arguments)
  end

  # Native `ruby_llm` v2.0 tool bridge (`chat.with_tools(*Rbplot.ruby_llm_tools)`).
  def self.ruby_llm_tools(**opts)
    Integrations::RubyLLM.tools(**opts)
  end

  # Builds a zero-dependency stdio MCP server instance (`Rbplot.mcp_server.run`).
  def self.mcp_server(**opts)
    MCP::Server.new(**opts)
  end
end

Rbplot::Native.load!
