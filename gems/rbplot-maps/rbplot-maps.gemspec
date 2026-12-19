# frozen_string_literal: true

# Versioned in lockstep with rbplot: the version comes from the core's version file.
require_relative "../../lib/rbplot/version"

Gem::Specification.new do |spec|
  spec.name = "rbplot-maps"
  spec.version = Rbplot::VERSION
  spec.authors = ["Pranav Garg"]
  spec.email = ["pgtgrly@users.noreply.github.com"]
  spec.summary = "Maps for rbplot: choropleths, geo scatter and hexbin, dot density, cartograms, slippy-map tiles."
  spec.description = <<~DESC.tr("\n", " ").strip
    Geographic plotting for rbplot, in pure Ruby: choropleths, points and hexbins at
    longitude/latitude, dot-density maps, Dorling and non-contiguous cartograms and slippy-map
    tiles, with bundled world, India and USA boundaries (Natural Earth, public domain),
    worldviews for disputed borders, GeoJSON and shapefile readers. rbplot loads it
    automatically when installed.
  DESC
  spec.homepage = "https://pranavgarg.in/rbplot/"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1.0"
  spec.metadata = {
    "source_code_uri" => "https://github.com/pgtgrly/rbplot/tree/main/gems/rbplot-maps",
    "bug_tracker_uri" => "https://github.com/pgtgrly/rbplot/issues",
    "documentation_uri" => "https://pranavgarg.in/rbplot/",
    "changelog_uri" => "https://github.com/pgtgrly/rbplot/blob/main/CHANGELOG.md",
    "rubygems_mfa_required" => "true"
  }
  spec.files = Dir["lib/**/*.{rb,json}", "sig/**/*.rbs", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]
  spec.add_dependency "rbplot", Rbplot::VERSION
end
