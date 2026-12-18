# frozen_string_literal: true

require "json"

module Rbplot
  # Reads a chart image with Claude and returns an rbplot Figure (via Chart Spec v1), for
  # old reports, screenshots and other people's charts. Images that rbplot made with
  # embed_spec need none of this: Rbplot.from_image reads their spec back exactly.
  #
  #   fig = Rbplot.from_image("old_q3_report.png", vision: true)
  #   fig.to_spec                       # values are read off the image, so approximate
  #
  # Needs the `anthropic` gem (an optional dependency) and credentials it can find:
  # `ant auth login`, or ANTHROPIC_API_KEY. Pass `client:` to reuse a configured
  # Anthropic::Client. Each call is one API request (two if the first spec is invalid).
  module Vision
    DEFAULT_MODEL = "claude-opus-5-5"
    FALLBACK_BETA = "server-side-fallback-2026-07-01"

    # Structured output: the spec travels as a JSON string, which rbplot then validates
    # against the full Chart Spec schema (richer than structured outputs accept).
    REPLY_SCHEMA = {
      type: "object",
      properties: {
        spec_json: { type: "string", description: "The Chart Spec v1 document, as a JSON string" },
        notes: { type: "string", description: "What was uncertain: estimated values, unreadable labels" }
      },
      required: %w[spec_json notes],
      additionalProperties: false
    }.freeze

    MEDIA_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze

    Result = Struct.new(:figure, :spec, :notes, :model, keyword_init: true)

    module_function

    def figure_from_image(bytes, **opts)
      read(bytes, **opts).figure
    end

    # Returns a Result with the figure, the spec Hash and the model's notes.
    def read(bytes, client: nil, model: DEFAULT_MODEL, effort: :high, hint: nil, max_tokens: 16_000)
      media = ImageSpec.media_type(bytes)
      unless MEDIA_TYPES.include?(media)
        raise InvalidDataError, "Vision reads PNG, JPEG, GIF or WebP images (got #{media || 'unknown data'}); render SVG to PNG first"
      end

      client ||= default_client
      messages = [{
        role: "user",
        content: [
          { type: "image", source: { type: "base64", media_type: media, data: [bytes].pack("m0") } },
          { type: "text", text: request_text(hint) }
        ]
      }]
      2.times do |attempt|
        message = client.beta.messages.create(
          model: model.to_sym,
          max_tokens: max_tokens,
          system_: [{ type: "text", text: system_prompt, cache_control: { type: "ephemeral" } }],
          output_config: { effort: effort, format: { type: :json_schema, schema: REPLY_SCHEMA } },
          messages: messages,
          betas: [FALLBACK_BETA],
          fallbacks: :default
        )
        if message.stop_reason == :refusal
          category = message.respond_to?(:stop_details) && message.stop_details ? message.stop_details.category : nil
          raise InvalidDataError, "The model declined to read this image#{category ? " (#{category})" : ''}"
        end
        raise InvalidDataError, "The reply was cut off (max_tokens); raise max_tokens:" if message.stop_reason == :max_tokens

        text = message.content.select { |b| b.type == :text }.map(&:text).join
        reply = JSON.parse(text)
        spec = JSON.parse(reply.fetch("spec_json"))
        problems = Rbplot.validate_spec(spec)
        if problems.empty? || attempt == 1
          fig = Rbplot.from_spec(spec)
          return Result.new(figure: fig, spec: spec, notes: reply["notes"].to_s, model: message.model.to_s)
        end

        # One correction round: send the reply back unchanged (thinking blocks included).
        messages += [
          { role: "assistant", content: message.content },
          { role: "user", content: "That spec is invalid: #{problems.map { |p| p.is_a?(Hash) ? "#{p[:path]}: #{p[:message]}" : p.to_s }.join('; ')}. Return a corrected spec." }
        ]
      rescue JSON::ParserError => e
        raise InvalidDataError, "The model's reply was not valid JSON (#{e.message[0, 80]})" if attempt == 1
      end
      raise InvalidDataError, "Could not read a valid chart spec from the image"
    end

    def default_client
      require "anthropic"
      Anthropic::Client.new
    rescue LoadError
      raise BackendUnavailableError, "Reading images needs the anthropic gem: add `gem \"anthropic\"` to your Gemfile"
    end

    def request_text(hint)
      text = +"Rebuild this chart as an rbplot Chart Spec v1 document."
      text << " Context from the user: #{hint}" if hint
      text
    end

    def system_prompt
      @system_prompt ||= <<~PROMPT
        You turn images of charts into rbplot Chart Spec v1 JSON documents so the chart can be redrawn.

        Rules:
        - Use only properties from the schema below. Top level: "schema": "rbplot.spec.v1", then title, subtitle, xlabel, ylabel, and "series" (or "axes" for several panels).
        - Each series is a plotting call: "type" plus the Ruby method's own parameter names (for a line: "x", "y", "label").
        - Copy every visible text exactly: title, axis labels, category names, legend labels.
        - Read values as precisely as the gridlines allow. Dates go in ISO 8601 ("2025-03-01").
        - Keep the chart type, the number of series and their order. Use "color" only when a series has a distinct, deliberate colour.
        - Put anything you had to estimate or could not read in "notes".

        Chart Spec v1 JSON Schema:
        #{JSON.generate(Agent::Spec.schema)}
      PROMPT
    end
  end
end
