# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test"
  t.libs << "lib"
  t.test_files = FileList["test/test_*.rb"]
  t.verbose = false
end

desc "Build interactive documentation site into docs/index.html"
task :docs do
  ruby "examples/build_docs.rb", "docs/index.html"
end

desc "Run 100,000-point LTTB performance benchmark"
task :benchmark do
  ruby "examples/benchmark_100k.rb"
end

task default: :test
