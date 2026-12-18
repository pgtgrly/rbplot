# frozen_string_literal: true

# Coverage-guided fuzzing with ruzzy (https://github.com/trailofbits/ruzzy); run through
# fuzz/ruzzy.sh, which preloads the sanitizer runtime and enables Ruby coverage tracing.
require "ruzzy"
require_relative "targets"

target = FuzzTargets::TARGETS.fetch(ENV.fetch("FUZZ_TARGET", "spec"))
test_one_input = lambda do |data|
  error = FuzzTargets.check(target, data)
  raise error if error

  0
end
Ruzzy.fuzz(test_one_input)
