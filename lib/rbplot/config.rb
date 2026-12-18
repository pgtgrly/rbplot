# frozen_string_literal: true

module Rbplot
  # Process-wide defaults for number and date formatting.
  #
  #   Rbplot.configure do |c|
  #     c.locale = :de           # 57.500,5   (:en, :de, :fr, :es, :it, :pt, :in, :ja)
  #     c.currency = "EUR"       # used by the :currency formatter
  #     c.time_zone = "+05:30"   # or seconds, or an ActiveSupport::TimeZone / zone name in Rails
  #     c.worldview = :ind       # disputed borders as a country's official map shows them
  #     c.map_detail = :medium   # needs `rbplot maps install medium`
  #     c.fiscal_year_start = 4  # April-March fiscal years: "Q1 FY26" ticks
  #   end
  class Config
    attr_accessor :locale, :currency, :time_zone, :worldview, :map_detail, :fiscal_year_start, :fiscal_year_label,
                  # Store the Chart Spec inside SVG and PNG output (Rbplot.from_image reads it back).
                  :embed_spec

    def initialize
      reset!
    end

    def reset!
      @locale = :en
      @currency = "USD"
      @time_zone = nil
      @worldview = nil
      @map_detail = nil
      @fiscal_year_start = nil
      @fiscal_year_label = nil
      @embed_spec = false
      self
    end
  end

  class << self
    def config
      @config ||= Config.new
    end

    def configure
      yield(config)
      config
    end
  end
end
