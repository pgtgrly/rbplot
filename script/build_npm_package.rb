# frozen_string_literal: true

# Prepares packages/wasm (the @rbplot/wasm npm package): writes the rbplot browser bundle,
# copies the licence and sets the package version to Rbplot::VERSION.
#   ruby script/build_npm_package.rb && (cd packages/wasm && npm install && npm test)
require "json"
require "fileutils"

root = File.expand_path("..", __dir__)
pkg_dir = File.join(root, "packages/wasm")
system(RbConfig.ruby, File.join(root, "script/build_wasm_bundle.rb"), File.join(pkg_dir, "rbplot.rb"), exception: true)
FileUtils.cp(File.join(root, "LICENSE"), File.join(pkg_dir, "LICENSE"))
require_relative "../lib/rbplot/version"
path = File.join(pkg_dir, "package.json")
pkg = JSON.parse(File.read(path))
pkg["version"] = Rbplot::VERSION
File.write(path, "#{JSON.pretty_generate(pkg)}\n")
puts "packages/wasm ready: @rbplot/wasm #{Rbplot::VERSION}"
