# frozen_string_literal: true

module Rbplot
  module Admin
    # Registers the admin-panel adapters with Rails. rbplot's own Railtie loads this gem
    # before Rails configures the app, so nothing else needs requiring.
    class Railtie < ::Rails::Railtie
      # Partials for the Administrate field (fields/rbplot_chart/_show, _index, _form).
      initializer "rbplot.admin_views" do
        views = File.expand_path("views", __dir__)
        ActiveSupport.on_load(:action_controller) { append_view_path(views) }
      end

      # ActiveAdmin (Arbre), Administrate and Avo adapters, once those gems have booted.
      config.after_initialize do
        Rbplot::Admin.define!
      end
    end
  end
end
