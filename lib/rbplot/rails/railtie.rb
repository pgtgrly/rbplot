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

        config.after_initialize do
          Rbplot::Rails::Components.define!
          Rbplot::Admin.define!
          Rbplot::FrameAccessor.install!
        end

        # Partials for the Administrate field (fields/rbplot_chart/_show, _index, _form).
        initializer "rbplot.admin_views" do
          views = File.expand_path("views", __dir__)
          ActiveSupport.on_load(:action_controller) { append_view_path(views) }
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
