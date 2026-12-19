# frozen_string_literal: true

# Versioned in lockstep with rbplot: the version comes from the core's version file.
require_relative "../../lib/rbplot/version"

Gem::Specification.new do |spec|
  spec.name = "rbplot-admin"
  spec.version = Rbplot::VERSION
  spec.authors = ["Pranav Garg"]
  spec.email = ["pgtgrly@users.noreply.github.com"]
  spec.summary = "Admin-panel charts for rbplot: ActiveAdmin, Avo, Administrate and Blazer."
  spec.description = <<~DESC.tr("\n", " ").strip
    Charts for admin panels and BI tools with rbplot: picks a chart from SQL-shaped results the
    way Blazer does, and adds an rbplot chart component to ActiveAdmin (Arbre), a chart field to
    Avo and Administrate, and charts for Blazer queries. rbplot loads it automatically when
    installed.
  DESC
  spec.homepage = "https://pranavgarg.in/rbplot/"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1.0"
  spec.metadata = {
    "source_code_uri" => "https://github.com/pgtgrly/rbplot/tree/main/gems/rbplot-admin",
    "bug_tracker_uri" => "https://github.com/pgtgrly/rbplot/issues",
    "documentation_uri" => "https://pranavgarg.in/rbplot/",
    "changelog_uri" => "https://github.com/pgtgrly/rbplot/blob/main/CHANGELOG.md",
    "rubygems_mfa_required" => "true"
  }
  spec.files = Dir["lib/**/*.{rb,erb}", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]
  spec.add_dependency "rbplot", Rbplot::VERSION
end
