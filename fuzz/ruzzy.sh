#!/bin/sh
# usage: fuzz/ruzzy.sh TARGET [libFuzzer options...]
# Needs ruzzy built with clang (see https://github.com/trailofbits/ruzzy#installing).
set -e
target="$1"; shift
dir="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$dir/work/$target"
asan="$(ruby -e 'require "ruzzy"; print Ruzzy::ASAN_PATH')"
FUZZ_TARGET="$target" LD_PRELOAD="$asan" ASAN_OPTIONS="allocator_may_return_null=1:detect_leaks=0:use_sigaltstack=0" \
  ruby "$dir/ruzzy_tracer.rb" "$dir/work/$target" "$dir/corpus/$target" "$@"
