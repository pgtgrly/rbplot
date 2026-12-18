# frozen_string_literal: true

module Rbplot
  module Rails
    # ActionController helpers for streaming vector PDFs, ActionMailer/download PNGs,
    # and SVG charts directly from Rails controller actions with zero external binaries.
    #
    # Example:
    #   class ReportsController < ApplicationController
    #     def revenue
    #       fig = build_revenue_figure
    #       respond_to do |format|
    #         format.pdf { send_rbplot_pdf(fig, filename: "revenue_report.pdf") }
    #         format.png { send_rbplot_png(fig, filename: "revenue_report.png") }
    #         format.svg { send_rbplot_svg(fig, filename: "revenue_report.svg") }
    #       end
    #     end
    #   end
    module ControllerHelpers
      def send_rbplot_pdf(figure, filename: "chart.pdf", disposition: "inline")
        send_data(figure.to_pdf, filename: filename, type: "application/pdf", disposition: disposition)
      end

      def send_rbplot_png(figure, filename: "chart.png", disposition: "inline", native: :auto)
        send_data(figure.to_png(native: native), filename: filename, type: "image/png", disposition: disposition)
      end

      def send_rbplot_svg(figure, filename: "chart.svg", disposition: "inline")
        send_data(figure.to_svg, filename: filename, type: "image/svg+xml", disposition: disposition)
      end
    end
  end
end
