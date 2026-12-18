# frozen_string_literal: true

module Rbplot
  module Fonts
    # Text shaping through the HarfBuzz C library, loaded with Fiddle when it is installed
    # (Debian/Ubuntu `libharfbuzz0b`, Homebrew `harfbuzz`). Nothing is compiled: when the
    # library is missing, `available?` is false and text is laid out character by character.
    module Shaper
      LIBRARY_NAMES = [
        "libharfbuzz.so.0", "libharfbuzz.so", "libharfbuzz.0.dylib", "/opt/homebrew/lib/libharfbuzz.0.dylib",
        "/usr/local/lib/libharfbuzz.0.dylib", "libharfbuzz-0.dll"
      ].freeze
      HB_MEMORY_MODE_READONLY = 1
      INFO_SIZE = 20     # hb_glyph_info_t: codepoint, mask, cluster, var1, var2
      POSITION_SIZE = 20 # hb_glyph_position_t: x_advance, y_advance, x_offset, y_offset, var

      @mutex = Mutex.new
      @fonts = {}

      class << self
        def available?
          !functions.nil?
        end

        # Disables HarfBuzz (tests use this to exercise the fallback path).
        def disable!
          @functions = false
        end

        def enable!
          @functions = nil
        end

        # Shapes one single-font run. Returns [[gid, cluster_byte, x_advance, x_offset, y_offset,
        # first_in_cluster], ...] in font units and visual order, or nil when HarfBuzz is absent.
        def shape(font, text)
          fn = functions
          return nil unless fn

          @mutex.synchronize do
            hb_font = hb_font_for(font, fn)
            buf = fn[:buffer_create].call
            begin
              bytes = text.encode("UTF-8").b
              fn[:buffer_add_utf8].call(buf, bytes, bytes.bytesize, 0, bytes.bytesize)
              fn[:buffer_guess].call(buf)
              fn[:shape].call(hb_font, buf, nil, 0)
              n = fn[:buffer_get_length].call(buf)
              return [] if n.zero?

              len = Fiddle::Pointer.malloc(Fiddle::SIZEOF_INT, Fiddle::RUBY_FREE)
              infos = fn[:get_infos].call(buf, len).to_str(n * INFO_SIZE).unpack("L5" * n)
              pos = fn[:get_positions].call(buf, len).to_str(n * POSITION_SIZE).unpack("l5" * n)
              seen = {}
              (0...n).map do |i|
                gid = infos[i * 5]
                cluster = infos[i * 5 + 2]
                first = !seen.key?(cluster)
                seen[cluster] = true
                [gid, cluster, pos[i * 5], pos[i * 5 + 2], pos[i * 5 + 3], first]
              end
            ensure
              fn[:buffer_destroy].call(buf)
            end
          end
        end

        def version
          fn = functions
          return nil unless fn

          fn[:version_string].call.to_s
        end

        private

        def functions
          return nil if @functions == false
          return @functions if @functions

          @mutex.synchronize { @functions ||= load_library || false }
          @functions || nil
        end

        def load_library
          require "fiddle"
          names = [ENV["RBPLOT_HARFBUZZ"], *LIBRARY_NAMES].compact.reject(&:empty?)
          lib = names.each do |name|
            break Fiddle.dlopen(name)
          rescue Fiddle::DLError
            next
          end
          return nil unless lib.is_a?(Fiddle::Handle)

          vp = Fiddle::TYPE_VOIDP
          int = Fiddle::TYPE_INT
          uint = -Fiddle::TYPE_INT
          f = ->(sym, args, ret) { Fiddle::Function.new(lib[sym], args, ret) }
          {
            blob_create: f.call("hb_blob_create", [vp, uint, int, vp, vp], vp),
            face_create: f.call("hb_face_create", [vp, uint], vp),
            font_create: f.call("hb_font_create", [vp], vp),
            font_set_scale: f.call("hb_font_set_scale", [vp, int, int], Fiddle::TYPE_VOID),
            buffer_create: f.call("hb_buffer_create", [], vp),
            buffer_destroy: f.call("hb_buffer_destroy", [vp], Fiddle::TYPE_VOID),
            buffer_add_utf8: f.call("hb_buffer_add_utf8", [vp, vp, int, uint, int], Fiddle::TYPE_VOID),
            buffer_guess: f.call("hb_buffer_guess_segment_properties", [vp], Fiddle::TYPE_VOID),
            shape: f.call("hb_shape", [vp, vp, vp, uint], Fiddle::TYPE_VOID),
            buffer_get_length: f.call("hb_buffer_get_length", [vp], uint),
            get_infos: f.call("hb_buffer_get_glyph_infos", [vp, vp], vp),
            get_positions: f.call("hb_buffer_get_glyph_positions", [vp, vp], vp),
            version_string: f.call("hb_version_string", [], vp)
          }
        rescue LoadError, Fiddle::DLError
          nil
        end

        # One hb_font per TrueType object; the font bytes are copied to memory HarfBuzz can
        # keep (the copy lives as long as the process, like the font cache itself).
        def hb_font_for(font, fn)
          @fonts[font.object_id] ||= begin
            data = font.data
            mem = Fiddle::Pointer.malloc(data.bytesize)
            mem[0, data.bytesize] = data
            blob = fn[:blob_create].call(mem, data.bytesize, HB_MEMORY_MODE_READONLY, nil, nil)
            face = fn[:face_create].call(blob, font.face_index)
            hb = fn[:font_create].call(face)
            fn[:font_set_scale].call(hb, font.units_per_em, font.units_per_em)
            [hb, mem, font]
          end
          @fonts[font.object_id][0]
        end
      end
    end
  end
end
