# frozen_string_literal: true

module Rbplot
  # Scrollytelling: a sequence of charts that changes as the reader scrolls past the text.
  #
  #   story = Rbplot.story(title: "How signups recovered") do |s|
  #     s.step("In March, signups fell by a third.", fig_march)
  #     s.step("The new onboarding shipped on April 2.", fig_april, note: "Annotated launch day")
  #     s.step("By June they were above the old peak.", fig_june)
  #   end
  #   File.write("story.html", story.to_document)    # or story.to_html inside a page
  #
  # The chart stays pinned while the steps scroll by; each step crossfades to its figure
  # (instantly when the reader prefers reduced motion). Arrow keys move between steps.
  # On narrow screens every step shows its own chart inline. No external JavaScript.
  class Story
    Step = Struct.new(:text, :figure, :note, keyword_init: true)

    attr_reader :title, :subtitle, :steps

    def initialize(title: nil, subtitle: nil, theme: nil)
      @title = title
      @subtitle = subtitle
      @theme = theme
      @steps = []
    end

    def step(text, figure, note: nil)
      raise InvalidDataError, "a story step needs a Figure" unless figure.respond_to?(:to_svg)

      @steps << Step.new(text: text.to_s, figure: figure, note: note)
      self
    end

    def to_html(nonce: nil)
      raise InvalidDataError, "a story needs at least one step" if @steps.empty?

      uid = "rps#{SecureRandom.hex(4)}"
      nonce_attr = nonce ? %( nonce="#{esc(nonce)}") : ""
      svgs = @steps.map(&:figure).map(&:to_svg)
      t = Theme.resolve(@theme || @steps.first.figure.theme)
      steps_html = @steps.each_with_index.map do |st, i|
        <<~HTML
          <section class="rps-step" data-step="#{i}" tabindex="-1">
            <p>#{esc(st.text)}</p>
            #{st.note ? %(<p class="rps-note">#{esc(st.note)}</p>) : ''}
            <figure class="rps-inline" aria-hidden="true">#{svgs[i]}</figure>
          </section>
        HTML
      end.join
      frames = svgs.each_with_index.map do |svg, i|
        %(<figure class="rps-frame#{i.zero? ? ' rps-on' : ''}" data-frame="#{i}" role="img" aria-label="#{esc(@steps[i].figure.describe.alt_text)}">#{svg}</figure>)
      end.join
      <<~HTML
        <div class="rps" id="#{uid}">
          <style#{nonce_attr}>
            ##{uid}{display:grid;grid-template-columns:minmax(0,2fr) minmax(0,3fr);gap:clamp(24px,4vw,64px);align-items:start;color:#{t.text_color};font-family:#{t.font_family};}
            ##{uid} .rps-steps{padding:30vh 0 40vh;}
            ##{uid} .rps-step{min-height:70vh;display:flex;flex-direction:column;justify-content:center;opacity:.35;transition:opacity 240ms cubic-bezier(.22,1,.36,1);}
            ##{uid} .rps-step.rps-active{opacity:1;}
            ##{uid} .rps-step p{font-size:1.15rem;line-height:1.6;max-width:36ch;margin:0 0 .6em;}
            ##{uid} .rps-step .rps-note{font-size:.9rem;color:#{t.subtitle_color};}
            ##{uid} .rps-stage{position:sticky;top:10vh;height:80vh;display:grid;place-items:center;}
            ##{uid} .rps-frame{grid-area:1/1;margin:0;width:100%;opacity:0;transition:opacity 420ms cubic-bezier(.22,1,.36,1);}
            ##{uid} .rps-frame.rps-on{opacity:1;}
            ##{uid} .rps-inline{display:none;margin:16px 0 0;}
            @media (prefers-reduced-motion: reduce){##{uid} .rps-frame,##{uid} .rps-step{transition:none;}}
            @media (max-width:760px){##{uid}{display:block;}##{uid} .rps-stage{display:none;}##{uid} .rps-steps{padding:0;}
              ##{uid} .rps-step{min-height:auto;opacity:1;margin:0 0 48px;}##{uid} .rps-inline{display:block;}}
          </style>
          <div class="rps-steps">
            #{@title ? %(<header class="rps-head"><h2>#{esc(@title)}</h2>#{@subtitle ? %(<p>#{esc(@subtitle)}</p>) : ''}</header>) : ''}
            #{steps_html}
          </div>
          <div class="rps-stage" aria-live="polite">#{frames}</div>
          <script#{nonce_attr}>
          (function(){
            var root = document.getElementById("#{uid}");
            if (!root) return;
            var steps = Array.prototype.slice.call(root.querySelectorAll(".rps-step"));
            var frames = root.querySelectorAll(".rps-frame");
            var current = -1;
            function show(i) {
              if (i === current || i < 0 || i >= steps.length) return;
              current = i;
              steps.forEach(function(s, k) { s.classList.toggle("rps-active", k === i); });
              frames.forEach(function(f, k) { f.classList.toggle("rps-on", k === i); });
              root.dispatchEvent(new CustomEvent("rbplot:step", { detail: { step: i } }));
            }
            if ("IntersectionObserver" in window) {
              var io = new IntersectionObserver(function(entries) {
                entries.forEach(function(e) { if (e.isIntersecting) show(+e.target.getAttribute("data-step")); });
              }, { rootMargin: "-45% 0px -45% 0px" });
              steps.forEach(function(s) { io.observe(s); });
            }
            document.addEventListener("keydown", function(e) {
              if (e.target && /input|textarea|select/i.test(e.target.tagName)) return;
              var r = root.getBoundingClientRect();
              if (r.bottom < 0 || r.top > window.innerHeight) return;
              var next = e.key === "ArrowDown" || e.key === "PageDown" ? current + 1 : e.key === "ArrowUp" || e.key === "PageUp" ? current - 1 : null;
              if (next === null || next < 0 || next >= steps.length) return;
              e.preventDefault();
              steps[next].scrollIntoView({ behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth", block: "center" });
              show(next);
            });
            root.rbplotStory = { show: show, get current() { return current; } };
            show(0);
          })();
          </script>
        </div>
      HTML
    end

    def to_document(nonce: nil)
      t = Theme.resolve(@theme || @steps.first&.figure&.theme)
      <<~HTML
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>#{esc(@title || 'Story')}</title>
        <style>body{margin:0;padding:0 clamp(16px,5vw,72px);background:#{t.figure_facecolor};}</style></head>
        <body>#{to_html(nonce: nonce)}</body></html>
      HTML
    end

    def save(path)
      File.write(path, to_document)
      path
    end

    private

    def esc(s)
      s.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
    end
  end

  def self.story(**opts)
    s = Story.new(**opts)
    yield s if block_given?
    s
  end
end
