# frozen_string_literal: true

# Packages precompiled rbplot-native gems from libraries staged by
#   ruby script/build_native.rb --stage DIR
# (one run per platform and Ruby version), laid out as DIR/<platform>/<ruby minor>/rbplot_native.so.
#
#   ruby script/package_native_gems.rb DIR [OUT]   # writes OUT/rbplot-native-<v>-<platform>.gem (OUT defaults to pkg)
#
# Each gem holds a library for every Ruby minor it was built for and needs no compiler to
# install; its required_ruby_version covers exactly those minors. The source gem (built by
# `gem build native/rbplot-native.gemspec`) stays the fallback for every other platform.
require "rubygems/package"
require "fileutils"
require "tmpdir"

stage = File.expand_path(ARGV.fetch(0) { abort "usage: package_native_gems.rb STAGE_DIR [OUT_DIR]" })
out = File.expand_path(ARGV.fetch(1, "pkg"))
root = File.expand_path("../native", __dir__)
FileUtils.mkdir_p(out)

Dir.children(stage).sort.each do |platform|
  minors = Dir.children(File.join(stage, platform)).select { |m| m.match?(/\A\d+\.\d+\z/) }.sort_by { |m| Gem::Version.new(m) }
  next if minors.empty?

  Dir.mktmpdir do |tmp|
    FileUtils.cp_r(File.join(root, "lib"), tmp)
    Dir[File.join(tmp, "lib/rbplot_native/*.{so,bundle,dll}")].each { |f| FileUtils.rm_f(f) }
    minors.each do |minor|
      dest = File.join(tmp, "lib/rbplot_native", minor)
      FileUtils.mkdir_p(dest)
      Dir[File.join(stage, platform, minor, "*")].each { |f| FileUtils.cp(f, dest) }
    end
    FileUtils.cp(File.join(root, "README.md"), tmp)

    spec = Dir.chdir(root) { Gem::Specification.load(File.join(root, "rbplot-native.gemspec")) }
    spec.platform = Gem::Platform.new(platform)
    spec.extensions = []
    spec.files = Dir.chdir(tmp) { Dir["lib/**/*", "README.md"].select { |f| File.file?(f) } }
    next_minor = Gem::Version.new(minors.last).segments.then { |(a, b)| "#{a}.#{b + 1}.dev" }
    spec.required_ruby_version = [">= #{minors.first}", "< #{next_minor}"]
    spec.required_rubygems_version = ">= 3.3.22" if platform.end_with?("-gnu", "-musl")
    gem = Dir.chdir(tmp) { Gem::Package.build(spec) }
    FileUtils.mv(File.join(tmp, gem), File.join(out, gem))
    puts "#{File.join(out, gem)} (Ruby #{minors.join(', ')})"
  end
end
