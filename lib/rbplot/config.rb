# frozen_string_literal: true

module Rbplot
  # Process-wide defaults for number and date formatting.
  #
  #   Rbplot.configure do |c|
  #     c.locale = :de           # 57.500,5   (:en, :de, :fr, :es, :it, :pt, :in, :ja)
  #     c.currency = "EUR"       # used by the :currency formatter
  #     c.time_zone = "+05:30"   # or seconds, or an ActiveSupport::TimeZone / zone name in Rails
  #   end
  class Config
    attr_accessor :locale, :currency, :time_zone

    def initialize
      reset!
    end

    def reset!
      @locale = :en
      @currency = "USD"
      @time_zone = nil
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
