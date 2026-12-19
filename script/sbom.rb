# frozen_string_literal: true

# Writes a CycloneDX 1.5 software bill of materials for one of the rbplot gems:
#   ruby script/sbom.rb [pkg/rbplot-1.0.0.gem] > rbplot.cdx.json
#   ruby script/sbom.rb pkg/rbplot-maps-1.0.0.gem > rbplot-maps.cdx.json     (or --name rbplot-maps)
# rbplot has no runtime gem dependencies; its SBOM lists the optional extension gems and
# integrations that are loaded only when present. rbplot-maps and rbplot-admin depend on
# rbplot (same version); rbplot-maps also lists its bundled map data (with hashes and provenance).
require "json"
require "digest"
require "time"
require_relative "../lib/rbplot/version"

GEMS = %w[rbplot rbplot-maps rbplot-admin].freeze

root = File.expand_path("..", __dir__)
args = ARGV.dup
name = (i = args.index("--name")) ? args.slice!(i, 2).last : nil
gem_path = args[0]
name ||= gem_path && GEMS.reverse.find { |g| File.basename(gem_path).start_with?("#{g}-") }
name ||= "rbplot"
abort "Unknown gem #{name.inspect}: use #{GEMS.join(', ')}" unless GEMS.include?(name)
version = Rbplot::VERSION
stamp = ENV["SOURCE_DATE_EPOCH"] ? Time.at(ENV["SOURCE_DATE_EPOCH"].to_i).utc : Time.now.utc
seed = name == "rbplot" ? "rbplot-sbom-#{version}" : "#{name}-sbom-#{version}"
uuid = Digest::SHA1.hexdigest(seed)[0, 32].then { |h| "#{h[0, 8]}-#{h[8, 4]}-5#{h[13, 3]}-a#{h[17, 3]}-#{h[20, 12]}" }

geo_dir = File.join(root, "gems/rbplot-maps/lib/rbplot/geo")
data = name != "rbplot-maps" ? [] : Dir[File.join(geo_dir, "*.json")].sort.filter_map do |path|
  file = File.basename(path)
  next if file == "packs.json"

  source = (JSON.parse(File.read(path))["source"] rescue nil) # rubocop:disable Style/RescueModifier
  {
    "type" => "data", "bom-ref" => "data:#{file}", "name" => "rbplot/geo/#{file}",
    "description" => source || "Natural Earth 10m boundaries, simplified",
    "hashes" => [{ "alg" => "SHA-256", "content" => Digest::SHA256.file(path).hexdigest }],
    "licenses" => [{ "license" => { "name" => "Public Domain (Natural Earth)" } }],
    "externalReferences" => [{ "type" => "distribution", "url" => "https://www.naturalearthdata.com/" }]
  }
end

core = {
  "type" => "library", "bom-ref" => "pkg:gem/rbplot@#{version}", "name" => "rbplot", "version" => version,
  "purl" => "pkg:gem/rbplot@#{version}", "scope" => "required", "licenses" => [{ "license" => { "id" => "MIT" } }]
}
required = name == "rbplot" ? [] : [core]

optional_list = {
  "rbplot" => [
    ["rbplot-native", "pkg:gem/rbplot-native@#{version}", "C accelerator for hot loops (same results)", "MIT"],
    ["rbplot-maps", "pkg:gem/rbplot-maps@#{version}", "Maps: choropleths, geo scatter and hexbin, cartograms, tiles", "MIT"],
    ["rbplot-admin", "pkg:gem/rbplot-admin@#{version}", "ActiveAdmin, Avo, Administrate and Blazer adapters", "MIT"],
    ["anthropic", "pkg:gem/anthropic", "Chart from a screenshot (Rbplot.from_image with vision)", "MIT"],
    ["harfbuzz", "pkg:generic/harfbuzz", "Complex-script shaping through Fiddle when libharfbuzz is installed", "MIT"],
    ["ruby-units", "pkg:gem/ruby-units", "Units-aware axes", "MIT"],
    ["unitwise", "pkg:gem/unitwise", "Units-aware axes", "MIT"],
    ["polars-df", "pkg:gem/polars-df", "Data frame input", "MIT"],
    ["numo-narray", "pkg:gem/numo-narray", "Array input", "BSD-3-Clause"]
  ],
  "rbplot-maps" => [],
  "rbplot-admin" => [
    ["rbplot-maps", "pkg:gem/rbplot-maps@#{version}", "Maps for latitude/longitude results", "MIT"],
    ["arbre", "pkg:gem/arbre", "ActiveAdmin chart component", "MIT"],
    ["avo", "pkg:gem/avo", "Avo chart field", "LGPL-3.0-only"],
    ["administrate", "pkg:gem/administrate", "Administrate chart field", "MIT"],
    ["blazer", "pkg:gem/blazer", "Charts for Blazer queries", "MIT"]
  ]
}.fetch(name)
optional = optional_list.map do |dep, purl, desc, license|
  { "type" => "library", "bom-ref" => purl, "name" => dep, "purl" => purl, "scope" => "optional",
    "description" => desc, "licenses" => [{ "license" => { "id" => license } }] }
end

description = {
  "rbplot" => "Pure-Ruby plotting library",
  "rbplot-maps" => "Maps for rbplot (choropleths, geo scatter and hexbin, dot density, cartograms, tiles)",
  "rbplot-admin" => "Admin-panel charts for rbplot (ActiveAdmin, Avo, Administrate, Blazer)"
}.fetch(name)

main = {
  "type" => "library", "bom-ref" => "pkg:gem/#{name}@#{version}", "name" => name, "version" => version,
  "purl" => "pkg:gem/#{name}@#{version}", "description" => description,
  "licenses" => [{ "license" => { "id" => "MIT" } }],
  "externalReferences" => [{ "type" => "vcs", "url" => "https://github.com/pgtgrly/rbplot" },
                           { "type" => "website", "url" => "https://pranavgarg.in/rbplot/" }]
}
main["hashes"] = [{ "alg" => "SHA-256", "content" => Digest::SHA256.file(gem_path).hexdigest }] if gem_path

bom = {
  "bomFormat" => "CycloneDX", "specVersion" => "1.5", "serialNumber" => "urn:uuid:#{uuid}", "version" => 1,
  "metadata" => { "timestamp" => stamp.iso8601, "tools" => { "components" => [{ "type" => "application", "name" => "rbplot script/sbom.rb", "version" => version }] },
                  "component" => main },
  "components" => required + data + optional,
  "dependencies" => [{ "ref" => main["bom-ref"], "dependsOn" => (required + data).map { |d| d["bom-ref"] } }]
}
puts JSON.pretty_generate(bom)
