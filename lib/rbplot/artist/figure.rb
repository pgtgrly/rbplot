# frozen_string_literal: true

require "stringio"
require_relative "axes"
require_relative "../color"
require_relative "../errors"
require_relative "../layout"
require_relative "../theme"

module Rbplot
  # Figure is the top-level container for all Axes/Subplots, Figure-wide editorial headers
  # & captions, themes, shared-axis grids, and multi-backend rendering
  # (`to_svg`, `to_pdf`, `to_png`, `to_interactive_html`, `to_terminal`, `save`, `view`).
  class Figure
    include History::FigureMethods
    attr_reader :width, :height, :dpi, :theme, :axes, :active_axes
    attr_accessor :backend, :facecolor, :responsive, :accessible_title, :accessible_desc, :auto_rationale

    # Creates a new Figure.
    #
    # @param width [Numeric] Canvas width in pixels (default: 720, or derived from figsize * dpi)
    # @param height [Numeric] Canvas height in pixels (default: 450)
    # @param figsize [Array<Numeric>, nil] Matplotlib-style [width_inches, height_inches] (or pixel pair if >= 50)
    # @param dpi [Numeric] Dots per inch when converting inch-based figsize (default: 100)
    # @param theme [Symbol, Theme, nil] Built-in theme (:impeccable, :rails, :dark, :matplotlib, :publication, :minimal)
    # @param backend [Symbol] Rendering backend (:svg, :pdf, :png, :html, :terminal)
    # @param title [String, nil] Optional figure-level suptitle
    # @param subtitle [String, nil] Optional figure-level subtitle
    # @param caption [String, nil] Optional figure-level source / caption footer
    # @param responsive [Boolean] Emit responsive SVG viewBox without rigid pixel overflow
    def initialize(width: nil, height: nil, figsize: nil, dpi: 100,
                   theme: nil, backend: :default, title: nil,
                   subtitle: nil, caption: nil,
                   facecolor: nil, responsive: true,
                   accessible_title: nil, accessible_desc: nil)
      @dpi = dpi.to_f
      @width, @height = resolve_dimensions(width, height, figsize, @dpi)
      @theme = Theme.resolve(theme)
      @backend = normalize_backend(backend)
      @suptitle = title&.to_s
      @subtitle = subtitle&.to_s
      @caption = caption&.to_s
      @facecolor = facecolor
      @responsive = responsive
      @accessible_title = accessible_title
      @accessible_desc = accessible_desc
      @auto_rationale = []
      @axes = []
      @active_axes = nil
      @implicit_default = false
      @sharex_groups = []
      @sharey_groups = []
    end

    def resize!(width: nil, height: nil)
      @width = width.to_f.round if width
      @height = height.to_f.round if height
      self
    end

    # Matplotlib-style convenience factory supporting `sharex:`, `sharey:`, and `projection:`:
    #   fig, ax = Rbplot::Figure.subplots
    #   fig, axes = Rbplot::Figure.subplots(2, 2, sharex: true, sharey: :row, figsize: [10, 7])
    #   fig, ax = Rbplot::Figure.subplots(1, 1, projection: :polar)
    def self.subplots(nrows = 1, ncols = 1, sharex: false, sharey: false, projection: :rectilinear, **opts)
      fig = new(**opts)
      gs = fig.add_gridspec(nrows, ncols)
      grid = (0...nrows).map do |r|
        (0...ncols).map do |c|
          fig.add_subplot(gs[r, c], projection: projection)
        end
      end

      fig.configure_shared_axes!(grid, sharex: sharex, sharey: sharey)

      result = if nrows == 1 && ncols == 1
                 grid[0][0]
               elsif nrows == 1
                 grid[0]
               elsif ncols == 1
                 grid.map(&:first)
               else
                 grid
               end

      yield(fig, result) if block_given?
      [fig, result]
    end

    # { sharex:, sharey: } as last passed to configure_shared_axes!, for spec export.
    attr_reader :share_config

    def configure_shared_axes!(grid, sharex: false, sharey: false)
      @share_config = { sharex: sharex, sharey: sharey }
      nrows = grid.length
      ncols = grid.first&.length || 0

      if sharex
        if sharex == :all || (sharex == true && ncols == 1)
          @sharex_groups << grid.flatten
        else
          # :col or true -> share within each column
          ncols.times { |c| @sharex_groups << (0...nrows).map { |r| grid[r][c] } }
        end
        (0...(nrows - 1)).each do |r|
          ncols.times { |c| grid[r][c].hide_xticklabels = true }
        end
      end

      if sharey
        if sharey == :all || (sharey == true && nrows == 1)
          @sharey_groups << grid.flatten
        else
          # :row or true -> share within each row
          nrows.times { |r| @sharey_groups << grid[r] }
        end
        nrows.times do |r|
          (1...ncols).each { |c| grid[r][c].hide_yticklabels = true }
        end
      end
    end

    def add_gridspec(nrows, ncols, **opts)
      GridSpec.new(nrows, ncols, **opts)
    end

    # Adds or activates a subplot.
    # Supports:
    #   fig.add_subplot(gs[0, 0..1])                     # SubplotSpec
    #   fig.add_subplot(2, 2, 1)                         # Matplotlib 1-indexed (nrows, ncols, index)
    #   fig.add_subplot(1, 1, 1, projection: :polar)     # Polar projection
    #   fig.add_subplot                                  # Default (1, 1, 1)
    def add_subplot(*args, projection: :rectilinear)
      clear_implicit_default!

      spec = if args.empty?
               GridSpec.from_index(1, 1, 1)
             elsif args.length == 1 && args.first.is_a?(SubplotSpec)
               args.first
             elsif args.length == 3
               GridSpec.from_index(args[0], args[1], args[2])
             else
               raise LayoutError, "Expected (), (SubplotSpec), or (nrows, ncols, index); got #{args.inspect}"
             end

      existing = @axes.find { |a| a.identity == spec.identity }
      @active_axes = if existing
                       existing
                     else
                       ax = Axes.new(figure: self, subplot_spec: spec, projection: projection)
                       @axes << ax
                       ax
                     end

      yield(@active_axes) if block_given?
      @active_axes
    end
    alias subplot! add_subplot
    alias subplot add_subplot

    # Returns the active Axes, lazily creating a default 1x1 Axes if none exists.
    def current_axes
      return @active_axes if @active_axes

      @implicit_default = true
      ax = Axes.new(figure: self, subplot_spec: GridSpec.from_index(1, 1, 1))
      @axes << ax
      @active_axes = ax
    end
    alias gca current_axes

    # Alias for legacy callers inspecting subplots_list
    def subplots_list
      @axes.empty? ? [current_axes] : @axes
    end

    def suptitle(text = nil)
      return @suptitle if text.nil?

      @suptitle = text.to_s
      self
    end

    def suptitle=(text)
      @suptitle = text&.to_s
    end

    def fig_subtitle(text = nil)
      return @subtitle if text.nil?

      @subtitle = text.to_s
      self
    end

    def fig_subtitle=(text)
      @subtitle = text&.to_s
    end

    def caption(text = nil)
      return @caption if text.nil?

      @caption = text.to_s
      self
    end

    def caption=(text)
      @caption = text&.to_s
    end

    # --- Delegation to active Axes ---

    def title(text = nil)
      return current_axes.title if text.nil?

      current_axes.title = text.to_s
      self
    end

    def title=(text)
      current_axes.title = text&.to_s
    end

    def subtitle(text = nil)
      return current_axes.subtitle if text.nil?

      current_axes.subtitle = text.to_s
      self
    end

    def subtitle=(text)
      current_axes.subtitle = text&.to_s
    end

    %i[
      xlabel xlabel= ylabel ylabel= zlabel zlabel= x_title x_title= y_title y_title=
      xlim xlim= ylim ylim= zlim zlim= set_xlim set_ylim set_zlim set_zlabel view_init
      set_xscale set_yscale xscale= yscale=
      set_xticks set_yticks xformatter= yformatter= zformatter= xtick_rotation=
      x_tick_count x_tick_count= y_tick_count y_tick_count=
      grid grid= legend colorbar twinx twiny spine
      minorticks_on minorticks_off invert_xaxis invert_yaxis set_aspect
      direct_labels direct_labels= inset_axes indicate_inset_zoom
      set_theta_zero_location set_theta_direction set_rlim set_rticks set_thetagrids
      plot line line! step fill scatter scatter! bar bar! barh
      stacked_bar stacked_bar! stacked_bar_z stacked_bar_z! grouped_bar
      hist histogram fill_between area boxplot violinplot violin kde density rug
      candlestick candlestick! errorbar heatmap imshow pie
      contour contourf hexbin quiver streamplot ridgeline stem regplot broken_barh ecdf
      waterfall calendar_heatmap funnel
      sankey treemap cohort_heatmap bullet fan_chart confusion_matrix roc_curve pr_curve
      plot3d scatter3d plot_surface plot_wireframe
      axhline axvline axhspan axvspan text annotate
    ].each do |meth|
      define_method(meth) do |*args, **kwargs, &block|
        current_axes.public_send(meth, *args, **kwargs, &block)
      end
    end

    # Legacy range aliases
    def x_range
      current_axes.xlim || current_axes.compute_limits(:x)
    end

    def x_range=(range)
      current_axes.set_xlim(range)
    end

    def y_range
      current_axes.ylim || current_axes.compute_limits(:y)
    end

    def y_range=(range)
      current_axes.set_ylim(range)
    end

    def text_font=(font)
      family = case font.to_sym
               when /times|palatino|bookman|century/ then "Georgia, 'Times New Roman', serif"
               when /courier/ then "'SFMono-Regular', Consolas, 'Liberation Mono', monospace"
               else theme.font_family
               end
      current_axes.font_family = family
    end

    def clear!
      @active_axes&.clear!
      self
    end

    def clear_figure!
      @axes = []
      @active_axes = nil
      @implicit_default = false
      @suptitle = nil
      @subtitle = nil
      @caption = nil
      @sharex_groups = []
      @sharey_groups = []
      self
    end
    alias clear clear_figure!

    # --- Multi-Backend Rendering & Export ---

    # Zero-dependency pure-Ruby SVG 1.1 string.
    # embed_spec: true stores the Chart Spec inside the SVG (see Rbplot.from_image).
    # manifest: true stores the verification manifest (see #verify) in the SVG <metadata>.
    def to_svg(embed_spec: Rbplot.config.embed_spec, manifest: false)
      backend_instance = Backends.build(:svg, self)
      render_to(backend_instance)
      svg = backend_instance.to_svg
      svg = ImageSpec.embed_svg(svg, to_spec) if embed_spec
      manifest ? embed_manifest(svg) : svg
    end

    # Writes the SVG to an IO while drawing (constant memory for huge vector output).
    #   File.open("chart.svg", "w") { |f| fig.stream_svg(f) }
    def stream_svg(io)
      backend_instance = Backends::StreamingSvgBackend.new(self)
      backend_instance.io = io
      render_to(backend_instance)
      io
    end

    # Embeddable HTML snippet (returns html_safe String automatically in Rails).
    def to_html(css_class: "rbplot-chart")
      svg = to_svg
      html = %(<div class="#{css_class}">#{svg}</div>)
      html.respond_to?(:html_safe) ? html.html_safe : html
    end

    # Self-contained interactive HTML widget (crosshair, hover readout, clickable legend toggles, download SVG).
    # nonce: CSP nonce for the inline <style>/<script>. link: a group name; widgets on
    # the same page with the same link zoom together.
    def to_interactive_html(nonce: nil, link: nil)
      backend_instance = Backends.build(:html, self)
      backend_instance.nonce = nonce
      backend_instance.link = link
      render_to(backend_instance)
      html = backend_instance.to_html
      html.respond_to?(:html_safe) ? html.html_safe : html
    end

    # Interactive widget that draws point and line series with WebGL2 (Canvas 2D where WebGL2
    # is missing): pan and zoom through millions of points with live axes. Same embedding as
    # to_interactive_html; save it with fig.save("chart.html", backend: :webgl).
    #
    # Live updates: pass `live: "orders"` (a stream name) and append points from the server
    # with Rbplot::Live.broadcast("orders", x: Time.now, y: 42) over Turbo Streams, or in the
    # page with `document.dispatchEvent(new CustomEvent("rbplot:append", { detail: {...} }))`.
    # `window:` keeps the last N x-units in view (seconds on a time axis); `max_points:`
    # drops the oldest points beyond that many per series.
    #
    # link: "group" lets Ctrl/Cmd-drag select points and highlights the same rows (by
    # position in the data) in every WebGL chart of that group on the page.
    def to_webgl_html(nonce: nil, live: nil, window: nil, max_points: nil, link: nil)
      backend_instance = Backends.build(:webgl, self)
      backend_instance.nonce = nonce
      backend_instance.link = link&.to_s
      backend_instance.live = { stream: live.to_s, window: window&.to_f, max_points: max_points&.to_i }.compact if live
      render_to(backend_instance)
      html = backend_instance.to_html
      html.respond_to?(:html_safe) ? html.html_safe : html
    end

    # Zero-dependency pure-Ruby vector PDF binary string.
    #
    #   fig.to_pdf                       # PDF 1.4, Standard 14 fonts (TrueType embedded only for scripts they lack)
    #   fig.to_pdf(tagged: true)         # structure tree: a Figure with alt text, /Lang, MarkInfo
    #   fig.to_pdf(pdfa: true)           # PDF/A-2b: embedded fonts, XMP, sRGB output intent (implies tagged)
    #   fig.to_pdf(pdfua: true)          # PDF/UA-1: tagged, embedded fonts, alt text (combine with pdfa: true)
    #   fig.to_pdf(color: :cmyk)         # DeviceCMYK colours and images for print
    #   fig.to_pdf(embed_fonts: true)    # embed a TrueType stand-in for Helvetica too
    #
    # `alt:` overrides the generated alt text; `lang:` sets the document language (default "en").
    def to_pdf(tagged: false, pdfa: false, pdfua: false, color: :rgb, icc_profile: nil, embed_fonts: false, lang: nil,
               alt: nil, title: nil)
      backend_instance = Backends.build(:pdf, self)
      if tagged || pdfa || pdfua || color.to_s != "rgb" || embed_fonts || lang || alt || title
        tagged ||= pdfa || pdfua
        backend_instance.options = {
          tagged: tagged, pdfa: pdfa, pdfua: pdfua, color: color, icc_profile: icc_profile, embed_fonts: embed_fonts,
          lang: lang, title: title || @suptitle || @axes.filter_map { |a| a.title if a.respond_to?(:title) && a.title.is_a?(String) && !a.title.empty? }.first,
          alt: alt || (tagged ? Agent::Describe.summarize(self).alt_text : nil)
        }
      end
      render_to(backend_instance)
      backend_instance.to_pdf
    end

    # Zero-dependency pure-Ruby RGBA PNG binary string (supports `scale: 2` for Retina HiDPI).
    # transparent: true leaves the figure and plot backgrounds clear (alpha 0), for slides
    # and pages with their own colour; it renders twice and recovers exact alpha.
    def to_png(native: false, scale: 1, embed_spec: Rbplot.config.embed_spec, transparent: false)
      if transparent
        png = transparent_png(scale.to_f)
        return embed_spec ? ImageSpec.embed_png(png, to_spec) : png
      end

      backend_instance = Backends.build(:png, self)
      backend_instance.native = native if backend_instance.respond_to?(:native=)
      backend_instance.scale = scale.to_f if backend_instance.respond_to?(:scale=)
      render_to(backend_instance)
      png = backend_instance.to_png
      embed_spec ? ImageSpec.embed_png(png, to_spec) : png
    end

    # Base64 PNG data URI — works universally in Gmail, Outlook, Apple Mail, Slack, and `<img src>`.
    def to_png_data_uri(native: false, scale: 1)
      "data:image/png;base64,#{[to_png(native: native, scale: scale)].pack('m0')}"
    end

    # Base64 SVG data URI suitable for `<img src="...">` in modern browsers.
    def to_data_uri
      "data:image/svg+xml;base64,#{[to_svg].pack('m0')}"
    end

    # Pure-Ruby Unicode Braille + ANSI 24-bit Truecolor chart for `rails console`, `irb`, and CLI logs.
    def to_terminal(cols: 80, rows: 24, color: true)
      backend_instance = Backends.build(:terminal, self)
      backend_instance.configure(cols: cols, rows: rows, color: color)
      render_to(backend_instance)
      backend_instance.to_terminal
    end

    # IRuby / Jupyter Notebook inline display hook.
    def to_iruby
      ["image/svg+xml", to_svg]
    end

    # --- Introspection, checks and serialization ---

    # Deterministic Vector Scene Graph Hash (every rendered bbox, text node, color, and plot area).
    def scene_graph
      sg = Backends.build(:scene_graph, self)
      render_to(sg)
      sg.to_h
    end

    def to_scene_json(pretty: false)
      sg = Backends.build(:scene_graph, self)
      render_to(sg)
      sg.to_json(pretty: pretty)
    end

    # Zero-vision-token visual craft & accessibility audit (returns `Rbplot::Agent::Critique::Report`).
    def critique
      Agent::Critique.audit(self)
    end
    alias audit critique

    # Automatically repairs fixable visual issues (bar baseline, overplotting, collisions, CVD palette).
    # Leaves charts that already score well alone unless `force: true`.
    def auto_fix!(max_passes: 2, force: false)
      Agent::Critique.auto_fix!(self, max_passes: max_passes, force: force)
    end

    # Deterministic statistical summary & WCAG screen-reader alt-text (`Rbplot::Agent::Describe::Summary`).
    def describe
      Agent::Describe.summarize(self)
    end

    # Attaches the chart to an ActiveStorage attachment, with its alt text in the blob
    # metadata:  fig.attach_to(report, :chart)   (format: :png or :svg)
    def attach_to(record, name, format: :png, filename: nil, scale: 2)
      data, type = format.to_sym == :svg ? [to_svg, "image/svg+xml"] : [to_png(scale: scale), "image/png"]
      filename ||= "#{name}.#{format}"
      record.public_send(name).attach(io: StringIO.new(data), filename: filename, content_type: type,
                                      metadata: { "alt" => describe.alt_text, "rbplot_cache_key" => cache_key })
      record.public_send(name)
    end

    # The chart as seen with a colour-vision deficiency (:deuteranopia, :protanopia,
    # :tritanopia, :achromatopsia); answers to_svg, to_png and save.
    def simulate(type)
      Accessibility.simulate(self, type)
    end

    # Contrast of text and marks against WCAG, and series that look alike under each
    # colour-vision deficiency.
    def contrast_report
      Accessibility.report(self)
    end

    # Answers a question from the chart's data ("Which month peaked?"); see Agent::Ask.
    def ask(question)
      Agent::Ask.ask(self, question)
    end

    # Round-trip Chart Spec v1 Hash representation for storage, patching, and agent workflows.
    def to_spec
      Agent::Spec.export(self)
    end

    # The same chart in another theme (rebuilt from its spec).
    def with_theme(theme)
      spec = to_spec
      spec[:theme] = theme.is_a?(Theme) ? theme.name.to_s : theme.to_s
      Theme.register(theme.name, theme) if theme.is_a?(Theme) && !Theme.registered.key?(theme.name)
      Agent::Spec.from_spec(spec, validate: false)
    end

    # Stable cache key for fragment / HTTP caching: identical charts share a key, and
    # any change to data, options, size, theme or rbplot version changes it.
    def cache_key
      require "digest"
      payload = begin
        JSON.generate(to_spec)
      rescue SpecError
        to_svg
      end
      "rbplot/#{VERSION}/#{Digest::SHA256.hexdigest(payload)[0, 32]}"
    end

    # Full materialized defaults & computed axis bounds so agents never miss implicit renderer defaults.
    def resolved_spec
      Agent::Spec.resolved_spec(self)
    end

    def to_spec_json(pretty: false)
      pretty ? JSON.pretty_generate(to_spec) : JSON.generate(to_spec)
    end

    def theme=(new_theme)
      @theme = Theme.resolve(new_theme)
    end

    # Surgical declarative patching (`fig.patch([{ op: :set_theme, theme: :dark }, ...])`).
    def patch(ops)
      Agent::Patch.apply(self, ops)
    end

    # Editorial auto-storytelling: annotates peaks, anomalies, and CUSUM changepoints automatically.
    def annotate_insights!(**opts)
      Agent::Patch.annotate_insights!(self, **opts)
    end

    # Deterministic structural (and optional pixel-level) visual diff against another Figure,
    # or against one of this figure's committed revisions (id, index, "HEAD~1"; see #commit).
    def diff(other, pixel: false, **opts)
      other = Agent::Spec.from_spec(revision(other).spec, validate: false, allow_files: true) unless other.is_a?(Figure)
      Agent::Snapshot.diff(self, other, pixel: pixel, **opts)
    end

    # Verification manifest: which correctness properties hold for this chart, and how each was
    # checked (`Rbplot::Verify::Manifest`).
    def verify
      Verify.check(self)
    end

    # Full lint across every layer (perceptual, accessibility, layout, data integrity, temporal,
    # statistical, semantic, privacy) with a repaired copy (`Rbplot::Critic::Report`).
    def lint(fix: true)
      Critic.analyze(self, fix: fix)
    end

    # Masks emails, phone numbers, card numbers and ID numbers in the chart's text. Returns the count.
    def redact!
      Critic.redact!(self)
    end

    # Saves the figure to disk, routing automatically by file extension:
    # `.svg` -> SVG, `.pdf` -> PDF, `.png` -> PNG, `.html`/`.htm` -> interactive HTML,
    # `.txt` -> Braille terminal art, `.json` -> Vector Scene Graph JSON, other formats -> configured backend.
    # dpi: (Matplotlib compatibility) sets PNG resolution relative to 100 dpi, so
    # dpi: 200 writes a 2x image; vector formats ignore it. scale: sets it directly.
    def save(path, backend: nil, dpi: nil, scale: nil, embed_spec: Rbplot.config.embed_spec, **pdf_opts)
      target = backend ? normalize_backend(backend) : infer_backend_for_path(path)
      png_scale = (scale || (dpi ? dpi.to_f / 100.0 : 1.0)).to_f.clamp(1.0, 4.0)
      case target
      when :svg
        File.write(path, to_svg(embed_spec: embed_spec))
      when :pdf
        File.binwrite(path, to_pdf(**pdf_opts.slice(:tagged, :pdfa, :pdfua, :color, :icc_profile, :embed_fonts, :lang, :alt, :title)))
      when :png
        File.binwrite(path, to_png(scale: png_scale, embed_spec: embed_spec, transparent: pdf_opts.fetch(:transparent, false)))
      when :html
        backend_instance = Backends.build(:html, self)
        backend_instance.save(path) { render_to(backend_instance) }
      when :terminal
        File.write(path, to_terminal(color: false))
      when :scene_graph
        File.write(path, to_scene_json(pretty: true))
      when :rbplot
        File.write(path, JSON.pretty_generate(to_rbplot(**pdf_opts.slice(:embed_data, :include_history))))
      else
        backend_instance = Backends.build(target, self)
        backend_instance.save(path) { render_to(backend_instance) }
      end
      path
    end
    alias savefig save

    # Renders with the figure's default backend and returns the result (SVG string, PDF/PNG bytes, HTML, Braille text).
    def view
      backend_instance = Backends.build(@backend, self)
      backend_instance.view { render_to(backend_instance) }
    end

    # Executes the full backend-agnostic rendering pass onto any Backends::Base renderer.
    def render_to(renderer)
      renderer = Backends::Effects.wrap(renderer, @theme)
      bg = @facecolor ? Color.resolve(@facecolor) : @theme.figure_facecolor
      desc = @accessible_desc || @subtitle || @axes.first&.subtitle
      if desc.nil? && defined?(Agent::Describe) && !renderer.is_a?(Backends::SceneGraphBackend) && !@axes.empty?
        desc = Agent::Describe.summarize(self, median: false).alt_text
      end

      renderer.begin_figure(
        width: @width,
        height: @height,
        background: bg,
        responsive: @responsive,
        accessible_title: @accessible_title || @suptitle || @axes.first&.title,
        accessible_desc: desc
      )

      pad_x = 10.0
      top_offset = 8.0
      left_align = (@theme.title_align == :left)
      hx = left_align ? (pad_x + 12.0) : (@width / 2.0)
      anchor = left_align ? :start : :middle

      text_w = @width - 2 * (pad_x + 12.0)
      if @suptitle && !@suptitle.empty?
        lines = TextMetrics.wrap(@theme.title_text(@suptitle), size: @theme.suptitle_size, bold: true, max_width: text_w)
        lines.each_with_index do |line, i|
          renderer.draw_text(
            hx, top_offset + @theme.suptitle_size * (0.9 + 1.18 * i), line,
            color: @theme.title_color, size: @theme.suptitle_size,
            weight: @theme.title_weight || 700, anchor: anchor, family: @theme.font_family,
            letter_spacing: @theme.title_tracking, rotate: @theme.title_rotate.to_f
          )
        end
        top_offset += @theme.suptitle_size * (1 + 1.18 * (lines.length - 1)) + 10.0
      end

      if @subtitle && !@subtitle.empty?
        sub_lines = TextMetrics.wrap(@subtitle, size: @theme.subtitle_size, max_width: text_w)
        sub_lines[1..].to_a.each_with_index do |line, i|
          renderer.draw_text(
            hx, top_offset + @theme.subtitle_size * (0.8 + 1.25 * (i + 1)), line,
            color: @theme.subtitle_color, size: @theme.subtitle_size,
            weight: 400, anchor: anchor, family: @theme.font_family
          )
        end
        renderer.draw_text(
          hx, top_offset + @theme.subtitle_size * 0.8, sub_lines.first,
          color: @theme.subtitle_color, size: @theme.subtitle_size,
          weight: 400, anchor: anchor, family: @theme.font_family
        )
        top_offset += @theme.subtitle_size * (1 + 1.25 * (sub_lines.length - 1)) + 10.0
      end

      pad_bottom = (@caption && !@caption.empty?) ? 24.0 : 8.0
      avail_w = @width - pad_x * 2
      avail_h = @height - top_offset - pad_bottom

      shared_x_map = resolve_shared_limits(@sharex_groups, :x)
      shared_y_map = resolve_shared_limits(@sharey_groups, :y)

      list = subplots_list
      cells = list.to_h do |ax|
        pos = ax.subplot_spec.position
        [ax, {
          x: pad_x + pos[:left] * avail_w,
          y: top_offset + pos[:top] * avail_h,
          width: pos[:width] * avail_w,
          height: pos[:height] * avail_h
        }]
      end
      alignment = shared_alignment(cells, shared_y_map)
      list.each do |ax|
        ax.render(renderer, cells[ax], shared_xlim: shared_x_map[ax], shared_ylim: shared_y_map[ax],
                                       align: alignment[ax])
      end

      if @caption && !@caption.empty?
        renderer.draw_text(
          pad_x + 12.0, @height - 8.0, @caption,
          color: @theme.caption_color, size: @theme.caption_size,
          weight: 400, anchor: :start, family: @theme.font_family
        )
      end

      renderer.end_figure
    end

    private

    # Constrained layout: panels in the same grid row (or sharing y) get the same
    # plot-box top and bottom; panels in the same grid column (or sharing x) get the
    # same left and right edges. A legend or a wider tick label in one panel no
    # longer shifts its gridlines away from its neighbours'. Pies, polar and 3D
    # panels keep their own boxes.
    def shared_alignment(cells, shared_y_map)
      return {} if cells.length < 2

      plans = cells.to_h { |ax, cell| [ax, ax.plan_layout(cell, shared_ylim: shared_y_map[ax])] }
      boxes = plans.each_with_object({}) do |(ax, plan), h|
        next if plan[:pie_mode] || ax.polar? || ax.three_d? || ax.inset?

        h[ax] = plan[:layout][:plot_box]
      end

      rows = boxes.keys.group_by { |ax| [ax.subplot_spec.gridspec.object_id, ax.subplot_spec.row_range] }.values
      cols = boxes.keys.group_by { |ax| [ax.subplot_spec.gridspec.object_id, ax.subplot_spec.col_range] }.values
      align = Hash.new { |h, k| h[k] = {} }

      (rows + @sharey_groups).each do |grp|
        members = grp.select { |ax| boxes[ax] }
        next if members.length < 2

        top = members.map { |ax| boxes[ax][:y] }.max
        bottom = members.map { |ax| boxes[ax][:y] + boxes[ax][:height] }.min
        members.each { |ax| align[ax].merge!(top: [align[ax][:top] || top, top].max, bottom: [align[ax][:bottom] || bottom, bottom].min) }
      end
      (cols + @sharex_groups).each do |grp|
        members = grp.select { |ax| boxes[ax] }
        next if members.length < 2

        left = members.map { |ax| boxes[ax][:x] }.max
        right = members.map { |ax| boxes[ax][:x] + boxes[ax][:width] }.min
        members.each { |ax| align[ax].merge!(left: [align[ax][:left] || left, left].max, right: [align[ax][:right] || right, right].min) }
      end
      align
    end

    def resolve_shared_limits(groups, axis)
      map = {}
      groups.each do |grp|
        next if grp.empty?

        explicit = grp.filter_map { |ax| axis == :x ? ax.xlim : ax.ylim }.first
        limits = if explicit && explicit[0] && explicit[1]
                   explicit
                 else
                   computed = grp.map { |ax| ax.compute_limits(axis) }
                   [computed.map(&:first).min, computed.map(&:last).max]
                 end
        grp.each { |ax| map[ax] = limits }
      end
      map
    end

    def clear_implicit_default!
      return unless @implicit_default

      @axes = []
      @active_axes = nil
      @implicit_default = false
    end

    def normalize_backend(b)
      case b.to_s.downcase
      when "default", "svg", "" then :svg
      when "pdf" then :pdf
      when "png" then :png
      when "html", "interactive" then :html
      when "webgl", "gpu" then :webgl
      when "terminal", "unicode", "ascii", "ansi" then :terminal
      else b.to_sym
      end
    end

    # Eight hex digits that identify this chart's content cheaply (size, titles, series kinds,
    # labels, lengths and a sample of values), used for DOM ids.
    def dom_seed
      parts = [@width, @height, @suptitle, @subtitle, @caption, @theme&.name]
      @axes.each do |ax|
        parts << ax.title << ax.xlabel << ax.ylabel << ax.series.length
        ax.series.each do |s|
          parts << s.class.name << s.label
          %i[x y values positions matrix].each do |a|
            next unless s.respond_to?(a)

            v = s.public_send(a)
            next unless v.is_a?(Array)

            step = [v.length / 16, 1].max
            parts << v.length << (0...v.length).step(step).first(17).map { |i| v[i] }
          end
        end
      end
      Digest::SHA256.hexdigest(parts.inspect)[0, 8]
    end
    public :dom_seed

    # Renders on black and on white; for "over" compositing, white - black = 255 * (1 - alpha)
    # per channel, and the colour is black / alpha. Exact for everything rbplot draws.
    def transparent_png(scale)
      saved_face = @facecolor
      saved_theme = @theme
      buffers = %w[#000000 #ffffff].map do |bg|
        @facecolor = bg
        @theme = saved_theme.with(axes_facecolor: bg)
        backend = Backends::PngBackend.new(self, native: false, scale: scale)
        render_to(backend)
        [backend.rgba_buffer, backend.instance_variable_get(:@width), backend.instance_variable_get(:@height)]
      end
      (black, w, h), (white, _, _) = buffers
      b = black.unpack("C*")
      wh = white.unpack("C*")
      out = Array.new(b.length, 0)
      i = 0
      while i < b.length
        a = 255.0 - ((wh[i] - b[i]) + (wh[i + 1] - b[i + 1]) + (wh[i + 2] - b[i + 2])) / 3.0
        if a >= 0.5
          a = 255.0 if a > 255.0
          k = 255.0 / a
          out[i] = (b[i] * k).round.clamp(0, 255)
          out[i + 1] = (b[i + 1] * k).round.clamp(0, 255)
          out[i + 2] = (b[i + 2] * k).round.clamp(0, 255)
          out[i + 3] = a.round
        end
        i += 4
      end
      Raster.encode_png(w, h, out.pack("C*"))
    ensure
      @facecolor = saved_face
      @theme = saved_theme
    end

    def embed_manifest(svg)
      json = JSON.generate(verify.to_h).gsub("<", "\\u003c").gsub("]]>", "]]\\u003e")
      block = %(<metadata id="rbplot-verification"><![CDATA[#{json}]]></metadata>)
      svg.sub(/(<svg\b[^>]*>)/) { "#{$1}#{block}" }
    end

    def infer_backend_for_path(path)
      case File.extname(path.to_s).downcase
      when ".svg" then :svg
      when ".pdf" then :pdf
      when ".png" then :png
      when ".html", ".htm" then :html
      when ".txt", ".ans" then :terminal
      when ".json" then :scene_graph
      when ".rbplot" then :rbplot
      else @backend
      end
    end

    def resolve_dimensions(width, height, figsize, dpi)
      if figsize
        fw, fh = figsize[0].to_f, figsize[1].to_f
        if fw < 50 && fh < 50
          [(fw * dpi).round, (fh * dpi).round]
        else
          [fw.round, fh.round]
        end
      else
        [(width || 720).to_f.round, (height || 450).to_f.round]
      end
    end
  end
end
