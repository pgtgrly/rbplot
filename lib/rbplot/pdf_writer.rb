# frozen_string_literal: true

require "zlib"
require "digest"
require "time"

module Rbplot
  # Writes PDF files from drawing operators produced by Backends::PdfBackend: one figure
  # (Figure#to_pdf) or many pages (Report). It handles the Standard 14 fonts, embedded
  # TrueType subsets (Type0/CIDFontType2 with ToUnicode), transparency, images, and the
  # optional extras:
  #
  # - `tagged: true` - a structure tree (Figure with alt text, headings, paragraphs, tables),
  #   /Lang and MarkInfo, so screen readers can navigate the file;
  # - `pdfa: true` - PDF/A-2b: every font embedded, XMP metadata, an sRGB output intent and a
  #   document ID (tagged as well, which PDF/A-2b allows and archives prefer);
  # - `pdfua: true` - PDF/UA-1 claim: tagged, every font embedded, a title shown in the window;
  # - `color: :cmyk` - DeviceCMYK colours and images for print workflows (`icc_profile:` names
  #   the press profile, which PDF/A with CMYK requires).
  class PdfWriter
    STANDARD_FONTS = [%w[F1 Helvetica], %w[F2 Helvetica-Bold], %w[F3 Times-Roman], %w[F4 Times-Bold],
                      %w[F5 Courier], %w[F6 Courier-Bold]].freeze

    # One piece of content placed on a page: parts from PdfBackend#page_parts, an optional
    # [scale, x, y] placement with a clip to the parts' own size, and an optional structure tag.
    # A report's own structure can hold `{slot: key}` placeholders that the tagged piece
    # with the same `slot` fills, keeping figures in reading order.
    Piece = Struct.new(:parts, :place, :tag, :alt, :slot, keyword_init: true)
    Page = Struct.new(:width, :height, :pieces, :artifacts, keyword_init: true)

    attr_reader :options

    def initialize(title: nil, author: nil, subject: nil, lang: nil, pdfa: false, tagged: false, color: :rgb,
                   icc_profile: nil, pdfua: false)
      @title = title
      @author = author
      @subject = subject
      @lang = lang
      @pdfa = pdfa
      @pdfua = pdfua
      @tagged = tagged || pdfa || pdfua
      @cmyk = color.to_s == "cmyk"
      @icc_profile = icc_profile
      raise ArgumentError, "color: must be :rgb or :cmyk" unless %w[rgb cmyk].include?(color.to_s)
      if @pdfa && @cmyk && !icc_profile
        raise ArgumentError, "PDF/A with color: :cmyk needs the press profile: pass icc_profile: \"path/to/profile.icc\""
      end

      @pages = []
    end

    def add_page(width:, height:, pieces:, artifacts: [])
      @pages << Page.new(width: width.to_f, height: height.to_f, pieces: pieces, artifacts: artifacts)
      self
    end

    def to_pdf
      @objects = []
      catalog = reserve
      pages_id = reserve
      @struct_root = @tagged ? reserve : nil
      @struct_elems = [] # [id, dict-proc]
      @parent_tree = []  # [page_index, [elem ids by MCID]]
      fonts = collect_fonts
      font_res = font_resources(fonts)

      page_ids = @pages.each_with_index.map { |page, i| write_page(page, i, pages_id, font_res) }
      set(pages_id, "<< /Type /Pages /Kids [#{page_ids.map { |i| "#{i} 0 R" }.join(' ')}] /Count #{page_ids.length} >>")
      write_structure(page_ids) if @tagged

      now = timestamp
      info = add(info_dict(now))
      extras = +""
      if @pdfa || @pdfua
        meta = add(stream("<< /Type /Metadata /Subtype /XML", xmp(now), compress: false))
        extras << " /Metadata #{meta} 0 R"
      end
      extras << " /OutputIntents [#{output_intent} 0 R]" if @pdfa
      if @tagged
        extras << " /MarkInfo << /Marked true >> /StructTreeRoot #{@struct_root} 0 R /ViewerPreferences << /DisplayDocTitle true >>"
      end
      extras << " /Lang #{text_string(@lang || 'en')}" if @tagged || @lang
      set(catalog, "<< /Type /Catalog /Pages #{pages_id} 0 R#{extras} >>")
      serialize(catalog, info)
    end

    private

    # --- objects -----------------------------------------------------------------

    def reserve
      @objects << nil
      @objects.length
    end

    def add(body)
      @objects << body
      @objects.length
    end

    def set(id, body)
      @objects[id - 1] = body
    end

    def stream(dict, data, compress: true)
      data = data.b
      if compress
        data = Zlib::Deflate.deflate(data)
        dict += " /Filter /FlateDecode"
      end
      "#{dict} /Length #{data.bytesize} >>\nstream\n".b + data + "\nendstream".b
    end

    def serialize(root, info)
      version = @pdfa || @tagged ? "1.7" : "1.4"
      buf = +"%PDF-#{version}\n%\xE2\xE3\xCF\xD3\n".b
      offsets = []
      @objects.each_with_index do |body, i|
        offsets << buf.bytesize
        buf << "#{i + 1} 0 obj\n".b << body.to_s.b << "\nendobj\n".b
      end
      id = Digest::MD5.hexdigest(buf)
      xref = buf.bytesize
      buf << "xref\n0 #{@objects.length + 1}\n0000000000 65535 f \n".b
      offsets.each { |off| buf << format("%010d 00000 n \n", off).b }
      buf << "trailer\n<< /Size #{@objects.length + 1} /Root #{root} 0 R /Info #{info} 0 R /ID [<#{id}> <#{id}>] >>\n".b
      buf << "startxref\n#{xref}\n%%EOF\n".b
      buf
    end

    # --- pages -------------------------------------------------------------------

    def write_page(page, page_index, pages_id, font_res)
      gs_res = []
      xobj_res = []
      ops = []
      mcid = 0
      page_struct = []
      slots = {}

      page.pieces.each_with_index do |piece, pi|
        prefix = "P#{page_index}_#{pi}_"
        body, local_struct, used = merge_parts(piece.parts, prefix, gs_res, xobj_res, mcid)
        mcid += used
        wrapped = []
        if piece.place
          scale, x, y = piece.place
          w = piece.parts[:width]
          h = piece.parts[:height]
          wrapped << "q #{fmt(scale)} 0 0 #{fmt(scale)} #{fmt(x)} #{fmt(y)} cm"
          wrapped << "0 0 #{fmt(w)} #{fmt(h)} re W n"
          wrapped.concat(body)
          wrapped << "Q"
        else
          wrapped = body
        end
        if @tagged && piece.tag
          id = mcid
          mcid += 1
          bbox = piece_bbox(piece, page)
          ops << "/#{piece.tag} <</MCID #{id}>> BDC"
          ops.concat(strip_marks(wrapped))
          ops << "EMC"
          node = { tag: piece.tag, mcid: id, alt: piece.alt, bbox: bbox }
          piece.slot.nil? ? page_struct << node : slots[piece.slot] = node
        elsif @tagged
          ops.concat(wrap_artifacts(wrapped))
          page_struct.concat(local_struct)
        else
          ops.concat(strip_marks(wrapped))
        end
      end
      page.artifacts.each_with_index do |parts, ai|
        body, = merge_parts(parts, "P#{page_index}_A#{ai}_", gs_res, xobj_res, 0)
        ops << "/Artifact <</Type /Pagination>> BDC" if @tagged
        ops.concat(balance_marks(body))
        ops << "EMC" if @tagged
      end
      page_struct = fill_slots(page_struct, slots)
      ops = ops.map { |op| cmyk_op(op) } if @cmyk

      content = add(stream("<<", ops.join("\n")))
      res = "/Font << #{font_res} >>"
      res += " /ExtGState << #{gs_res.join(' ')} >>" unless gs_res.empty?
      res += " /XObject << #{xobj_res.join(' ')} >>" unless xobj_res.empty?
      extra = @tagged ? " /StructParents #{page_index} /Tabs /S" : ""
      group = @pdfa && !gs_res.empty? ? " /Group << /S /Transparency /CS /#{@cmyk ? 'DeviceCMYK' : 'DeviceRGB'} >>" : ""
      page_id = add("<< /Type /Page /Parent #{pages_id} 0 R /MediaBox [0 0 #{fmt(page.width)} #{fmt(page.height)}] " \
                    "/Resources << #{res} >> /Contents #{content} 0 R#{extra}#{group} >>")
      @parent_tree << [page_index, page_id, page_struct]
      page_id
    end

    def fill_slots(nodes, slots)
      nodes.filter_map do |n|
        next slots[n[:slot]] if n.key?(:slot)

        n[:children] ? n.merge(children: fill_slots(n[:children], slots)) : n
      end
    end

    # Copies ExtGStates and images into the document under page-unique names and renumbers
    # marked-content ids; returns [ops, structure, mcids_used].
    def merge_parts(parts, prefix, gs_res, xobj_res, mcid_base)
      renames = {}
      parts[:gstates].each do |(fa, sa), name|
        renames[name] = "#{prefix}#{name}"
        gs_res << "/#{prefix}#{name} #{add("<< /Type /ExtGState /ca #{fmt(fa)} /CA #{fmt(sa)} >>")} 0 R"
      end
      parts[:images].each do |img|
        renames[img[:name]] = "#{prefix}#{img[:name]}"
        xobj_res << "/#{prefix}#{img[:name]} #{image_object(img)} 0 R"
      end
      used = parts[:mcids].to_i
      ops = parts[:ops].map do |op|
        op = op.gsub(%r{/(GS\d+|Im\d+)\b}) { "/#{renames.fetch(Regexp.last_match(1), Regexp.last_match(1))}" }
        op.sub(/<<\s*\/MCID (\d+)/) { "<</MCID #{Regexp.last_match(1).to_i + mcid_base}" }
      end
      structure = renumber(parts[:structure] || [], mcid_base)
      [ops, structure, used]
    end

    def renumber(nodes, base)
      nodes.map do |n|
        n = n.dup
        n[:mcid] += base if n[:mcid]
        n[:children] = renumber(n[:children], base) if n[:children]
        n
      end
    end

    def image_object(img)
      smask = add(stream("<< /Type /XObject /Subtype /Image /Width #{img[:w]} /Height #{img[:h]} " \
                         "/ColorSpace /DeviceGray /BitsPerComponent 8", img[:alpha]))
      if @cmyk
        add(stream("<< /Type /XObject /Subtype /Image /Width #{img[:w]} /Height #{img[:h]} /ColorSpace /DeviceCMYK " \
                   "/BitsPerComponent 8 /SMask #{smask} 0 R", PdfWriter.rgb_bytes_to_cmyk(img[:rgb])))
      else
        add(stream("<< /Type /XObject /Subtype /Image /Width #{img[:w]} /Height #{img[:h]} /ColorSpace /DeviceRGB " \
                   "/BitsPerComponent 8 /SMask #{smask} 0 R", img[:rgb]))
      end
    end

    def piece_bbox(piece, page)
      if piece.place
        scale, x, y = piece.place
        [x, y, x + piece.parts[:width] * scale, y + piece.parts[:height] * scale]
      else
        [0, 0, page.width, page.height]
      end
    end

    # In a tagged file, content outside any structure element is marked as an artifact.
    def wrap_artifacts(ops)
      out = []
      depth = 0 # inside structure (MCID) content
      run = []
      run_depth = 0 # other marked content (ActualText spans) inside an artifact run
      ops.each do |op|
        if depth.zero? && run_depth.zero? && structural?(op)
          unless run.empty?
            out << "/Artifact BMC"
            out.concat(run)
            out << "EMC"
            run = []
          end
          depth = 1
          out << op
        elsif depth.positive?
          depth += 1 if op.end_with?(" BDC", " BMC")
          depth -= 1 if op == "EMC"
          out << op
        else
          run_depth += 1 if op.end_with?(" BDC", " BMC")
          run_depth -= 1 if op == "EMC"
          run << op
        end
      end
      unless run.empty?
        out << "/Artifact BMC"
        out.concat(run)
        out << "EMC"
      end
      out
    end

    def structural?(op)
      op.match?(%r{\A/\w+ <</MCID \d+>> BDC\z})
    end

    def strip_marks(ops)
      balance_marks(ops)
    end

    # Removes structure markers (keeps /Span ActualText) when the content is wrapped whole.
    def balance_marks(ops)
      out = []
      stack = []
      ops.each do |op|
        if structural?(op)
          stack << :drop
        elsif op.end_with?(" BDC") || op.end_with?(" BMC")
          stack << :keep
          out << op
        elsif op == "EMC"
          out << op if stack.pop == :keep
        else
          out << op
        end
      end
      out
    end

    # --- structure tree ----------------------------------------------------------

    def write_structure(page_ids)
      doc = reserve
      kids = []
      nums = []
      @parent_tree.each do |page_index, page_id, nodes, _|
        by_mcid = {}
        nodes.each { |n| kids << write_elem(n, doc, page_id, by_mcid) }
        nums << "#{page_index} [#{by_mcid.keys.sort.map { |m| "#{by_mcid[m]} 0 R" }.join(' ')}]"
      end
      _ = page_ids
      set(doc, "<< /Type /StructElem /S /Document /P #{@struct_root} 0 R /K [#{kids.map { |k| "#{k} 0 R" }.join(' ')}] >>")
      parent_tree = add("<< /Nums [#{nums.join(' ')}] >>")
      set(@struct_root, "<< /Type /StructTreeRoot /K #{doc} 0 R /ParentTree #{parent_tree} 0 R " \
                        "/ParentTreeNextKey #{@parent_tree.length} >>")
    end

    def write_elem(node, parent, page_id, by_mcid)
      id = reserve
      k = if node[:children]
            node[:children].map { |c| "#{write_elem(c, id, page_id, by_mcid)} 0 R" }.join(" ").then { |s| "[#{s}]" }
          else
            by_mcid[node[:mcid]] = id
            node[:mcid].to_s
          end
      dict = +"<< /Type /StructElem /S /#{node[:tag]} /P #{parent} 0 R /Pg #{page_id} 0 R /K #{k}"
      dict << " /Alt #{text_string(node[:alt])}" if node[:alt]
      if node[:tag] == "Figure" && node[:bbox]
        dict << " /A << /O /Layout /BBox [#{node[:bbox].map { |v| fmt(v) }.join(' ')}] >>"
      end
      dict << " /A << /O /Table /Scope /Column >>" if node[:tag] == "TH"
      dict << " >>"
      set(id, dict)
      id
    end

    # --- fonts -------------------------------------------------------------------

    def collect_fonts
      fonts = {}
      @pages.each do |page|
        page.pieces.each do |piece|
          (piece.parts[:fonts] || {}).each do |name, font|
            entry = (fonts[name] ||= { font: font, glyphs: {} })
            piece.parts[:glyphs][name].each { |gid, text| entry[:glyphs][gid] ||= text }
          end
        end
        page.artifacts.each do |parts|
          (parts[:fonts] || {}).each do |name, font|
            entry = (fonts[name] ||= { font: font, glyphs: {} })
            parts[:glyphs][name].each { |gid, text| entry[:glyphs][gid] ||= text }
          end
        end
      end
      fonts
    end

    def font_resources(fonts)
      res = []
      unless @pdfa
        STANDARD_FONTS.each do |key, base|
          res << "/#{key} #{add("<< /Type /Font /Subtype /Type1 /BaseFont /#{base} /Encoding /WinAnsiEncoding >>")} 0 R"
        end
      end
      fonts.each { |name, entry| res << "/#{name} #{embed_font(name, entry[:font], entry[:glyphs])} 0 R" }
      res.join(" ")
    end

    def embed_font(name, font, glyphs)
      gids = glyphs.keys.sort
      scale = 1000.0 / font.units_per_em
      tag = Digest::MD5.hexdigest("#{name}#{gids.join(',')}")[0, 6].tr("0-9a-f", "A-P").upcase
      base = "#{tag}+#{(font.post_script_name || font.family || name).gsub(/[^A-Za-z0-9-]/, '')}"
      program = font.subset(gids)
      file = add(stream("<< /Length1 #{program.bytesize}", program))
      bbox = font.bbox.map { |v| (v * scale).round }
      flags = 32
      desc = add("<< /Type /FontDescriptor /FontName /#{base} /Flags #{flags} /FontBBox [#{bbox.join(' ')}] " \
                 "/ItalicAngle #{font.italic_angle} /Ascent #{(font.ascent * scale).round} " \
                 "/Descent #{(font.descent * scale).round} /CapHeight #{(font.cap_height * scale).round} " \
                 "/StemV 80 /FontFile2 #{file} 0 R >>")
      widths = gids.map { |g| "#{g} [#{(font.advance(g) * scale).round}]" }.join(" ")
      cid = add("<< /Type /Font /Subtype /CIDFontType2 /BaseFont /#{base} " \
                "/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> " \
                "/FontDescriptor #{desc} 0 R /DW #{(font.advance(0) * scale).round} /W [#{widths}] /CIDToGIDMap /Identity >>")
      to_unicode = add(stream("<<", to_unicode_cmap(glyphs)))
      add("<< /Type /Font /Subtype /Type0 /BaseFont /#{base} /Encoding /Identity-H " \
          "/DescendantFonts [#{cid} 0 R] /ToUnicode #{to_unicode} 0 R >>")
    end

    def to_unicode_cmap(glyphs)
      entries = glyphs.reject { |_, t| t.to_s.empty? }.sort_by(&:first)
      lines = ["/CIDInit /ProcSet findresource begin", "12 dict begin", "begincmap",
               "/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def",
               "/CMapName /Adobe-Identity-UCS def", "/CMapType 2 def",
               "1 begincodespacerange", "<0000> <FFFF>", "endcodespacerange"]
      entries.each_slice(100) do |slice|
        lines << "#{slice.length} beginbfchar"
        slice.each { |gid, text| lines << format("<%04X> <%s>", gid, utf16_hex(text)) }
        lines << "endbfchar"
      end
      lines.push("endcmap", "CMapName currentdict /CMap defineresource pop", "end", "end")
      lines.join("\n")
    end

    def utf16_hex(text)
      text.to_s.encode("UTF-16BE").unpack1("H*").upcase
    end

    # --- metadata ----------------------------------------------------------------

    def timestamp
      epoch = ENV["SOURCE_DATE_EPOCH"]
      epoch ? Time.at(epoch.to_i).utc : Time.now.utc
    end

    def info_dict(now)
      d = +"<< /Producer #{text_string("rbplot #{VERSION}")} /Creator (rbplot)"
      d << " /Title #{text_string(@title)}" if @title
      d << " /Author #{text_string(@author)}" if @author
      d << " /Subject #{text_string(@subject)}" if @subject
      d << " /CreationDate (#{now.strftime('D:%Y%m%d%H%M%SZ')}) /ModDate (#{now.strftime('D:%Y%m%d%H%M%SZ')})" if @pdfa || @pdfua
      d << " >>"
    end

    def xmp(now)
      esc = ->(s) { s.to_s.encode(xml: :text) }
      iso = now.strftime("%Y-%m-%dT%H:%M:%SZ")
      body = +<<~XMP
        <?xpacket begin="\uFEFF" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:pdfaid="http://www.aiim.org/pdfa/ns/id/" xmlns:pdfuaid="http://www.aiim.org/pdfua/ns/id/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmlns:pdf="http://ns.adobe.com/pdf/1.3/">
      XMP
      body << "<pdfaid:part>2</pdfaid:part>\n<pdfaid:conformance>B</pdfaid:conformance>\n" if @pdfa
      body << "<pdfuaid:part>1</pdfuaid:part>\n" if @pdfua
      body << <<~XMP
        <pdf:Producer>#{esc.call("rbplot #{VERSION}")}</pdf:Producer>
        <xmp:CreatorTool>rbplot</xmp:CreatorTool>
        <xmp:CreateDate>#{iso}</xmp:CreateDate>
        <xmp:ModifyDate>#{iso}</xmp:ModifyDate>
      XMP
      body << "<dc:title><rdf:Alt><rdf:li xml:lang=\"x-default\">#{esc.call(@title)}</rdf:li></rdf:Alt></dc:title>\n" if @title
      body << "<dc:creator><rdf:Seq><rdf:li>#{esc.call(@author)}</rdf:li></rdf:Seq></dc:creator>\n" if @author
      body << "<dc:description><rdf:Alt><rdf:li xml:lang=\"x-default\">#{esc.call(@subject)}</rdf:li></rdf:Alt></dc:description>\n" if @subject
      body << "</rdf:Description>\n"
      body << PDFUA_EXTENSION if @pdfa && @pdfua
      body << "</rdf:RDF>\n</x:xmpmeta>\n"
      body << ("#{' ' * 99}\n" * 20)
      body << "<?xpacket end=\"w\"?>"
      body.encode("UTF-8")
    end

    # PDF/A only knows the schemas it predefines; pdfuaid has to be declared.
    PDFUA_EXTENSION = <<~XMP
      <rdf:Description rdf:about="" xmlns:pdfaExtension="http://www.aiim.org/pdfa/ns/extension/" xmlns:pdfaSchema="http://www.aiim.org/pdfa/ns/schema#" xmlns:pdfaProperty="http://www.aiim.org/pdfa/ns/property#">
      <pdfaExtension:schemas><rdf:Bag><rdf:li rdf:parseType="Resource">
      <pdfaSchema:schema>PDF/UA Universal Accessibility Schema</pdfaSchema:schema>
      <pdfaSchema:namespaceURI>http://www.aiim.org/pdfua/ns/id/</pdfaSchema:namespaceURI>
      <pdfaSchema:prefix>pdfuaid</pdfaSchema:prefix>
      <pdfaSchema:property><rdf:Seq><rdf:li rdf:parseType="Resource">
      <pdfaProperty:name>part</pdfaProperty:name>
      <pdfaProperty:valueType>Integer</pdfaProperty:valueType>
      <pdfaProperty:category>internal</pdfaProperty:category>
      <pdfaProperty:description>Part of ISO 14289 the file conforms to</pdfaProperty:description>
      </rdf:li></rdf:Seq></pdfaSchema:property>
      </rdf:li></rdf:Bag></pdfaExtension:schemas>
      </rdf:Description>
    XMP

    def output_intent
      if @icc_profile
        data = File.binread(@icc_profile)
        n = data.byteslice(16, 4) == "CMYK" ? 4 : 3
        name = File.basename(@icc_profile, ".*")
      else
        data = PdfWriter.srgb_profile
        n = 3
        name = "sRGB IEC61966-2.1"
      end
      icc = add(stream("<< /N #{n}", data))
      add("<< /Type /OutputIntent /S /GTS_PDFA1 /OutputConditionIdentifier #{text_string(name)} " \
          "/Info #{text_string(name)} /DestOutputProfile #{icc} 0 R >>")
    end

    # --- colour ------------------------------------------------------------------

    COLOR_OP = /(?<![\d.])(\d*\.?\d+) (\d*\.?\d+) (\d*\.?\d+) (rg|RG)(?=\s|\z)/.freeze

    def cmyk_op(op)
      op.gsub(COLOR_OP) do
        c, m, y, k = PdfWriter.rgb_to_cmyk(Regexp.last_match(1).to_f, Regexp.last_match(2).to_f, Regexp.last_match(3).to_f)
        "#{fmt(c)} #{fmt(m)} #{fmt(y)} #{fmt(k)} #{Regexp.last_match(4) == 'rg' ? 'k' : 'K'}"
      end
    end

    # --- strings -----------------------------------------------------------------

    # A PDF text string: literal when ASCII, otherwise UTF-16BE with a byte-order mark.
    def text_string(str)
      s = str.to_s
      if s.ascii_only?
        "(#{s.gsub('\\', '\\\\\\\\').gsub('(', '\\(').gsub(')', '\\)')})"
      else
        "<FEFF#{utf16_hex(s)}>"
      end
    end

    def fmt(num)
      v = num.to_f
      return "0" if !v.finite? || v.abs < 1e-7

      format("%.3f", v).sub(/\.?0+\z/, "")
    end

    class << self
      # Naive device conversion (no colour management): K from the darkest channel.
      def rgb_to_cmyk(r, g, b)
        k = 1.0 - [r, g, b].max
        return [0.0, 0.0, 0.0, 1.0] if k >= 0.9999

        [(1 - r - k) / (1 - k), (1 - g - k) / (1 - k), (1 - b - k) / (1 - k), k]
      end

      def rgb_bytes_to_cmyk(rgb)
        out = String.new(capacity: rgb.bytesize / 3 * 4, encoding: Encoding::BINARY)
        rgb.unpack("C*").each_slice(3) do |r, g, b|
          c, m, y, k = rgb_to_cmyk(r / 255.0, g / 255.0, b / 255.0)
          out << [(c * 255).round, (m * 255).round, (y * 255).round, (k * 255).round].pack("C4")
        end
        out
      end

      # A compact ICC v2 sRGB display profile (D50 PCS, Bradford-adapted primaries, a
      # 1024-point sRGB tone curve), used as the PDF/A output intent.
      def srgb_profile
        @srgb_profile ||= begin
          s15 = ->(v) { [(v * 65_536).round].pack("l>") }
          xyz = ->(x, y, z) { "XYZ \x00\x00\x00\x00".b + s15.call(x) + s15.call(y) + s15.call(z) }
          curve = (0...1024).map do |i|
            v = i / 1023.0
            lin = v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055)**2.4
            (lin * 65_535).round
          end
          curv = "curv\x00\x00\x00\x00".b + [curve.length].pack("N") + curve.pack("n*")
          desc_text = "sRGB IEC61966-2.1\x00"
          desc = "desc\x00\x00\x00\x00".b + [desc_text.bytesize].pack("N") + desc_text.b +
                 [0, 0].pack("NN") + [0].pack("n") + [0].pack("C") + ("\x00" * 67).b
          cprt = "text\x00\x00\x00\x00No copyright, use freely\x00".b
          tags = [
            ["desc", desc], ["cprt", cprt], ["wtpt", xyz.call(0.9642, 1.0, 0.8249)],
            ["rXYZ", xyz.call(0.4361, 0.2225, 0.0139)], ["gXYZ", xyz.call(0.3851, 0.7169, 0.0971)],
            ["bXYZ", xyz.call(0.1431, 0.0606, 0.7141)], ["rTRC", curv], ["gTRC", :rTRC], ["bTRC", :rTRC]
          ]
          table_size = 4 + 12 * tags.length
          offset = 128 + table_size
          data = +"".b
          entries = []
          placed = {}
          tags.each do |sig, body|
            if body.is_a?(Symbol)
              entries << [sig, *placed.fetch(body.to_s)]
              next
            end
            data << ("\x00".b * ((4 - data.bytesize % 4) % 4))
            placed[sig] = [offset + data.bytesize, body.bytesize]
            entries << [sig, offset + data.bytesize, body.bytesize]
            data << body
          end
          table = [tags.length].pack("N") + entries.map { |sig, off, len| sig.b + [off, len].pack("NN") }.join.b
          size = 128 + table.bytesize + data.bytesize
          header = [size].pack("N") + "\x00\x00\x00\x00".b + [0x02100000].pack("N") + "mntrRGB XYZ ".b +
                   [2026, 1, 1, 0, 0, 0].pack("n6") + "acsp".b + ("\x00".b * 24) + [0].pack("N") +
                   s15.call(0.9642) + s15.call(1.0) + s15.call(0.8249) + ("\x00".b * 48)
          raise "ICC header size" unless header.bytesize == 128

          header + table + data
        end
      end
    end
  end
end
