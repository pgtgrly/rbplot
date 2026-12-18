# frozen_string_literal: true

require "mkmf"

# Keep floating-point results identical to Ruby's: no fused multiply-add contraction and
# no fast-math reassociation.
$CFLAGS << " -O2 -ffp-contract=off -fno-fast-math -std=c99"
$CFLAGS << " -Wall -Wno-unused-parameter" if ENV["RBPLOT_NATIVE_WARNINGS"]

have_header("math.h") or abort "math.h is required"
create_makefile("rbplot_native/rbplot_native")
