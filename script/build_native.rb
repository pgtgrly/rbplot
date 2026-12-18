# frozen_string_literal: true

# Compiles native/ (the rbplot-native extension) in place for development and CI:
#   ruby script/build_native.rb
# Then run anything with RUBYLIB=native/lib (rake test:native does this).
require "fileutils"
require "rbconfig"

root = File.expand_path("../native", __dir__)
build = File.join(root, "tmp", RbConfig::CONFIG["arch"], RUBY_VERSION)
FileUtils.mkdir_p(build)
Dir.chdir(build) do
  system(RbConfig.ruby, File.join(root, "ext/rbplot_native/extconf.rb"), exception: true)
  system("make", "-s", exception: true)
end
so = Dir[File.join(build, "rbplot_native.{#{RbConfig::CONFIG['DLEXT']},bundle,so}")].first or abort("build produced no library")
dest = File.join(root, "lib", "rbplot_native", File.basename(so))
FileUtils.cp(so, dest)
puts "built #{dest}"
