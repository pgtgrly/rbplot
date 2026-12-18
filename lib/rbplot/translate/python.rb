# frozen_string_literal: true

module Rbplot
  module Translate
    # Line-by-line translator for common Matplotlib scripts (`rbplot from-python`).
    #
    # Handles imports, plt.* / fig / ax calls (pyplot is mirrored by Rbplot::Pyplot),
    # keyword arguments, literals (True / False / None, tuples, strings), ax.set_*
    # setters, simple numpy helpers (linspace, arange, sin / cos / exp / log / sqrt
    # over arrays), range(), list comprehensions and `for` loops. Anything it cannot
    # translate is kept as a `# TODO(rbplot)` comment and listed in the warnings.
    class Python
      Result = Struct.new(:code, :warnings, keyword_init: true)

      SETTERS = %w[title xlabel ylabel zlabel].freeze
      NUMPY_FUNCS = { "sin" => "Math.sin", "cos" => "Math.cos", "tan" => "Math.tan", "exp" => "Math.exp",
                      "log" => "Math.log", "log10" => "Math.log10", "sqrt" => "Math.sqrt", "abs" => "" }.freeze

      def self.convert(source)
        new.convert(source)
      end

      def convert(source)
        @warnings = []
        out = ['require "rbplot"', "plt = Rbplot::Pyplot", ""]
        indent_stack = [0]
        source.each_line.with_index(1) do |raw, lineno|
          line = raw.rstrip
          next out << "" if line.strip.empty?

          indent = line[/\A */].length
          while indent < indent_stack.last
            indent_stack.pop
            out << "#{'  ' * (indent_stack.length - 1)}end"
          end
          body = line.strip
          translated = translate_line(body, lineno)
          next if translated.nil?

          out << "#{'  ' * (indent_stack.length - 1)}#{translated}"
          indent_stack << (indent + 4) if body.end_with?(":") && translated.match?(/\b(do|if|else|elsif|while)\b|\Aif |\Awhile /)
        end
        (indent_stack.length - 1).times { |i| out << "#{'  ' * (indent_stack.length - 2 - i)}end" }
        Result.new(code: "#{out.join("\n").gsub(/\n{3,}/, "\n\n")}\n", warnings: @warnings)
      end

      private

      def translate_line(body, lineno)
        return "# #{body[1..].strip}" if body.start_with?("#")
        return nil if body.match?(/\A(import|from)\s+(numpy|matplotlib|pandas|seaborn)\b/)
        return "Rbplot.show(plt.gcf)" if body.match?(/\Aplt\.show\(\s*\)\z/)

        if (m = body.match(/\Afor\s+(\w+)\s+in\s+(.+):\z/))
          return "#{expr(m[2])}.each do |#{m[1]}|"
        end
        if (m = body.match(/\Afor\s+(\w+)\s*,\s*(\w+)\s+in\s+(.+):\z/))
          return "#{expr(m[3])}.each do |#{m[1]}, #{m[2]}|"
        end
        return "if #{expr(Regexp.last_match(1))}" if body.match(/\Aif\s+(.+):\z/)
        return "elsif #{expr(Regexp.last_match(1))}" if body.match(/\Aelif\s+(.+):\z/)
        return "else" if body == "else:"

        if (m = body.match(/\A(\w+)\.set_(title|xlabel|ylabel|zlabel)\((.+)\)\z/))
          args = split_args(m[3])
          return "#{m[1]}.#{m[2]} = #{expr(args.first)}"
        end
        if (m = body.match(/\A(\w+)\.set_(xlim|ylim|xscale|yscale|aspect)\((.+)\)\z/))
          return "#{m[1]}.set_#{m[2]}(#{args(m[3])})"
        end
        if (m = body.match(/\A(\w+)\.(tight_layout|draw)\(.*\)\z/))
          return "# #{m[1]}.#{m[2]}() is automatic in rbplot"
        end
        if (m = body.match(/\A(\w+)\.(set_xticks|set_yticks|set_xticklabels|set_yticklabels)\((.+)\)\z/))
          return "#{m[1]}.#{m[2]}(#{args(m[3])})"
        end

        ruby = expr(body)
        if ruby.include?("__UNTRANSLATED__")
          @warnings << "line #{lineno}: #{body}"
          return "# TODO(rbplot): #{body}"
        end
        ruby
      rescue StandardError => e
        @warnings << "line #{lineno}: #{body} (#{e.message})"
        "# TODO(rbplot): #{body}"
      end

      # Translates a Python expression or simple statement.
      def expr(src)
        s = src.strip
        s = s.sub(/\Afig\s*,\s*\(\s*(\w+)\s*,\s*(\w+)\s*\)\s*=/, 'fig, (\1, \2) =')
        s = list_comprehension(s)
        s = s.gsub(/\bnp\.linspace\(([^()]+)\)/) { linspace(Regexp.last_match(1)) }
        s = s.gsub(/\bnp\.arange\(([^()]+)\)/) { arange(Regexp.last_match(1)) }
        s = s.gsub(/\brange\(([^()]+)\)/) { arange(Regexp.last_match(1)) }
        s = s.gsub(/\bnp\.(\w+)\((\w+)\)/) do
          fn = NUMPY_FUNCS[Regexp.last_match(1)]
          arg = Regexp.last_match(2)
          if fn.nil? then "__UNTRANSLATED__"
          elsif fn.empty? then "#{arg}.map(&:abs)"
          else "#{arg}.map { |v| #{fn}(v) }"
          end
        end
        s = s.gsub(/\bmath\.(sin|cos|tan|exp|log|sqrt|pi)\b/) { Regexp.last_match(1) == "pi" ? "Math::PI" : "Math.#{Regexp.last_match(1)}" }
        s = s.gsub(/\bnp\.pi\b/, "Math::PI")
        s = replace_len(s)
        s = s.gsub(/\bprint\(/, "puts(")
        s = s.gsub(/\*\*/, "**")
        s = convert_calls(s)
        s = s.gsub(/\bTrue\b/, "true").gsub(/\bFalse\b/, "false").gsub(/\bNone\b/, "nil")
        s = s.gsub(/\band\b/, "&&").gsub(/\bor\b/, "||").gsub(/\bnot\s+/, "!")
        s = s.gsub(/'((?:[^'\\]|\\.)*)'/) { %("#{Regexp.last_match(1).gsub('"', '\\"')}") }
        s = "__UNTRANSLATED__" if s.match?(/\blambda\b|\bdef\b|\bclass\b|\bwith\b|\btry\b|\bnp\.\w+|\bpd\.\w+|\bsns\.\w+/)
        s
      end

      # name(a, b, k=v) -> name(a, b, k: v); tuples in arguments become arrays.
      def convert_calls(src)
        out = +""
        i = 0
        while i < src.length
          ch = src[i]
          if ch == "(" && i.positive? && src[i - 1].match?(/[\w\]\)]/)
            close = matching(src, i)
            out << "(" << args(src[(i + 1)...close]) << ")"
            i = close + 1
          elsif ch == "(" # bare tuple
            close = matching(src, i)
            inner = src[(i + 1)...close]
            out << (inner.include?(",") ? "[#{args(inner)}]" : "(#{convert_calls(inner)})")
            i = close + 1
          else
            out << ch
            i += 1
          end
        end
        out
      end

      def args(inner)
        split_args(inner).map do |a|
          if (m = a.match(/\A(\w+)\s*=(?!=)\s*(.+)\z/m))
            "#{m[1]}: #{convert_calls(m[2].strip)}"
          else
            convert_calls(a.strip)
          end
        end.join(", ")
      end

      def split_args(src)
        parts = []
        depth = 0
        quote = nil
        cur = +""
        src.each_char do |c|
          if quote
            quote = nil if c == quote
          elsif %w[' "].include?(c)
            quote = c
          elsif "([{".include?(c)
            depth += 1
          elsif ")]}".include?(c)
            depth -= 1
          elsif c == "," && depth.zero?
            parts << cur
            cur = +""
            next
          end
          cur << c
        end
        parts << cur unless cur.strip.empty?
        parts.map(&:strip)
      end

      def matching(src, open)
        depth = 0
        quote = nil
        (open...src.length).each do |j|
          c = src[j]
          if quote
            quote = nil if c == quote
          elsif %w[' "].include?(c) then quote = c
          elsif c == "(" then depth += 1
          elsif c == ")"
            depth -= 1
            return j if depth.zero?
          end
        end
        raise ArgumentError, "unbalanced parentheses"
      end

      # len(expr) -> (expr).length, with nested parentheses handled.
      def replace_len(src)
        out = src.dup
        while (i = out =~ /\blen\(/)
          open = i + 3
          close = matching(out, open)
          out = "#{out[0...i]}(#{out[(open + 1)...close]}).length#{out[(close + 1)..]}"
        end
        out
      end

      def linspace(inner)
        a, b, n = split_args(inner)
        n ||= "50"
        "Array.new(#{n}) { |i| #{a} + (#{b} - (#{a})) * i / (#{n} - 1).to_f }"
      end

      def arange(inner)
        parts = split_args(inner)
        case parts.length
        when 1 then "(0...#{parts[0]}).to_a"
        when 2 then "(#{parts[0]}...#{parts[1]}).to_a"
        else "(#{parts[0]}...#{parts[1]}).step(#{parts[2]}).to_a"
        end
      end

      def list_comprehension(src)
        src.gsub(/\[([^\[\]]+?)\s+for\s+(\w+)\s+in\s+([^\[\]]+?)\]/) do
          body = Regexp.last_match(1)
          var = Regexp.last_match(2)
          coll = Regexp.last_match(3).strip
          coll = arange(Regexp.last_match(1)) if coll =~ /\Arange\((.+)\)\z/
          "#{coll}.map { |#{var}| #{body} }"
        end
      end
    end
  end
end
