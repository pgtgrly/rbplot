# frozen_string_literal: true

module Rbplot
  module Rails
    # Builds the HTML for a chart component from a figure, a spec, or a block.
    module ChartRendering
      module_function

      def html_for(figure: nil, spec: nil, interactive: false, link: nil, nonce: nil, theme: nil, width: 720, height: 400,
                   &block)
        fig = figure || (spec && Rbplot.from_spec(spec))
        unless fig
          fig, ax = Rbplot.subplots(width: width, height: height, theme: theme || Rbplot::Rails.default_theme)
          block&.arity == 1 ? block.call(fig) : block&.call(fig, ax)
        end
        interactive ? fig.to_interactive_html(nonce: nonce, link: link).to_s : fig.to_html.to_s
      end
    end

    # Defines Rbplot::Rails::ChartComponent (ViewComponent) and Rbplot::Rails::PhlexChart
    # (Phlex) when those libraries are loaded. The Railtie calls this after boot; call it
    # yourself outside Rails.
    #
    #   <%= render Rbplot::Rails::ChartComponent.new(interactive: true) { |fig, ax| ax.plot(@x, @y) } %>
    #   render Rbplot::Rails::PhlexChart.new(figure: @fig)
    module Components
      module_function

      def define!
        define_view_component! if defined?(::ViewComponent::Base) && !Rails.const_defined?(:ChartComponent, false)
        define_phlex! if defined?(::Phlex::HTML) && !Rails.const_defined?(:PhlexChart, false)
      end

      def define_view_component!
        klass = Class.new(::ViewComponent::Base) do
          def initialize(figure: nil, spec: nil, interactive: false, link: nil, theme: nil, width: 720, height: 400, &block)
            super()
            @opts = { figure: figure, spec: spec, interactive: interactive, link: link, theme: theme, width: width, height: height }
            @chart_block = block
          end

          def call
            nonce = helpers.respond_to?(:content_security_policy_nonce) ? helpers.content_security_policy_nonce : nil
            ChartRendering.html_for(**@opts, nonce: nonce, &@chart_block).html_safe
          end
        end
        Rails.const_set(:ChartComponent, klass)
      end

      def define_phlex!
        klass = Class.new(::Phlex::HTML) do
          def initialize(figure: nil, spec: nil, interactive: false, link: nil, theme: nil, width: 720, height: 400, &block)
            super()
            @opts = { figure: figure, spec: spec, interactive: interactive, link: link, theme: theme, width: width, height: height }
            @chart_block = block
          end

          def view_template
            html = ChartRendering.html_for(**@opts, &@chart_block)
            respond_to?(:unsafe_raw, true) ? unsafe_raw(html) : raw(safe(html))
          end
          alias_method :template, :view_template
        end
        Rails.const_set(:PhlexChart, klass)
      end
    end

    # ActionMailer support: inline-attached PNGs (data: URIs are blocked by Gmail) with a
    # dark-mode variant for clients that honour prefers-color-scheme.
    #
    #   class ReportMailer < ApplicationMailer
    #     include Rbplot::Rails::Mailer
    #     def weekly
    #       attach_rbplot(build_figure, name: "revenue", dark: true)
    #       mail(to: ..., subject: ...)
    #     end
    #   end
    #   <%# weekly.html.erb %>
    #   <%= rbplot_mail_picture("revenue", alt: "Revenue by week") %>
    module Mailer
      def attach_rbplot(figure, name: "chart", dark: true, scale: 2)
        attachments.inline["#{name}.png"] = figure.to_png(scale: scale)
        return unless dark

        dark_fig = figure.with_theme(dark == true ? :dark : dark)
        attachments.inline["#{name}-dark.png"] = dark_fig.to_png(scale: scale)
      end

      def self.included(base)
        base.helper(MailerViewHelpers) if base.respond_to?(:helper)
      end
    end

    module MailerViewHelpers
      def rbplot_mail_picture(name, alt: "Chart", width: nil, css_class: "rbplot-img")
        light = attachments["#{name}.png"]
        dark = attachments["#{name}-dark.png"]
        esc = ->(s) { s.to_s.gsub("&", "&amp;").gsub('"', "&quot;").gsub("<", "&lt;") }
        img = %(<img src="#{esc.call(light.url)}" alt="#{esc.call(alt)}" class="#{esc.call(css_class)}"#{width ? %( width="#{width.to_i}") : ''} style="max-width:100%;height:auto;" />)
        html = if dark
                 %(<picture><source srcset="#{esc.call(dark.url)}" media="(prefers-color-scheme: dark)">#{img}</picture>)
               else
                 img
               end
        html.respond_to?(:html_safe) ? html.html_safe : html
      end
    end
  end

  # Embeds a figure in a Prawn document as a 2x PNG (Prawn has no SVG support built in).
  #   Rbplot::Prawn.image(pdf, fig, width: 480)
  module Prawn
    module_function

    def image(pdf, figure, scale: 2, **opts)
      require "stringio"
      opts[:width] ||= figure.width
      pdf.image(StringIO.new(figure.to_png(scale: scale)), **opts)
    end
  end
end
