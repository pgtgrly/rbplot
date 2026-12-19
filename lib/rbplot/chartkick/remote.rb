# frozen_string_literal: true

require "json"
require "openssl"

module Rbplot
  module Chartkick
    # URL data sources, without client-side charting code.
    #
    # Chartkick fetches a String data source as JSON in the browser. Here the helper
    # writes a <turbo-frame> whose src is that URL plus a token naming the chart type and
    # options; Turbo loads it, and the endpoint answers with the drawn chart:
    #
    #   <%= line_chart completed_tasks_charts_path, refresh: 60 %>
    #
    #   class ChartsController < ApplicationController
    #     def completed_tasks
    #       render_chartkick Task.group_by_day(:completed_at).count
    #     end
    #   end
    #
    # render_chartkick answers other requests with Chartkick's JSON. Outside Rails, answer
    # with Rbplot::Chartkick::Remote.frame(data, params["_rbplot_chart"]) (HTML, or nil for
    # a request without a valid token). Needs Turbo on the page (turbo-rails, or the
    # @hotwired/turbo script); without it the frame keeps its loading message.
    #
    # In a Rails app the token is signed with a key derived from secret_key_base, so
    # options cannot be altered in the URL; set Rbplot::Chartkick::Remote.secret to sign
    # elsewhere. Unsigned tokens never carry the html: template.
    module Remote
      PARAM = "_rbplot_chart"

      class << self
        attr_writer :secret

        def secret
          return @secret if @secret

          app = defined?(::Rails) && ::Rails.respond_to?(:application) ? ::Rails.application : nil
          return nil unless app.respond_to?(:key_generator)

          @secret = app.key_generator.generate_key("rbplot chartkick remote", 32)
        rescue StandardError
          nil
        end
      end

      module_function

      # The <turbo-frame> that loads a URL data source.
      def placeholder(type, url, opts, id:, height:, view: nil, width: "100%")
        frame_id = "#{id}-data"
        spec = { "t" => type.to_s, "i" => frame_id, "w" => width, "h" => height,
                 "o" => opts.reject { |k, _| %i[refresh loading].include?(k) } }
        sep = url.include?("?") ? "&" : "?"
        src = "#{url}#{sep}#{PARAM}=#{encode(spec)}"
        loading = opts[:loading] || "Loading..."
        html = %(<turbo-frame id="#{Chartkick.escape(frame_id)}" src="#{Chartkick.escape(src)}" class="rbplot-chartkick-frame">) +
               %(<div class="rbplot-chartkick-message" style="height: #{Chartkick.escape(height)}; line-height: #{Chartkick.escape(height)}; ) +
               %(text-align: center; color: #999; font-size: 14px; font-family: system-ui, -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif;">) +
               %(#{Chartkick.escape(loading)}</div></turbo-frame>)
        html + refresh_script(frame_id, opts[:refresh], view)
      end

      # Reloads the frame every `seconds` (Chartkick's refresh:), while it is on the page.
      def refresh_script(frame_id, seconds, view)
        ms = (seconds.to_f * 1000).round
        return "" unless ms.positive?

        nonce = view.respond_to?(:content_security_policy_nonce) ? (view.content_security_policy_nonce rescue nil) : nil
        attr = nonce ? %( nonce="#{Chartkick.escape(nonce)}") : ""
        js = "(function(){var f=document.getElementById(#{Rbplot.script_json(frame_id)});if(!f)return;" \
             "var t=setInterval(function(){if(!f.isConnected){clearInterval(t);return;}if(f.reload)f.reload();},#{ms});})();"
        "<script#{attr}>#{js}</script>"
      end

      # The frame response for a token from placeholder, or nil when the token is
      # missing or does not verify. Extra options override the ones in the token.
      def frame(data, token, **options)
        spec = decode(token)
        return nil unless spec && spec["i"].to_s.match?(/\A[\w-]+\z/)

        opts = Chartkick.symbolize(spec["o"].is_a?(Hash) ? spec["o"] : {})
        opts.delete(:html) unless secret
        opts = opts.merge(Chartkick.symbolize(options))
        width = spec["w"].to_s
        height = spec["h"].to_s
        return nil unless Chartkick::SIZE_RE.match?(width) && Chartkick::SIZE_RE.match?(height)

        renderer = Renderer.new(spec["t"].to_s, data, {})
        inner = renderer.chart_markup(Chartkick.deep_merge(Chartkick.symbolize(Chartkick.options), opts), spec["i"], width, height)
        %(<turbo-frame id="#{Chartkick.escape(spec['i'])}">#{inner}</turbo-frame>)
      end

      def encode(spec)
        payload = [JSON.generate(spec)].pack("m0").tr("+/", "-_").delete("=")
        key = secret
        key ? "#{payload}.#{sign(payload, key)}" : payload
      end

      def decode(token)
        return nil unless token.is_a?(String) && token.length < 16_384

        payload, sig = token.split(".", 2)
        key = secret
        return nil if key && !(sig && secure_compare(sign(payload, key), sig))

        raise ArgumentError, "bad token" unless payload.match?(/\A[\w-]+\z/)

        spec = JSON.parse(payload.tr("-_", "+/").ljust((payload.length + 3) / 4 * 4, "=").unpack1("m0"))
        spec.is_a?(Hash) && Chartkick::CHARTS.value?(spec["t"].to_s.to_sym) ? spec : nil
      rescue ArgumentError, JSON::ParserError
        nil
      end

      def sign(payload, key)
        OpenSSL::HMAC.hexdigest("SHA256", key, payload)
      end

      def secure_compare(a, b)
        return false unless a.bytesize == b.bytesize

        OpenSSL.fixed_length_secure_compare(a, b)
      end
    end
  end
end
