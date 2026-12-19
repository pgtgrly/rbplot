# frozen_string_literal: true

module Rbplot
  # Advance widths (1/1000 em) from the Adobe Helvetica and Helvetica-Bold AFM metrics,
  # used to measure text for layout, legends, label collision checks and PDF output.
  module TextMetrics
    REGULAR = {
      " " => 278, "!" => 278, "\"" => 355, "#" => 556, "$" => 556, "%" => 889, "&" => 667, "'" => 222,
      "(" => 333, ")" => 333, "*" => 389, "+" => 584, "," => 278, "-" => 333, "." => 278, "/" => 278,
      "0" => 556, "1" => 556, "2" => 556, "3" => 556, "4" => 556, "5" => 556, "6" => 556, "7" => 556,
      "8" => 556, "9" => 556, ":" => 278, ";" => 278, "<" => 584, "=" => 584, ">" => 584, "?" => 556,
      "@" => 1015, "A" => 667, "B" => 667, "C" => 722, "D" => 722, "E" => 667, "F" => 611, "G" => 778,
      "H" => 722, "I" => 278, "J" => 500, "K" => 667, "L" => 556, "M" => 833, "N" => 722, "O" => 778,
      "P" => 667, "Q" => 778, "R" => 722, "S" => 667, "T" => 611, "U" => 722, "V" => 667, "W" => 944,
      "X" => 667, "Y" => 667, "Z" => 611, "[" => 278, "\\" => 278, "]" => 278, "^" => 469, "_" => 556,
      "`" => 222, "a" => 556, "b" => 556, "c" => 500, "d" => 556, "e" => 556, "f" => 278, "g" => 556,
      "h" => 556, "i" => 222, "j" => 222, "k" => 500, "l" => 222, "m" => 833, "n" => 556, "o" => 556,
      "p" => 556, "q" => 556, "r" => 333, "s" => 500, "t" => 278, "u" => 556, "v" => 500, "w" => 722,
      "x" => 500, "y" => 500, "z" => 500, "{" => 334, "|" => 260, "}" => 334, "~" => 584, "¢" => 556,
      "£" => 556, "¥" => 556, "§" => 556, "©" => 737, "¬" => 584, "®" => 737, "°" => 400, "±" => 584,
      "µ" => 556, "·" => 278, "¼" => 834, "½" => 834, "¾" => 834, "Ä" => 667, "Ö" => 778, "×" => 584,
      "Ü" => 722, "ß" => 611, "à" => 556, "á" => 556, "ä" => 556, "å" => 556, "ç" => 500, "è" => 556,
      "é" => 556, "ñ" => 556, "ö" => 556, "÷" => 584, "ø" => 611, "ü" => 556, "–" => 556, "—" => 1000,
      "“" => 333, "”" => 333, "•" => 350, "…" => 1000, "€" => 556, "™" => 1000, "−" => 584
    }.freeze

    BOLD = {
      " " => 278, "!" => 333, "\"" => 474, "#" => 556, "$" => 556, "%" => 889, "&" => 722, "'" => 278,
      "(" => 333, ")" => 333, "*" => 389, "+" => 584, "," => 278, "-" => 333, "." => 278, "/" => 278,
      "0" => 556, "1" => 556, "2" => 556, "3" => 556, "4" => 556, "5" => 556, "6" => 556, "7" => 556,
      "8" => 556, "9" => 556, ":" => 333, ";" => 333, "<" => 584, "=" => 584, ">" => 584, "?" => 611,
      "@" => 975, "A" => 722, "B" => 722, "C" => 722, "D" => 722, "E" => 667, "F" => 611, "G" => 778,
      "H" => 722, "I" => 278, "J" => 556, "K" => 722, "L" => 611, "M" => 833, "N" => 722, "O" => 778,
      "P" => 667, "Q" => 778, "R" => 722, "S" => 667, "T" => 611, "U" => 722, "V" => 667, "W" => 944,
      "X" => 667, "Y" => 667, "Z" => 611, "[" => 333, "\\" => 278, "]" => 333, "^" => 584, "_" => 556,
      "`" => 278, "a" => 556, "b" => 611, "c" => 556, "d" => 611, "e" => 556, "f" => 333, "g" => 611,
      "h" => 611, "i" => 278, "j" => 278, "k" => 556, "l" => 278, "m" => 889, "n" => 611, "o" => 611,
      "p" => 611, "q" => 611, "r" => 389, "s" => 556, "t" => 333, "u" => 611, "v" => 556, "w" => 778,
      "x" => 556, "y" => 556, "z" => 500, "{" => 389, "|" => 280, "}" => 389, "~" => 584, "¢" => 556,
      "£" => 556, "¥" => 556, "§" => 556, "©" => 737, "¬" => 584, "®" => 737, "°" => 400, "±" => 584,
      "µ" => 611, "·" => 278, "¼" => 834, "½" => 834, "¾" => 834, "Ä" => 722, "Ö" => 778, "×" => 584,
      "Ü" => 722, "ß" => 611, "à" => 556, "á" => 556, "ä" => 556, "å" => 556, "ç" => 556, "è" => 556,
      "é" => 556, "ñ" => 611, "ö" => 611, "÷" => 584, "ø" => 611, "ü" => 611, "–" => 556, "—" => 1000,
      "“" => 500, "”" => 500, "•" => 350, "…" => 1000, "€" => 556, "™" => 1000, "−" => 584
    }.freeze

    # Characters not in the table: CJK and other wide scripts take a full em,
    # everything else the average lowercase width.
    WIDE = /[\u1100-\u115F\u2E80-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE4F\uFF00-\uFF60\uFFE0-\uFFE6]/.freeze

    module_function

    # Width in pixels of `text` (math markup such as `x^2` or `\\alpha` is resolved first).
    def width(text, size:, bold: false)
      table = bold ? BOLD : REGULAR
      str = MathText.to_unicode(utf8(text.to_s))
      # Scripts the built-in fonts lack are measured as shaped by the TrueType font that
      # PNG and PDF output will draw them with (see Fonts).
      if Fonts.needed?(str) && Fonts.available? && Fonts.covers?(str, bold: bold)
        return Fonts.layout(str, size: size.to_f, bold: bold).width
      end

      units = 0
      str.each_char do |ch|
        units += table[ch] || (ch.match?(WIDE) ? 1000 : 556)
      end
      units * size.to_f / 1000.0
    end

    # Word-wraps `text` to at most `max_lines` lines no wider than `max_width` pixels;
    # the last line ends in an ellipsis if text remains.
    def wrap(text, size:, max_width:, bold: false, max_lines: 2)
      str = text.to_s
      return [str] if max_width <= 0 || width(str, size: size, bold: bold) <= max_width

      lines = []
      current = +""
      str.split(/\s+/).each do |word|
        candidate = current.empty? ? word : "#{current} #{word}"
        if width(candidate, size: size, bold: bold) <= max_width || current.empty?
          current = candidate
        else
          lines << current
          current = word.dup
        end
      end
      lines << current unless current.empty?
      return lines if lines.length <= max_lines

      kept = lines.first(max_lines)
      last = "#{kept[-1]} #{lines[max_lines..].join(' ')}"
      last = last[0...-1] while last.length > 1 && width("#{last}…", size: size, bold: bold) > max_width
      kept[-1] = "#{last.rstrip}…"
      kept
    end

    # Text in another encoding (the PDF backend measures its Windows-1252 strings) as UTF-8,
    # so the width table and the script checks can read it.
    def utf8(str)
      return str if str.encoding == Encoding::UTF_8 || str.ascii_only?
      return str.dup.force_encoding(Encoding::UTF_8).scrub("?") if str.encoding == Encoding::BINARY

      str.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "?")
    end

    # Width of the widest string in `texts`.
    def max_width(texts, size:, bold: false)
      texts.map { |t| width(t, size: size, bold: bold) }.max || 0.0
    end
  end
end
