# frozen_string_literal: true

# rbplot-maps: choropleths, geographic scatter and hexbin maps, dot-density maps, cartograms,
# slippy-map tiles and the bundled world, India and USA boundaries (Rbplot::Geo).
#
#   gem "rbplot"
#   gem "rbplot-maps"
#
# That is all: rbplot loads this file the first time a map method or Rbplot::Geo is used.
# `require "rbplot/maps"` loads it up front.
require "rbplot" unless defined?(Rbplot::Extensions)
require_relative "geo"
require_relative "artist/map_layers"
require_relative "artist/axes/map_plots"

module Rbplot
  class Axes
    # Included after the core's stand-ins (Axes::MapLoader), so these methods win.
    include MapPlots
  end
end

Rbplot::Extensions.loaded!(:maps)
