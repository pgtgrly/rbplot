# frozen_string_literal: true

# rbplot-native: C implementations of rbplot's hot loops. Loaded automatically by rbplot
# when installed; results are identical to the pure-Ruby code.
require "rbplot_native/version"
begin
  # Precompiled platform gems carry one library per Ruby minor version (lib/rbplot_native/3.3/...).
  require "rbplot_native/#{RUBY_VERSION[/\A\d+\.\d+/]}/rbplot_native"
rescue LoadError
  # Source gem: compiled on install by extconf.rb.
  require "rbplot_native/rbplot_native"
end

module Rbplot
  module Native
    VERSION = RbplotNative::VERSION

    class Canvas
      def to_png
        @to_png ||= Rbplot::Raster.encode_png(width, height, to_rgba)
      end
    end

    # Defined by rbplot >= 0.6; older rbplot simply ignores the extension.
    # rbplot then picks Native::Canvas for rasterizing (Raster.canvas_class).
    mark_loaded! if respond_to?(:mark_loaded!)
  end
end
