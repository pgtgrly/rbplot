# frozen_string_literal: true

require "rails/generators"

module Rbplot
  module Generators
    # rails generate rbplot:install
    #
    # Adds config/initializers/rbplot.rb and, in apps using Stimulus, a controller
    # that turns drag-to-zoom on interactive charts into Turbo navigation.
    class InstallGenerator < ::Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      class_option :theme, type: :string, default: "rails",
                           desc: "Default theme for rbplot_* helpers (rails, impeccable, adaptive, dark, ...)"
      class_option :stimulus, type: :boolean, default: true,
                              desc: "Add the rbplot-brush Stimulus controller when Stimulus is present"

      def create_initializer
        @theme = options[:theme].to_s.delete_prefix(":")
        template "rbplot.rb.tt", "config/initializers/rbplot.rb"
      end

      def create_stimulus_controller
        return unless options[:stimulus]

        controllers = "app/javascript/controllers"
        unless File.directory?(File.join(destination_root, controllers))
          say_status :skip, "#{controllers} not found; skipping the Stimulus brush controller", :yellow
          return
        end

        copy_file "rbplot_brush_controller.js", "#{controllers}/rbplot_brush_controller.js"
      end

      def show_next_steps
        say <<~MSG

          rbplot is ready. In any view:

            <%= rbplot_line_chart(Order.group_by_day(:created_at).count, title: "Orders") %>

          Interactive chart that reloads a Turbo Frame with the zoomed range:

            <div data-controller="rbplot-brush" data-rbplot-brush-frame-value="orders_table">
              <%= rbplot_interactive_chart { |fig, ax| ax.plot(@dates, @counts) } %>
            </div>
        MSG
      end
    end
  end
end
