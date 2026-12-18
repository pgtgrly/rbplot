# frozen_string_literal: true

require_relative "lib/rbplot_native/version"

Gem::Specification.new do |spec|
  spec.name = "rbplot-native"
  spec.version = RbplotNative::VERSION
  spec.authors = ["Pranav Garg"]
  spec.summary = "Optional C accelerator for rbplot: same pictures, several times faster."
  spec.description = "C implementations of rbplot's hot loops (LTTB and M4 downsampling, the " \
                     "scatter rasterizer, datashade, KDE, force-directed layout). Results are " \
                     "bit-for-bit identical to rbplot's pure-Ruby code. rbplot loads it automatically."
  spec.homepage = "https://pranavgarg.in/rbplot/"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1"
  spec.metadata = {
    "source_code_uri" => "https://github.com/pgtgrly/rbplot/tree/main/native",
    "rubygems_mfa_required" => "true"
  }
  spec.files = Dir["lib/**/*.rb", "ext/**/*.{c,rb}", "README.md"]
  spec.extensions = ["ext/rbplot_native/extconf.rb"]
  spec.require_paths = ["lib"]
  spec.add_dependency "rbplot", ">= 0.6.0"
end
