# frozen_string_literal: true

module Rbplot
  # Named charts an app offers to people and agents. Register them once, for example in
  # config/initializers/rbplot_charts.rb (or a file passed to `rbplot mcp --require`):
  #
  #   Rbplot.register_chart(:weekly_signups, description: "Signups per week, last 12 weeks",
  #                         params: { weeks: { type: "integer", default: 12 } }) do |weeks: 12|
  #     fig, ax = Rbplot.subplots
  #     ax.plot(User.group_by_week(:created_at, last: weeks).count)
  #     fig
  #   end
  #
  # `rbplot mcp --rails` then lists them as MCP resources (rbplot://charts/weekly_signups)
  # and tools (rbplot_app_charts, rbplot_app_chart), so an assistant can fetch live charts.
  module Catalog
    Entry = Struct.new(:name, :description, :params, :builder, keyword_init: true) do
      def to_h
        { name: name.to_s, description: description, params: params, uri: "rbplot://charts/#{name}" }
      end
    end

    @entries = {}

    class << self
      def register(name, description: "", params: {}, &builder)
        raise ArgumentError, "register_chart needs a block that returns a Figure" unless builder

        key = name.to_sym
        @entries[key] = Entry.new(name: key, description: description.to_s, params: params, builder: builder)
      end

      def entries
        @entries.values
      end

      def fetch(name)
        @entries[name.to_sym] or raise InvalidDataError, "No chart named #{name.inspect}. Registered: #{@entries.keys.join(', ')}"
      end

      # Builds the figure; params are matched to the block's keyword arguments.
      def render(name, params = {})
        entry = fetch(name)
        accepted = entry.builder.parameters.select { |k, _| %i[key keyreq].include?(k) }.map(&:last)
        keyrest = entry.builder.parameters.any? { |k, _| k == :keyrest }
        given = params.to_h.transform_keys(&:to_sym)
        given = given.slice(*accepted) unless keyrest
        fig = entry.builder.call(**given)
        raise InvalidDataError, "Chart #{name} did not return a Figure" unless fig.respond_to?(:to_svg)

        fig
      end

      def clear!
        @entries = {}
      end
    end
  end

  def self.register_chart(name, **opts, &block)
    Catalog.register(name, **opts, &block)
  end
end
