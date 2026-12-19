# frozen_string_literal: true

module Rbplot
  # Optional parts of rbplot that ship as their own gems, versioned with rbplot:
  #
  #   gem "rbplot"
  #   gem "rbplot-maps"    # choropleths, geo scatter/hexbin, dot density, cartograms, tiles, Rbplot::Geo
  #   gem "rbplot-admin"   # ActiveAdmin, Avo, Administrate and Blazer adapters (Rbplot::Admin)
  #
  # Adding the gem is enough: rbplot loads it the first time one of its methods or constants
  # is used (or, for rbplot-admin, when Rails boots). Without it, those calls raise
  # MissingExtensionError saying which gem to add.
  module Extensions
    GEMS = {
      maps: { gem: "rbplot-maps", require: "rbplot/maps" },
      admin: { gem: "rbplot-admin", require: "rbplot/admin" }
    }.freeze

    # Axes methods provided by rbplot-maps (each is also a Chart Spec series type of the same name).
    MAP_METHODS = %i[choropleth geo_scatter geo_hexbin dot_density cartogram tiles].freeze
    MAP_TYPES = MAP_METHODS.map(&:to_s).freeze

    # Constants defined by an extension, by the module they live in.
    CONSTANTS = {
      "Rbplot" => { Geo: :maps, Admin: :admin },
      "Rbplot::Artist" => { ChoroplethSeries: :maps, TileLayer: :maps, CartogramSeries: :maps },
      "Rbplot::Axes" => { MapPlots: :maps }
    }.freeze

    @loaded = {}
    @missing = {}

    module_function

    # Called by an extension once it has loaded.
    def loaded!(name)
      @loaded[name] = true
    end

    def loaded?(name)
      @loaded.fetch(name, false)
    end

    # Loads the extension if it is installed. True when it is available.
    def available?(name)
      return true if @loaded[name]
      return false if @missing[name]

      entry = GEMS.fetch(name)[:require]
      require entry
      @loaded[name] = true
    rescue LoadError => e
      # Only "not installed" counts as missing; a broken install should still raise.
      raise unless e.path == entry

      @missing[name] = true
      false
    end

    # Loads the extension or raises MissingExtensionError naming the gem to add.
    def require!(name, feature)
      available?(name) || raise(MissingExtensionError.new(feature, GEMS.fetch(name)[:gem]))
    end

    def map_method?(name)
      MAP_TYPES.include?(name.to_s)
    end

    # The first map series type in a Chart Spec (any nesting), or nil.
    def map_type_in(spec)
      case spec
      when Hash
        type = spec[:type] || spec["type"]
        return type.to_s if (type.is_a?(String) || type.is_a?(Symbol)) && map_method?(type)

        spec.each_value { |v| (t = map_type_in(v)) && (return t) }
        nil
      when Array
        spec.each { |v| (t = map_type_in(v)) && (return t) }
        nil
      end
    end

    # Runs the block with map sources limited to bundled maps, registered names and inline
    # GeoJSON (Rbplot::Geo.restrict_sources, without loading rbplot-maps for specs that
    # draw no maps).
    def restrict_map_sources
      previous = Thread.current[:rbplot_restricted_maps]
      Thread.current[:rbplot_restricted_maps] = true
      yield
    ensure
      Thread.current[:rbplot_restricted_maps] = previous
    end

    # Rbplot::Geo, Rbplot::Admin and the map artists load their gem when first referenced.
    module ConstLoader
      def const_missing(name)
        ext = CONSTANTS.dig(self.name, name)
        return super unless ext

        Extensions.require!(ext, "#{self.name}::#{name}")
        const_defined?(name, false) ? const_get(name, false) : super
      end
    end
  end

  extend Extensions::ConstLoader
  Artist.extend(Extensions::ConstLoader)
  Axes.extend(Extensions::ConstLoader)

  class Axes
    # Stand-ins for the rbplot-maps plotting methods: the first call loads the gem (whose
    # Axes::MapPlots then takes over) or raises MissingExtensionError.
    module MapLoader
      Extensions::MAP_METHODS.each do |name|
        define_method(name) do |*args, **kwargs, &block|
          Extensions.require!(:maps, name)
          MapPlots.instance_method(name).bind_call(self, *args, **kwargs, &block)
        end
      end
    end

    include MapLoader
  end
end
