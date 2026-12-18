# frozen_string_literal: true

require "json"

module Rbplot
  # Posts a chart to a chat channel as a PNG with its alt text.
  #
  #   Rbplot::Share.slack(fig, channel: "C0123ABC", token: ENV["SLACK_BOT_TOKEN"], comment: "Weekly signups")
  #   Rbplot::Share.teams(fig, webhook_url: ENV["TEAMS_WEBHOOK_URL"], title: "Weekly signups")
  #
  # Slack uses the external upload flow (files.getUploadURLExternal, then
  # files.completeUploadExternal; the bot needs files:write). Teams uses a Workflows
  # webhook with an Adaptive Card; the image travels inline, so keep it small (scale: 1).
  module Share
    SLACK_API = "https://slack.com/api"

    module_function

    # net/http is loaded on first use, so rbplot also loads where sockets do not exist (ruby.wasm).
    def load_http
      require "net/http"
      require "uri"
    end

    def slack(fig, channel:, token:, comment: nil, title: nil, filename: "chart.png", scale: 2, api: SLACK_API)
      load_http
      png = fig.to_png(scale: scale)
      alt = fig.describe.alt_text
      start = form_post("#{api}/files.getUploadURLExternal", { filename: filename, length: png.bytesize, alt_txt: alt[0, 1000] }, token)
      upload = URI(start.fetch("upload_url"))
      res = request(upload, Net::HTTP::Post.new(upload).tap { |r| r.body = png; r["Content-Type"] = "application/octet-stream" })
      raise ShareError, "Slack upload failed: HTTP #{res.code}" unless res.is_a?(Net::HTTPSuccess)

      body = { files: [{ id: start.fetch("file_id"), title: title || fig.axes.first&.title || "Chart" }], channel_id: channel }
      body[:initial_comment] = comment if comment
      json_post("#{api}/files.completeUploadExternal", body, token)
    end

    def teams(fig, webhook_url:, title: nil, scale: 1)
      load_http
      png = fig.to_png(scale: scale)
      alt = fig.describe.alt_text
      card = {
        type: "AdaptiveCard", version: "1.4", "$schema" => "http://adaptivecards.io/schemas/adaptive-card.json",
        body: [
          ({ type: "TextBlock", text: title, weight: "Bolder", size: "Medium", wrap: true } if title),
          { type: "Image", url: "data:image/png;base64,#{[png].pack('m0')}", altText: alt[0, 400] },
          { type: "TextBlock", text: alt, isSubtle: true, wrap: true, size: "Small" }
        ].compact
      }
      payload = { type: "message", attachments: [{ contentType: "application/vnd.microsoft.card.adaptive", content: card }] }
      uri = URI(webhook_url)
      req = Net::HTTP::Post.new(uri)
      req["Content-Type"] = "application/json"
      req.body = JSON.generate(payload)
      res = request(uri, req)
      raise ShareError, "Teams webhook failed: HTTP #{res.code} #{res.body.to_s[0, 200]}" unless res.is_a?(Net::HTTPSuccess)

      true
    end

    class ShareError < Rbplot::Error; end

    def form_post(url, params, token)
      uri = URI(url)
      req = Net::HTTP::Post.new(uri)
      req["Authorization"] = "Bearer #{token}"
      req.set_form_data(params.transform_values(&:to_s))
      slack_result(request(uri, req))
    end

    def json_post(url, body, token)
      uri = URI(url)
      req = Net::HTTP::Post.new(uri)
      req["Authorization"] = "Bearer #{token}"
      req["Content-Type"] = "application/json; charset=utf-8"
      req.body = JSON.generate(body)
      slack_result(request(uri, req))
    end

    def slack_result(res)
      data = JSON.parse(res.body.to_s)
      raise ShareError, "Slack error: #{data['error'] || res.code}" unless res.is_a?(Net::HTTPSuccess) && data["ok"]

      data
    rescue JSON::ParserError
      raise ShareError, "Slack returned HTTP #{res.code}"
    end

    def request(uri, req)
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 30) { |h| h.request(req) }
    end
  end
end
