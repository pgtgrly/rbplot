# frozen_string_literal: true

# Compiles native/ (the rbplot-native extension) for the running Ruby.
#
#   ruby script/build_native.rb              # in place, for development and CI (rake native:compile)
#   ruby script/build_native.rb --stage DIR  # into DIR/<platform>/<ruby minor>/ for precompiled gems
#
# After an in-place build, run anything with RUBYLIB=native/lib (rake test:native does this).
require "fileutils"
require "rbconfig"

stage = (i = ARGV.index("--stage")) ? File.expand_path(ARGV[i + 1]) : nil
root = File.expand_path("../native", __dir__)
build = File.join(root, "tmp", RbConfig::CONFIG["arch"], RUBY_VERSION)
FileUtils.mkdir_p(build)
Dir.chdir(build) do
  system(RbConfig.ruby, File.join(root, "ext/rbplot_native/extconf.rb"), exception: true)
  system(ENV.fetch("MAKE", "make"), "-s", exception: true)
end
so = Dir[File.join(build, "rbplot_native.{#{RbConfig::CONFIG['DLEXT']},bundle,so}")].first or abort("build produced no library")
dest_dir = if stage
             platform = Gem::Platform.local
             platform = case platform.os
                        when "linux" then Gem::Platform.new("#{platform.cpu}-linux-#{RbConfig::CONFIG['host_os'].include?('musl') ? 'musl' : 'gnu'}")
                        when "darwin" then Gem::Platform.new("#{platform.cpu}-darwin") # any macOS version
                        else platform
                        end
             File.join(stage, platform.to_s, RUBY_VERSION[/\A\d+\.\d+/])
           else
             File.join(root, "lib", "rbplot_native")
           end
FileUtils.mkdir_p(dest_dir)
dest = File.join(dest_dir, File.basename(so))
FileUtils.cp(so, dest)
puts "built #{dest}"
