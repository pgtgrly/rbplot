# frozen_string_literal: true

require "bundler/gem_tasks"
require "rake/testtask"

# The extension gems (rbplot-maps, rbplot-admin) live in gems/*/lib and are tested with the core.
EXTENSION_LIBS = Dir[File.expand_path("gems/*/lib", __dir__)].freeze

Rake::TestTask.new(:test) do |t|
  t.libs << "test"
  t.libs << "lib"
  t.libs.concat(EXTENSION_LIBS)
  t.test_files = FileList["test/test_*.rb"]
  t.verbose = false
end

desc "Build the documentation site (home, gallery, reference, playground, guides) into docs/"
task :docs do
  ruby "examples/build_site.rb"
end

desc "Run 100,000-point LTTB performance benchmark"
task :benchmark do
  ruby "examples/benchmark_100k.rb"
end

namespace :benchmark do
  desc "Time 1M and 10M-point scatter and line charts to SVG, PNG and HTML (pure Ruby and native)"
  task :million do
    ruby "-Ilib", "benchmarks/million.rb"
  end
end

task default: :test

namespace :golden do
  desc "Re-record golden images in test/golden after an intentional visual change"
  task :update do
    ENV["RBPLOT_UPDATE_GOLDEN"] = "1"
    ruby "-Ilib", *EXTENSION_LIBS.map { |dir| "-I#{dir}" }, "-Itest", "test/test_golden_images.rb"
  end
end

desc "Run the test suite with line coverage for lib/ (set RBPLOT_MIN_COVERAGE to enforce a floor)"
task :coverage do
  ruby "-Ilib", "-Itest", "test/coverage_runner.rb"
end

namespace :rbs do
  desc "Regenerate sig/rbplot.rbs and gems/rbplot-maps/sig/rbplot-maps.rbs from the code"
  task :generate do
    ruby "script/generate_rbs.rb"
  end

  desc "Fail if the signatures are stale, then validate them with rbs"
  task :check do
    ruby "script/generate_rbs.rb", "--check"
    sh "rbs -I sig validate"
    sh "rbs -I sig -I gems/rbplot-maps/sig validate"
  end
end

namespace :native do
  desc "Compile the optional rbplot-native extension in place (native/)"
  task :compile do
    ruby "script/build_native.rb"
  end
end

namespace :test do
  desc "Check that the core gem works on its own (no rbplot-maps or rbplot-admin on the load path)"
  task :core do
    ruby "-Ilib", "-Itest", "test/test_core_without_extensions.rb"
  end

  desc "Run the whole suite with rbplot-native loaded (compiles it first)"
  task native: "native:compile" do
    sh({ "RUBYLIB" => File.expand_path("native/lib", __dir__) }, "#{FileUtils::RUBY} -S rake test")
  end
end

