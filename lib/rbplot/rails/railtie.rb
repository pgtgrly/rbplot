# frozen_string_literal: true

require_relative "helpers"
require_relative "controller_helpers"
require_relative "perf"

if defined?(::Rails::Railtie)
  module Rbplot
    module Rails
      class Railtie < ::Rails::Railtie
        initializer "rbplot.view_helpers" do
          ActiveSupport.on_load(:action_view) do
            include Rbplot::Rails::Helpers
          end
        end

        # Admin-panel adapters live in the rbplot-admin gem: load it (when installed) before
        # Rails collects railties, so its own Railtie runs.
        config.before_configuration do
          Rbplot::Extensions.available?(:admin)
        end

        config.after_initialize do
          Rbplot::Rails::Components.define!
          Rbplot::FrameAccessor.install!
        end

        rake_tasks do
          load File.expand_path("tasks/rbplot.rake", __dir__)
        end

        initializer "rbplot.controller_helpers" do
          ActiveSupport.on_load(:action_controller_base) do
            include Rbplot::Rails::ControllerHelpers
          end
        end

        # Chartkick-compatible helpers (line_chart, pie_chart, ...), only when asked for:
        # config.rbplot.chartkick = true, or require "rbplot/chartkick" in an initializer.
        config.rbplot = ActiveSupport::OrderedOptions.new
        initializer "rbplot.chartkick" do |app|
          if app.config.rbplot.chartkick
            require_relative "../chartkick"
            Rbplot::Chartkick.install!
          end
        end
      end
    end
  end
end
