# frozen_string_literal: true

require "rails/generators"

module Rbplot
  module Generators
    # rails generate rbplot:dashboard Order created_at total [--group plan] [--name sales]
    #
    # A dashboard page for one model: a date-range filter, headline numbers against the
    # previous period, a daily trend, a distribution computed in SQL and, with --group, a
    # breakdown. Charts are cached on their data and zoom together.
    class DashboardGenerator < ::Rails::Generators::NamedBase
      source_root File.expand_path("templates", __dir__)

      argument :time_column, type: :string, default: "created_at", banner: "time_column"
      argument :value_column, type: :string, required: false, banner: "value_column (omit to count rows)"
      class_option :group, type: :string, default: nil, desc: "Column to break the totals down by"
      class_option :name, type: :string, default: nil, desc: "Dashboard name (default: the model's plural)"
      class_option :days, type: :numeric, default: 30, desc: "Default range in days"

      def create_controller
        template "controller.rb.tt", "app/controllers/#{dashboard}_dashboard_controller.rb"
      end

      def create_view
        template "index.html.erb.tt", "app/views/#{dashboard}_dashboard/index.html.erb"
      end

      def add_route
        route %(get "#{dashboard}_dashboard", to: "#{dashboard}_dashboard#index", as: :#{dashboard}_dashboard)
      end

      def show_next_steps
        say "\nOpen /#{dashboard}_dashboard. Add groupdate to your Gemfile for database-side daily totals on big tables.\n"
      end

      private

      def dashboard
        (options[:name] || class_name.demodulize.underscore.pluralize).underscore
      end

      def model_class
        class_name
      end

      def value_label
        value_column ? value_column.humanize : "Count"
      end

      def group_column
        options[:group]
      end

      def days
        options[:days].to_i
      end
    end
  end
end
