# frozen_string_literal: true

module Rbplot
  # Lightweight TeX/Matplotlib-compatible math text parser & Unicode converter.
  #
  # Supports:
  # - Greek letters & math symbols (`\alpha`, `\beta`, `\mu`, `\sigma`, `\Delta`,
  #   `\pm`, `\times`, `\approx`, `\leq`, `\geq`, `\infty`, `\degree`, `\sum`, `\int`, etc.)
  # - Superscripts (`10^3`, `10^{-3}`, `R^2`, `m/s^2`, `$x^{n+1}$`)
  # - Subscripts (`CO_{2}`, `p_{99}`, `$CO_2$`, `$x_i$`)
  # - Inline `$...$` math spans (strips `$` delimiters, enables single-char `_` subscripts)
  # - Safe for Ruby/Rails snake_case identifiers outside `$...$` (`active_users` stays literal)
  #
  # Produces structured runs for SVG `<tspan>` rendering AND a crisp Unicode fallback
  # for PDF, PNG, Terminal, and GR backends.
  module MathText
    Run = Struct.new(:text, :script, keyword_init: true)

    SYMBOLS = {
      # Lowercase Greek
      "alpha" => "\u03b1", "beta" => "\u03b2", "gamma" => "\u03b3", "delta" => "\u03b4",
      "epsilon" => "\u03b5", "varepsilon" => "\u03b5", "zeta" => "\u03b6", "eta" => "\u03b7",
      "theta" => "\u03b8", "vartheta" => "\u03d1", "iota" => "\u03b9", "kappa" => "\u03ba",
      "lambda" => "\u03bb", "mu" => "\u03bc", "nu" => "\u03bd", "xi" => "\u03be",
      "omicron" => "\u03bf", "pi" => "\u03c0", "rho" => "\u03c1", "sigma" => "\u03c3",
      "tau" => "\u03c4", "upsilon" => "\u03c5", "phi" => "\u03c6", "varphi" => "\u03d5",
      "chi" => "\u03c7", "psi" => "\u03c8", "omega" => "\u03c9",
      # Uppercase Greek
      "Gamma" => "\u0393", "Delta" => "\u0394", "Theta" => "\u0398", "Lambda" => "\u039b",
      "Xi" => "\u039e", "Pi" => "\u03a0", "Sigma" => "\u03a3", "Upsilon" => "\u03a5",
      "Phi" => "\u03a6", "Psi" => "\u03a8", "Omega" => "\u03a9",
      # Operators & relations
      "pm" => "\u00b1", "mp" => "\u2213", "times" => "\u00d7", "div" => "\u00f7",
      "cdot" => "\u00b7", "circ" => "\u2218", "degree" => "\u00b0", "deg" => "\u00b0",
      "approx" => "\u2248", "sim" => "\u223c", "equiv" => "\u2261", "neq" => "\u2260",
      "ne" => "\u2260", "leq" => "\u2264", "le" => "\u2264", "geq" => "\u2265", "ge" => "\u2265",
      "ll" => "\u226a", "gg" => "\u226b", "propto" => "\u221d",
      "infty" => "\u221e", "partial" => "\u2202", "nabla" => "\u2207",
      "sum" => "\u2211", "prod" => "\u220f", "int" => "\u222b", "sqrt" => "\u221a",
      "in" => "\u2208", "notin" => "\u2209", "subset" => "\u2282", "subseteq" => "\u2286",
      "cup" => "\u222a", "cap" => "\u2229", "forall" => "\u2200", "exists" => "\u2203",
      "emptyset" => "\u2205", "to" => "\u2192", "rightarrow" => "\u2192", "leftarrow" => "\u2190",
      "leftrightarrow" => "\u2194", "Rightarrow" => "\u21d2", "Leftrightarrow" => "\u21d4",
      "micro" => "\u00b5", "ohm" => "\u2126", "angstrom" => "\u212b",
      "permille" => "\u2030", "euro" => "\u20ac", "pound" => "\u00a3", "yen" => "\u00a5",
      "ldots" => "\u2026", "cdots" => "\u22ef"
    }.freeze

    SUPERSCRIPT_MAP = {
      "0" => "\u2070", "1" => "\u00b9", "2" => "\u00b2", "3" => "\u00b3",
      "4" => "\u2074", "5" => "\u2075", "6" => "\u2076", "7" => "\u2077",
      "8" => "\u2078", "9" => "\u2079", "+" => "\u207a", "-" => "\u207b",
      "=" => "\u207c", "(" => "\u207d", ")" => "\u207e", "n" => "\u207f",
      "i" => "\u2071"
    }.freeze

    SUBSCRIPT_MAP = {
      "0" => "\u2080", "1" => "\u2081", "2" => "\u2082", "3" => "\u2083",
      "4" => "\u2084", "5" => "\u2085", "6" => "\u2086", "7" => "\u2087",
      "8" => "\u2088", "9" => "\u2089", "+" => "\u208a", "-" => "\u208b",
      "=" => "\u208c", "(" => "\u208d", ")" => "\u208e", "a" => "\u2090",
      "e" => "\u2091", "o" => "\u2092", "x" => "\u2093", "i" => "\u1d62",
      "j" => "\u2c7c", "k" => "\u2096", "m" => "\u2098", "n" => "\u2099",
      "p" => "\u209a", "s" => "\u209b", "t" => "\u209c"
    }.freeze

    SYMBOL_RE = /\\([A-Za-z]+)/.freeze
    FAST_CHECK_RE = /[\^\\$]|_\{/.freeze

    module_function

    # Fast check for whether a string contains any math/TeX markup.
    def has_math?(str)
      s = str.to_s
      return false if s.empty?

      FAST_CHECK_RE.match?(s)
    end

    # Parses text into an array of `Run(text:, script:)` where `script` is
    # `:normal`, `:sup`, or `:sub`.
    def parse(str)
      s = str.to_s
      return [Run.new(text: s, script: :normal)] unless has_math?(s)

      runs = []
      in_math = false
      i = 0
      len = s.length
      buf = +""

      flush_normal = lambda do
        unless buf.empty?
          runs << Run.new(text: buf.dup, script: :normal)
          buf.clear
        end
      end

      while i < len
        ch = s[i]

        # Toggle inline `$...$` only when a matching closing `$` exists ahead (so `$120K` stays currency!)
        if ch == "$"
          if in_math
            in_math = false
            i += 1
            next
          elsif (close_idx = find_closing_dollar(s, i + 1))
            # Treat as math span if inner text contains math indicators or letters (not pure currency like "$10 to $20")
            inner = s[(i + 1)...close_idx]
            if looks_like_math_span?(inner)
              in_math = true
              i += 1
              next
            end
          end
        end

        # Backslash LaTeX command
        if ch == "\\" && i + 1 < len && s[i + 1] =~ /[A-Za-z]/
          m = s.match(/\G\\([A-Za-z]+)/, i)
          if m && SYMBOLS.key?(m[1])
            buf << SYMBOLS[m[1]]
            i += m[0].length
            next
          end
        end

        # Superscript: `^{...}` or `^-?\d+` or `^[A-Za-z0-9+\-]`
        if ch == "^" && i + 1 < len
          content, next_i = consume_script_arg(s, i + 1, allow_signed_number: true)
          if content
            flush_normal.call
            runs << Run.new(text: expand_symbols(content), script: :sup)
            i = next_i
            next
          end
        end

        # Subscript: `_{...}` anywhere, or `_x` inside `$...$` math mode
        if ch == "_" && i + 1 < len && (s[i + 1] == "{" || in_math)
          content, next_i = consume_script_arg(s, i + 1, allow_signed_number: in_math)
          if content
            flush_normal.call
            runs << Run.new(text: expand_symbols(content), script: :sub)
            i = next_i
            next
          end
        end

        buf << ch
        i += 1
      end

      flush_normal.call
      merge_adjacent_runs(runs)
    end

    # Converts math markup to a single clean Unicode string (used by PDF/PNG/Terminal/GR backends).
    def to_unicode(str)
      s = str.to_s
      return s unless has_math?(s)

      parse(s).map do |run|
        case run.script
        when :sup
          map_script(run.text, SUPERSCRIPT_MAP, fallback_prefix: "^")
        when :sub
          map_script(run.text, SUBSCRIPT_MAP, fallback_prefix: "_")
        else
          run.text
        end
      end.join
    end

    # Approximate display character width (excluding hidden markup tokens).
    def display_length(str)
      parse(str).sum do |run|
        run.script == :normal ? run.text.length : (run.text.length * 0.72)
      end
    end

    def expand_symbols(str)
      str.gsub(SYMBOL_RE) { |m| SYMBOLS[$1] || m }
    end

    def find_closing_dollar(s, start_idx)
      idx = s.index("$", start_idx)
      return nil unless idx && idx > start_idx

      idx
    end

    def looks_like_math_span?(inner)
      return false if inner.empty?
      return false if inner.start_with?(" ") || inner.end_with?(" ")
      # Currency phrases like "$10 to $20" or "$50K / $100K" start with digits followed by space/words
      return false if inner =~ /\A[\d,.]+[KMBTkmbt]?\s/

      inner.include?("\\") || inner.include?("^") || inner.include?("_") || inner.match?(/\A[A-Za-z0-9\s=+\-*\/().,<>|]+\z/)
    end

    def consume_script_arg(s, idx, allow_signed_number:)
      if s[idx] == "{"
        depth = 1
        j = idx + 1
        while j < s.length && depth > 0
          depth += 1 if s[j] == "{"
          depth -= 1 if s[j] == "}"
          j += 1
        end
        return [s[(idx + 1)...(j - 1)], j] if depth.zero?

        return [nil, idx]
      end

      if allow_signed_number && (m = s.match(/\G(-?\d+)/, idx))
        return [m[1], idx + m[1].length]
      end

      if s[idx] =~ /[A-Za-z0-9+\-]/
        return [s[idx], idx + 1]
      end

      [nil, idx]
    end

    def map_script(text, table, fallback_prefix:)
      mapped = text.chars.map { |c| table[c] }
      return mapped.join if mapped.all?

      # Fallback cleanly when characters lack Unicode super/subscript codepoints
      text.length == 1 ? "#{fallback_prefix}#{text}" : "#{fallback_prefix}(#{text})"
    end

    def merge_adjacent_runs(runs)
      return [Run.new(text: "", script: :normal)] if runs.empty?

      merged = []
      runs.each do |r|
        if !merged.empty? && merged.last.script == r.script
          merged.last.text = "#{merged.last.text}#{r.text}"
        else
          merged << r
        end
      end
      merged
    end
  end
end
