# frozen_string_literal: true

module Rbplot
  # Hooks for the optional `rbplot-native` gem (C implementations of the hot loops:
  # LTTB and M4 downsampling, the scatter rasterizer, datashade binning and shading,
  # density images of big scatters, series statistics, KDE sums and the network force
  # layout).
  #
  # Install it next to rbplot and it is picked up automatically:
  #
  #   gem "rbplot"
  #   gem "rbplot-native"   # optional; needs a C compiler
  #
  # Results are bit-for-bit identical to the pure-Ruby code (the same test suite and golden
  # images run against both). Set RBPLOT_NATIVE=0 to turn it off, or use
  # Rbplot::Native.disable { ... } for a block.
  module Native
    @loaded = false
    @disabled = false

    class << self
      # True when the extension is loaded and not disabled.
      def enabled?
        @loaded && !@disabled
      end

      def loaded?
        @loaded
      end

      # Called by the rbplot-native gem once its functions are defined.
      def mark_loaded!
        @loaded = true
      end

      # Runs the block with the pure-Ruby implementations.
      def disable
        was = @disabled
        @disabled = true
        yield
      ensure
        @disabled = was
      end

      def load!
        return if ENV["RBPLOT_NATIVE"] == "0" || @loaded

        require "rbplot_native"
      rescue LoadError
        nil
      end
    end
  end

  def self.native?
    Native.enabled?
  end
end
