# frozen_string_literal: true

require "base64"
require_relative "artist/figure"
require_relative "backends/svg_backend"
require_relative "backends/png_backend"

module Rbplot
  # Zero-dependency pure-Ruby animation engine supporting:
  # - CSS `@keyframes` animated SVG (`to_svg`, `save("anim.svg")`) — zero JS, crisp vector frames
  # - Spec-compliant pure-Ruby GIF89a (`to_gif`, `save("anim.gif")`) — variable-width LZW compression + NETSCAPE2.0 loop
  #
  # Usage:
  #   anim = Rbplot::Animation.new(frames: 0..15, fps: 10, figsize: [6, 3.6]) do |fig, ax, i|
  #     ax.title = "Signal Phase (t = #{i})"
  #     ax.plot(xs, xs.map { |x| Math.sin(x + i * 0.35) })
  #     ax.set_ylim(-1.2, 1.2)
  #   end
  #   anim.save("signal.svg")
  #   anim.save("signal.gif")
  class Animation
    attr_reader :frames, :fps, :loop_count, :figure_opts

    def initialize(frames:, fps: 8, loop: 0, **figure_opts, &builder)
      @frames = frames.respond_to?(:to_a) ? frames.to_a : Array(frames)
      raise InvalidDataError, "Animation requires at least 1 frame" if @frames.empty?

      @fps = [fps.to_f, 0.5].max
      @loop_count = loop.to_i
      @figure_opts = figure_opts
      @builder = builder
    end

    # Builds all Figure frames lazily.
    def render_figures
      @frames.map do |frame|
        if frame.is_a?(Figure)
          frame
        else
          raise ArgumentError, "Animation requires a block when frames are not Figure instances" unless @builder

          fig, ax = Figure.subplots(1, 1, **@figure_opts)
          if @builder.arity == 2
            @builder.call(fig, frame)
          else
            @builder.call(fig, ax, frame)
          end
          fig
        end
      end
    end

    # Generates a self-contained CSS `@keyframes` animated vector SVG (zero JS!).
    def to_svg
      figs = render_figures
      n = figs.length
      w = figs.first.width
      h = figs.first.height
      total_sec = (n / @fps).round(3)
      uid = "rpanim#{object_id.abs.to_s(16)}"

      css_rules = []
      css_rules << ".#{uid}-f { opacity: 0; animation: #{uid}-step #{total_sec}s steps(1, end) infinite; }"
      n.times do |i|
        delay = -((n - i) / @fps).round(4)
        css_rules << ".#{uid}-f#{i} { animation-delay: #{delay}s; }"
      end
      pct_on = (100.0 / n).round(4)
      css_rules << "@keyframes #{uid}-step { 0% { opacity: 1; } #{pct_on}% { opacity: 0; } 100% { opacity: 0; } }"

      groups = figs.each_with_index.map do |fig, i|
        svg = fig.to_svg
        inner = svg[/<svg[^>]*>(.*)<\/svg>/m, 1] || ""
        %(  <g class="#{uid}-f #{uid}-f#{i}">\n#{inner}\n  </g>)
      end

      <<~SVG
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{w} #{h}" role="img" style="width:100%;height:auto;max-width:#{w}px;display:block;">
          <style>#{css_rules.join(" ")}</style>
        #{groups.join("\n")}
        </svg>
      SVG
    end

    # Generates a binary pure-Ruby GIF89a animation with variable-width LZW compression.
    def to_gif
      figs = render_figures
      w = figs.first.width
      h = figs.first.height
      delay_cs = [(100.0 / @fps).round, 2].max

      # Build uniform 256-color palette (6x6x6 RGB web cube = 216 + 40 grayscale ramp = 256)
      palette = build_palette_256
      lut_cache = {}

      gif = +"GIF89a".b
      # Logical Screen Descriptor: width, height, packed (GCT flag=1, color res=7, size=7 -> 256), bg=0, aspect=0
      gif << [w, h, 0xF7, 0, 0].pack("vvCCC")
      # Global Color Table (256 * 3 bytes)
      palette.each { |r, g, b| gif << [r, g, b].pack("CCC") }

      # NETSCAPE2.0 Application Extension for looping
      gif << "\x21\xFF\x0BNETSCAPE2.0\x03\x01".b
      gif << [@loop_count, 0].pack("vC")

      figs.each do |fig|
        png_backend = Backends::PngBackend.new(fig, native: false)
        fig.render_to(png_backend)
        rgba = png_backend.rgba_buffer
        indices = quantize_rgba(rgba, w * h, palette, lut_cache)

        # Graphic Control Extension: delay in 1/100s, disposal=1 (do not dispose)
        gif << "\x21\xF9\x04\x04".b
        gif << [delay_cs, 0, 0].pack("vCC")

        # Image Descriptor
        gif << "\x2C".b
        gif << [0, 0, w, h, 0].pack("vvvvC")

        # LZW Minimum Code Size = 8 + compressed sub-blocks
        gif << "\x08".b
        gif << lzw_encode_subblocks(indices, 8)
      end

      gif << "\x3B".b # GIF Trailer
      gif
    end

    def to_gif_data_uri
      "data:image/gif;base64,#{Base64.strict_encode64(to_gif)}"
    end

    def save(path)
      ext = File.extname(path.to_s).downcase
      if ext == ".gif"
        File.binwrite(path, to_gif)
      else
        File.write(path, to_svg)
      end
      path
    end

    private

    def build_palette_256
      pal = []
      levels = [0, 51, 102, 153, 204, 255]
      levels.each do |r|
        levels.each do |g|
          levels.each { |b| pal << [r, g, b] }
        end
      end
      # Fill remaining 40 slots with crisp warm/neutral grays & Impeccable accents
      40.times do |i|
        v = (i * 255.0 / 39.0).round
        pal << [v, v, v]
      end
      pal
    end

    def quantize_rgba(rgba, pixel_count, palette, cache)
      out = Array.new(pixel_count, 0)
      idx = 0
      p = 0
      while p < pixel_count
        r = rgba.getbyte(idx)
        g = rgba.getbyte(idx + 1)
        b = rgba.getbyte(idx + 2)
        key = (r << 16) | (g << 8) | b
        ci = cache[key]
        unless ci
          # Fast exact match on grayscale or 6x6x6 cube
          if (r - g).abs <= 4 && (g - b).abs <= 4
            ci = 216 + ((r * 39.0 / 255.0).round.clamp(0, 39))
          else
            ri = (r * 5.0 / 255.0).round
            gi = (g * 5.0 / 255.0).round
            bi = (b * 5.0 / 255.0).round
            ci = ri * 36 + gi * 6 + bi
          end
          cache[key] = ci
        end
        out[p] = ci
        idx += 4
        p += 1
      end
      out
    end

    # Spec-compliant GIF variable-width LZW encoder (9..12-bit codes packed LSB-first into <=255B sub-blocks).
    def lzw_encode_subblocks(indices, min_code_size)
      clear_code = 1 << min_code_size
      eoi_code = clear_code + 1
      next_code = eoi_code + 1
      code_size = min_code_size + 1
      max_code = (1 << code_size) - 1

      dict = {}
      bit_buf = 0
      bit_count = 0
      bytes = String.new(encoding: Encoding::BINARY)

      emit_code = lambda do |code|
        bit_buf |= (code << bit_count)
        bit_count += code_size
        while bit_count >= 8
          bytes << (bit_buf & 0xFF).chr
          bit_buf >>= 8
          bit_count -= 8
        end
      end

      emit_code.call(clear_code)
      return pack_subblocks(bytes) if indices.empty?

      prefix = indices[0]
      i = 1
      n = indices.length
      while i < n
        k = indices[i]
        pair_key = (prefix << 8) | k
        found = dict[pair_key]
        if found
          prefix = found
        else
          emit_code.call(prefix)
          if next_code < 4096
            dict[pair_key] = next_code
            next_code += 1
            if next_code > max_code + 1 && code_size < 12
              code_size += 1
              max_code = (1 << code_size) - 1
            end
          else
            emit_code.call(clear_code)
            dict.clear
            next_code = eoi_code + 1
            code_size = min_code_size + 1
            max_code = (1 << code_size) - 1
          end
          prefix = k
        end
        i += 1
      end

      emit_code.call(prefix)
      emit_code.call(eoi_code)
      bytes << (bit_buf & 0xFF).chr if bit_count > 0

      pack_subblocks(bytes)
    end

    def pack_subblocks(bytes)
      out = String.new(encoding: Encoding::BINARY)
      pos = 0
      len = bytes.bytesize
      while pos < len
        chunk = [255, len - pos].min
        out << chunk.chr
        out << bytes.byteslice(pos, chunk)
        pos += chunk
      end
      out << "\x00".b
      out
    end
  end
end
