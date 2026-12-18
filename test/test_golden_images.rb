# frozen_string_literal: true

require "minitest/autorun"
require "zlib"
require "fileutils"
require "rbplot"
require_relative "golden_gallery"

# Golden-image visual regression tests.
#
# Every chart in GoldenGallery is rendered with the pure-Ruby PNG rasterizer and
# compared pixel-by-pixel against test/golden/<name>.png.
#
#   bundle exec rake golden:update   # re-record after an intentional visual change
#
# On failure the actual render and a red diff mask are written to tmp/golden_failures/
# so the change can be inspected (and the golden re-recorded if it is intended).
class TestGoldenImages < Minitest::Test
  GOLDEN_DIR = File.expand_path("golden", __dir__)
  FAILURE_DIR = File.expand_path("../tmp/golden_failures", __dir__)
  CHANNEL_TOLERANCE = 8
  # Share of pixels allowed to differ beyond CHANNEL_TOLERANCE (absorbs libm
  # differences in the last float bits across platforms and Ruby versions).
  MAX_DIFF_RATIO = 0.002

  def self.update?
    ENV["RBPLOT_UPDATE_GOLDEN"] == "1"
  end

  def render_rgba(fig)
    backend = Rbplot::Backends::PngBackend.new(fig, native: false)
    fig.render_to(backend)
    [backend.to_png, backend.rgba_buffer, fig.width.to_i, fig.height.to_i]
  end

  GoldenGallery::CHARTS.each do |name, builder|
    define_method("test_golden_#{name}") do
      # Goldens always use the library defaults, whatever other tests did to global style.
      png, rgba, = Rbplot::Style.context(:impeccable) { render_rgba(builder.call) }
      path = File.join(GOLDEN_DIR, "#{name}.png")

      if self.class.update? || !File.exist?(path)
        FileUtils.mkdir_p(GOLDEN_DIR)
        File.binwrite(path, png)
        skip "recorded golden #{name}.png" unless self.class.update?
        next
      end

      gw, gh, golden = PngDecoder.decode(File.binread(path))
      aw, ah, = PngDecoder.decode(png)
      assert_equal [gw, gh], [aw, ah], "#{name}: canvas size changed"

      diff_px, mask = compare(golden, rgba)
      ratio = diff_px.to_f / (gw * gh)
      return if ratio <= MAX_DIFF_RATIO

      FileUtils.mkdir_p(FAILURE_DIR)
      File.binwrite(File.join(FAILURE_DIR, "#{name}.actual.png"), png)
      File.binwrite(File.join(FAILURE_DIR, "#{name}.diff.png"), PngDecoder.encode(gw, gh, mask))
      flunk format("%s: %.3f%% of pixels changed (limit %.3f%%). See tmp/golden_failures/%s.*.png; " \
                   "run `rake golden:update` if the change is intended.",
                   name, ratio * 100, MAX_DIFF_RATIO * 100, name)
    end
  end

  def compare(expected, actual)
    a = expected.bytes
    b = actual.bytes
    mask = String.new(capacity: a.size, encoding: Encoding::BINARY)
    diff = 0
    i = 0
    while i < a.size
      d = [(a[i] - b[i]).abs, (a[i + 1] - b[i + 1]).abs, (a[i + 2] - b[i + 2]).abs].max
      if d > CHANNEL_TOLERANCE
        diff += 1
        mask << [230, 30, 30, 255].pack("C4")
      else
        g = 255 - (255 - ((a[i] + a[i + 1] + a[i + 2]) / 3)) / 4
        mask << [g, g, g, 255].pack("C4")
      end
      i += 4
    end
    [diff, mask]
  end

  # Minimal 8-bit RGBA PNG codec (all five scanline filters) for test comparisons.
  module PngDecoder
    module_function

    def decode(data)
      raise ArgumentError, "not a PNG" unless data.byteslice(0, 8) == "\x89PNG\r\n\x1A\n".b

      pos = 8
      width = height = nil
      idat = +"".b
      while pos < data.bytesize
        len = data.byteslice(pos, 4).unpack1("N")
        type = data.byteslice(pos + 4, 4)
        body = data.byteslice(pos + 8, len)
        case type
        when "IHDR"
          width, height, depth, color = body.unpack("N2C2")
          raise ArgumentError, "only 8-bit RGBA supported" unless depth == 8 && color == 6
        when "IDAT" then idat << body
        end
        pos += 12 + len
      end

      raw = Zlib::Inflate.inflate(idat).bytes
      stride = width * 4
      out = Array.new(height * stride, 0)
      height.times do |y|
        filter = raw[y * (stride + 1)]
        src = y * (stride + 1) + 1
        dst = y * stride
        stride.times do |x|
          left = x >= 4 ? out[dst + x - 4] : 0
          up = y.positive? ? out[dst - stride + x] : 0
          ul = x >= 4 && y.positive? ? out[dst - stride + x - 4] : 0
          v = raw[src + x]
          out[dst + x] = case filter
                         when 0 then v
                         when 1 then (v + left) & 0xFF
                         when 2 then (v + up) & 0xFF
                         when 3 then (v + ((left + up) >> 1)) & 0xFF
                         when 4 then (v + paeth(left, up, ul)) & 0xFF
                         else raise ArgumentError, "bad filter #{filter}"
                         end
        end
      end
      [width, height, out.pack("C*")]
    end

    def paeth(a, b, c)
      p = a + b - c
      pa = (p - a).abs
      pb = (p - b).abs
      pc = (p - c).abs
      return a if pa <= pb && pa <= pc

      pb <= pc ? b : c
    end

    def encode(width, height, rgba)
      stride = width * 4
      raw = +"".b
      height.times { |y| raw << "\x00".b << rgba.byteslice(y * stride, stride) }
      chunk = lambda do |type, body|
        [body.bytesize].pack("N") + type.b + body + [Zlib.crc32(type.b + body)].pack("N")
      end
      "\x89PNG\r\n\x1A\n".b + chunk.call("IHDR", [width, height, 8, 6, 0, 0, 0].pack("N2C5")) +
        chunk.call("IDAT", Zlib::Deflate.deflate(raw)) + chunk.call("IEND", "".b)
    end
  end
end
