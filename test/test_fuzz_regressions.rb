# frozen_string_literal: true

require_relative "test_helper"
require_relative "../fuzz/targets"

# Inputs the fuzzers once broke rbplot with (fuzz/run.rb, fuzz/ruzzy.sh). Each must now be
# rendered or rejected with an rbplot error, quickly.
class TestFuzzRegressions < Minitest::Test
  Dir[File.expand_path("fuzz_regressions/*.bin", __dir__)].sort.each do |path|
    name = File.basename(path, ".bin")
    target = FuzzTargets::TARGETS.fetch(name.split("-").first)
    define_method("test_#{name.tr('-', '_')}") do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      error = nil
      capture_io { error = FuzzTargets.check(target, File.binread(path)) }
      assert_nil error, "#{name}: #{error&.class}: #{error&.message.to_s[0, 200]}"
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5.0, "#{name} is slow"
    end
  end
end
