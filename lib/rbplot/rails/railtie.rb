# frozen_string_literal: true

require_relative "helpers"
require_relative "controller_helpers"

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
        end

        initializer "rbplot.controller_helpers" do
          ActiveSupport.on_load(:action_controller_base) do
            include Rbplot::Rails::ControllerHelpers
          end
        end
      end
    end
  end
end
