# frozen_string_literal: true

require "json"
require "zlib"

module Rbplot
  # Chart Spec carried inside rendered images, so a chart can be rebuilt from the file:
  #
  #   fig.to_svg(embed_spec: true)        # or Rbplot.configure { |c| c.embed_spec = true }
  #   fig.save("q4.png", embed_spec: true)
  #   Rbplot.from_image("q4.png")         # => the original Figure, exactly
  #
  # SVG gets <metadata id="rbplot-spec">, PNG a tEXt chunk keyed "rbplot-spec"; both hold
  # base64 of zlib-compressed spec JSON. Images without one can be read by a vision model
  # (see Rbplot::Vision) when `vision: true`.
  module ImageSpec
    KEY = "rbplot-spec"
    PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b

    module_function

    def pack(spec)
      [Zlib::Deflate.deflate(JSON.generate(spec))].pack("m0")
    end

    def unpack(text)
      JSON.parse(Zlib::Inflate.inflate(text.unpack1("m0")))
    end

    def embed_svg(svg, spec)
      meta = %(<metadata id="#{KEY}" data-format="rbplot.spec.v1+zlib+base64">#{pack(spec)}</metadata>)
      svg.sub(/(<svg\b[^>]*>)/) { "#{Regexp.last_match(1)}\n  #{meta}" }
    end

    def embed_png(png, spec)
      png = png.b
      iend = png.rindex("IEND".b) or raise InvalidDataError, "not a PNG"
      chunk = Raster.png_chunk("tEXt", "#{KEY}\x00#{pack(spec)}")
      png.byteslice(0, iend - 4) + chunk + png.byteslice(iend - 4, png.bytesize)
    end

    # The embedded spec (a Hash) from SVG text or PNG bytes, or nil.
    def extract(data)
      bytes = data.b
      if bytes.start_with?(PNG_SIGNATURE)
        png_text(bytes)[KEY]&.then { |t| unpack(t) }
      elsif (m = data.to_s.force_encoding("UTF-8").scrub.match(%r{<metadata id="#{KEY}"[^>]*>([A-Za-z0-9+/=\s]+)</metadata>}))
        unpack(m[1].delete(" \n\t"))
      end
    rescue Zlib::Error, JSON::ParserError, ArgumentError
      nil
    end

    def png_text(bytes)
      out = {}
      pos = 8
      while pos + 8 <= bytes.bytesize
        len = bytes.byteslice(pos, 4).unpack1("N")
        type = bytes.byteslice(pos + 4, 4)
        if type == "tEXt"
          keyword, text = bytes.byteslice(pos + 8, len).split("\x00".b, 2)
          out[keyword.force_encoding("ISO-8859-1").encode("UTF-8")] = text
        end
        break if type == "IEND"

        pos += 12 + len
      end
      out
    end

    def media_type(bytes)
      b = bytes.b
      if b.start_with?(PNG_SIGNATURE) then "image/png"
      elsif b.start_with?("\xFF\xD8".b) then "image/jpeg"
      elsif b.start_with?("GIF8".b) then "image/gif"
      elsif b.byteslice(0, 4) == "RIFF".b && b.byteslice(8, 4) == "WEBP".b then "image/webp"
      elsif b.lstrip.start_with?("<svg".b, "<?xml".b) then "image/svg+xml"
      end
    end
  end

  # Rebuilds a Figure from an image: exactly when rbplot embedded its spec, otherwise
  # (with vision: true) by asking a vision model to read the chart.
  def self.from_image(source, vision: false, **vision_opts)
    bytes = source.is_a?(String) && !source.include?("\x00") && source.length < 4096 && File.file?(source) ? File.binread(source) : source.to_s.b
    if (spec = ImageSpec.extract(bytes))
      return from_spec(spec)
    end
    raise InvalidDataError, "No embedded rbplot spec in this image; pass vision: true to read it with a model" unless vision

    Vision.figure_from_image(bytes, **vision_opts)
  end
end
