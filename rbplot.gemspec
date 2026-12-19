# frozen_string_literal: true

require_relative "lib/rbplot/version"

Gem::Specification.new do |spec|
  spec.name          = "rbplot"
  spec.version       = Rbplot::VERSION
  spec.authors       = ["Pranav Garg"]
  spec.email         = ["pgtgrly@users.noreply.github.com"]

  spec.summary       = "Charts for Ruby and Rails with no runtime dependencies: SVG, PNG, PDF, HTML and a JSON chart format."
  spec.description   = <<~DESC.tr("\n", " ").strip
    rbplot draws charts in pure Ruby with no runtime dependencies. One figure renders to SVG,
    PNG, PDF (including PDF/A and PDF/UA), interactive HTML, WebGL and the terminal. It has
    Rails helpers, a JSON chart format with a published schema, a linter that reports
    misleading or inaccessible charts, and an MCP server for AI agents. Text shaping for
    complex scripts (Devanagari, Arabic and others) uses the system HarfBuzz library when it
    is installed. Maps and admin-panel adapters are in the rbplot-maps and rbplot-admin gems.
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
