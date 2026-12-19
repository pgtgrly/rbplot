# frozen_string_literal: true

# Line coverage for lib/ and gems/*/lib using Ruby's built-in Coverage module (no gems needed).
#   bundle exec rake coverage
require "coverage"
Coverage.start(lines: true)

ROOT_DIR = File.expand_path("..", __dir__)
LIB_DIR = File.join(ROOT_DIR, "lib")
# The extension gems (rbplot-maps, rbplot-admin) count too.
LIB_DIRS = [LIB_DIR, *Dir[File.join(ROOT_DIR, "gems/*/lib")]].freeze
$LOAD_PATH.unshift(*LIB_DIRS, __dir__)

# Registered before minitest/autorun, so it runs after the tests finish.
at_exit do
  rows = Coverage.result.filter_map do |path, data|
    next unless LIB_DIRS.any? { |dir| path.start_with?("#{dir}/") }

    lines = data[:lines].compact
    next if lines.empty?

    [path.delete_prefix("#{ROOT_DIR}/").delete_prefix("lib/"), lines.count(&:positive?), lines.size]
  end
  covered = rows.sum { |r| r[1] }
  total = rows.sum { |r| r[2] }
  puts "\nLine coverage by file (lowest first):"
  rows.sort_by { |_, c, t| c.to_f / t }.each do |file, c, t|
    puts format("  %5.1f%%  %4d/%-4d  %s", 100.0 * c / t, c, t, file)
  end
  puts format("\nTOTAL: %.1f%% (%d/%d lines)", 100.0 * covered / total, covered, total)
  min = ENV.fetch("RBPLOT_MIN_COVERAGE", "0").to_f
  if 100.0 * covered / total < min
    warn format("Coverage %.1f%% is below the required %.1f%%", 100.0 * covered / total, min)
    exit!(1)
  end
end

Dir[File.join(__dir__, "test_*.rb")].sort.each { |f| require f }
