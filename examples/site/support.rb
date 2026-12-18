# frozen_string_literal: true

# Helpers for the documentation site builder (examples/build_site.rb).
module Site
  module_function

  def h(str)
    str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
  end

  RUBY_KEYWORDS = %w[def end do if elsif else unless while until case when then return yield class module
                     begin rescue ensure true false nil self require puts and or not in next break].freeze

  # Tiny Ruby / shell / JSON / ERB highlighter producing <span class="t-...">.
  def highlight(code, lang = "ruby")
    return h(code) unless %w[ruby rb erb json bash sh].include?(lang)

    if %w[bash sh].include?(lang)
      return code.each_line.map do |l|
        l.start_with?("#") ? %(<span class="t-com">#{h(l.chomp)}</span>\n) : h(l)
      end.join
    end

    out = +""
    rest = code.dup
    rules = [
      [/\A#[^\n]*/, "com"], [/\A<%=?|\A%>/, "kw"],
      [/\A"(?:[^"\\]|\\.)*"|\A'(?:[^'\\]|\\.)*'/, "str"],
      [/\A:[a-zA-Z_]\w*[?!]?/, "sym"], [/\A[a-zA-Z_]\w*:(?!:)/, "key"],
      [/\A\d[\d_]*(?:\.\d+)?(?:e-?\d+)?/, "num"],
      [/\A@[a-zA-Z_]\w*/, "ivar"], [/\A[A-Z]\w*/, "const"], [/\A[a-z_]\w*[?!]?/, :word],
      [/\A\s+/, nil], [/\A./m, nil]
    ]
    until rest.empty?
      rules.each do |re, cls|
        m = rest.match(re) or next
        tok = m[0]
        cls = RUBY_KEYWORDS.include?(tok) ? "kw" : nil if cls == :word
        cls = nil if lang == "json" && %w[sym key ivar const].include?(cls)
        out << (cls ? %(<span class="t-#{cls}">#{h(tok)}</span>) : h(tok))
        rest = rest[tok.length..]
        break
      end
    end
    out
  end

  def code_block(code, lang = "ruby", label: nil)
    attrs = label ? %( aria-label="#{h(label)}") : ""
    %(<div class="code"><button type="button" class="copy" aria-label="Copy code">Copy</button><pre#{attrs}><code class="lang-#{lang}">#{highlight(code.rstrip, lang)}</code></pre></div>)
  end

  def inline(text)
    s = h(text)
    s = s.gsub(/`([^`]+)`/) { "<code>#{Regexp.last_match(1)}</code>" }
    s = s.gsub(/\*\*([^*]+)\*\*/) { "<strong>#{Regexp.last_match(1)}</strong>" }
    s = s.gsub(/(?<![*\w])\*([^*\n]+)\*(?![*\w])/) { "<em>#{Regexp.last_match(1)}</em>" }
    s.gsub(/\[([^\]]+)\]\(([^)]+)\)/) do
      href = Regexp.last_match(2).sub(/\.md(#|\z)/, '.html\1')
      %(<a href="#{href}">#{Regexp.last_match(1)}</a>)
    end
  end

  # Minimal Markdown: headings, paragraphs, fenced code, lists, tables, quotes.
  def markdown(md)
    html = +""
    lines = md.lines.map(&:chomp)
    i = 0
    while i < lines.length
      line = lines[i]
      if line.start_with?("```")
        lang = line[3..].strip
        buf = []
        i += 1
        while i < lines.length && !lines[i].start_with?("```")
          buf << lines[i]
          i += 1
        end
        html << code_block(buf.join("\n"), lang.empty? ? "text" : lang)
      elsif (m = line.match(/\A(#{'#'}{1,4})\s+(.*)/))
        level = m[1].length
        id = m[2].downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
        html << %(<h#{level} id="#{id}">#{inline(m[2])}</h#{level}>)
      elsif line.start_with?("|")
        rows = []
        while i < lines.length && lines[i].start_with?("|")
          rows << lines[i].split("|")[1..].map(&:strip)
          i += 1
        end
        i -= 1
        head = rows.shift
        rows.shift if rows.first&.all? { |c| c.match?(/\A:?-+:?\z/) }
        html << "<div class=\"table\"><table><thead><tr>#{head.map { |c| "<th>#{inline(c)}</th>" }.join}</tr></thead><tbody>"
        rows.each { |r| html << "<tr>#{r.map { |c| "<td>#{inline(c)}</td>" }.join}</tr>" }
        html << "</tbody></table></div>"
      elsif line.match?(/\A\s*([-*]|\d+\.)\s+/)
        ordered = line.match?(/\A\s*\d+\./)
        items = []
        while i < lines.length && (lines[i].match?(/\A\s*([-*]|\d+\.)\s+/) || (lines[i].start_with?("  ") && !items.empty?))
          if lines[i].match?(/\A\s*([-*]|\d+\.)\s+/)
            items << lines[i].sub(/\A\s*([-*]|\d+\.)\s+/, "")
          else
            items[-1] += " #{lines[i].strip}"
          end
          i += 1
        end
        i -= 1
        tag = ordered ? "ol" : "ul"
        html << "<#{tag}>#{items.map { |it| "<li>#{inline(it)}</li>" }.join}</#{tag}>"
      elsif line.start_with?(">")
        html << "<blockquote>#{inline(line.sub(/\A>\s?/, ''))}</blockquote>"
      elsif line.strip.empty?
        # paragraph break
      else
        buf = [line]
        while i + 1 < lines.length && !lines[i + 1].strip.empty? && !lines[i + 1].match?(/\A(```|#|\||\s*[-*]\s|\s*\d+\.\s|>)/)
          i += 1
          buf << lines[i]
        end
        html << "<p>#{inline(buf.join(' '))}</p>"
      end
      i += 1
    end
    html
  end
end
