# frozen_string_literal: true

# Writes a CycloneDX 1.5 software bill of materials for the rbplot gem:
#   ruby script/sbom.rb [pkg/rbplot-0.7.0.gem] > rbplot.cdx.json
# rbplot has no runtime gem dependencies; the SBOM lists the bundled map data (with hashes
# and provenance) and the optional integrations that are loaded only when present.
require "json"
require "digest"
require "time"
require_relative "../lib/rbplot/version"

root = File.expand_path("..", __dir__)
gem_path = ARGV[0]
version = Rbplot::VERSION
stamp = ENV["SOURCE_DATE_EPOCH"] ? Time.at(ENV["SOURCE_DATE_EPOCH"].to_i).utc : Time.now.utc
uuid = Digest::SHA1.hexdigest("rbplot-sbom-#{version}")[0, 32].then { |h| "#{h[0, 8]}-#{h[8, 4]}-5#{h[13, 3]}-a#{h[17, 3]}-#{h[20, 12]}" }

data = Dir[File.join(root, "lib/rbplot/geo/*.json")].sort.filter_map do |path|
  name = File.basename(path)
  next if name == "packs.json"

  source = (JSON.parse(File.read(path))["source"] rescue nil) # rubocop:disable Style/RescueModifier
  {
    "type" => "data", "bom-ref" => "data:#{name}", "name" => "rbplot/geo/#{name}",
    "description" => source || "Natural Earth 10m boundaries, simplified",
    "hashes" => [{ "alg" => "SHA-256", "content" => Digest::SHA256.file(path).hexdigest }],
    "licenses" => [{ "license" => { "name" => "Public Domain (Natural Earth)" } }],
    "externalReferences" => [{ "type" => "distribution", "url" => "https://www.naturalearthdata.com/" }]
  }
end

optional = [
  ["rbplot-native", "pkg:gem/rbplot-native@#{version}", "C accelerator for hot loops (same results)", "MIT"],
  ["anthropic", "pkg:gem/anthropic", "Chart from a screenshot (Rbplot.from_image with vision)", "MIT"],
  ["harfbuzz", "pkg:generic/harfbuzz", "Complex-script shaping through Fiddle when libharfbuzz is installed", "MIT"],
  ["ruby-units", "pkg:gem/ruby-units", "Units-aware axes", "MIT"],
  ["unitwise", "pkg:gem/unitwise", "Units-aware axes", "MIT"],
  ["polars-df", "pkg:gem/polars-df", "Data frame input", "MIT"],
  ["numo-narray", "pkg:gem/numo-narray", "Array input", "BSD-3-Clause"]
].map do |name, purl, desc, license|
  { "type" => "library", "bom-ref" => purl, "name" => name, "purl" => purl, "scope" => "optional",
    "description" => desc, "licenses" => [{ "license" => { "id" => license } }] }
end

main = {
  "type" => "library", "bom-ref" => "pkg:gem/rbplot@#{version}", "name" => "rbplot", "version" => version,
  "purl" => "pkg:gem/rbplot@#{version}", "description" => "Pure-Ruby plotting library",
  "licenses" => [{ "license" => { "id" => "MIT" } }],
  "externalReferences" => [{ "type" => "vcs", "url" => "https://github.com/pgtgrly/rbplot" },
                           { "type" => "website", "url" => "https://pranavgarg.in/rbplot/" }]
}
main["hashes"] = [{ "alg" => "SHA-256", "content" => Digest::SHA256.file(gem_path).hexdigest }] if gem_path

bom = {
  "bomFormat" => "CycloneDX", "specVersion" => "1.5", "serialNumber" => "urn:uuid:#{uuid}", "version" => 1,
  "metadata" => { "timestamp" => stamp.iso8601, "tools" => { "components" => [{ "type" => "application", "name" => "rbplot script/sbom.rb", "version" => version }] },
                  "component" => main },
  "components" => data + optional,
  "dependencies" => [{ "ref" => main["bom-ref"], "dependsOn" => data.map { |d| d["bom-ref"] } }]
}
puts JSON.pretty_generate(bom)
