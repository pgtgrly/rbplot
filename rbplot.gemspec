# frozen_string_literal: true

require_relative "lib/rbplot/version"

Gem::Specification.new do |spec|
  spec.name          = "rbplot"
  spec.version       = Rbplot::VERSION
  spec.authors       = ["Pranav Garg"]
  spec.email         = ["pgtgrly@users.noreply.github.com"]

  spec.summary       = "SOTA agent-native, Matplotlib-grade, zero-dependency plotting library for Ruby & Rails."
  spec.description   = <<~DESC.tr("\n", " ").strip
    rbplot is an agent-native plotting library for Ruby and Rails with zero runtime
    dependencies and zero C extensions. Features 40+ 2D/3D/statistical/SaaS plot types, 6 pure-Ruby
    backends (SVG, PDF 1.4, RGBA PNG, interactive HTML, Unicode Braille terminal, SceneGraph JSON),
    WCAG AA Impeccable themes, declarative JSON Chart Spec + JSON Schema, zero-vision-token visual
    critique & auto-fix, statistical insight extraction, intent-driven auto-charting, deterministic
    snapshot diffing, Rails Railtie helpers, and a built-in zero-dependency MCP server (`rbplot mcp`).
  DESC

  spec.homepage      = "https://github.com/pgtgrly/rbplot"
  spec.license       = "MIT"
  spec.required_ruby_version = ">= 3.1.0"

  spec.metadata = {
    "source_code_uri" => "https://github.com/pgtgrly/rbplot",
    "bug_tracker_uri" => "https://github.com/pgtgrly/rbplot/issues",
    "documentation_uri" => "https://pranavgarg.in/rbplot/",
    "changelog_uri" => "https://github.com/pgtgrly/rbplot/blob/main/CHANGELOG.md",
    "rubygems_mfa_required" => "true"
  }

  # Maps and the admin-panel adapters ship separately as rbplot-maps and rbplot-admin (gems/).
  spec.files = Dir.glob(
    "{lib,exe}/**/*",
    File::FNM_DOTMATCH
  ).select { |f| File.file?(f) } + %w[
    LICENSE
    README.md
    CHANGELOG.md
    PRODUCT.md
    DESIGN.md
    llms.txt
  ].select { |f| File.exist?(f) }

  spec.bindir        = "exe"
  spec.executables   = ["rbplot"]
  spec.require_paths = ["lib"]

  # Zero runtime dependencies — instant, one-command install everywhere!
end
