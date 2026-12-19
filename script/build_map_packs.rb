# frozen_string_literal: true

# Builds rbplot's map data from Natural Earth 10m (public domain):
#
# (GEO = gems/rbplot-maps/lib/rbplot/geo, in the rbplot-maps gem)
#   GEO/{world,india,usa}.json              bundled boundaries, low detail
#   GEO/worldviews.json                     how each country's official view differs (low)
#   docs/maps/rbplot-maps-medium.json       optional download: everything at medium detail
#   GEO/packs.json                          manifest (URL, size, SHA-256) for `rbplot maps install`
#
#   ruby script/build_map_packs.rb [--cache DIR] [--only-worldviews IND,CHN]
#
# Downloads about 350 MB the first time (cached in tmp/naturalearth). Shared borders are
# simplified once, as arcs, so neighbouring regions stay flush after simplification.
require "json"
require "digest"
require "fileutils"
require "net/http"
require "set"
require "optparse"
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__), File.expand_path("../gems/rbplot-maps/lib", __dir__))
require "rbplot"
require "rbplot/geo/shapefile"

ROOT = File.expand_path("..", __dir__)
NE_BASE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/10m_cultural"
SOURCE = "Natural Earth 10m (public domain), naturalearthdata.com. Simplified; coordinates are degrees x 100."
PACK_URL = "https://pranavgarg.in/rbplot/maps"

# Natural Earth publishes these "points of view": each country's legal view of disputed borders.
WORLDVIEWS = {
  "ARG" => "Argentina", "BDG" => "Bangladesh", "BRA" => "Brazil", "CHN" => "China", "DEU" => "Germany",
  "EGY" => "Egypt", "ESP" => "Spain", "FRA" => "France", "GBR" => "United Kingdom", "GRC" => "Greece",
  "IDN" => "Indonesia", "IND" => "India", "ISR" => "Israel", "ITA" => "Italy", "JPN" => "Japan",
  "KOR" => "South Korea", "MAR" => "Morocco", "NEP" => "Nepal", "NLD" => "Netherlands", "PAK" => "Pakistan",
  "PER" => "Peru", "POL" => "Poland", "PRT" => "Portugal", "PSE" => "Palestine", "RUS" => "Russia",
  "SAU" => "Saudi Arabia", "SWE" => "Sweden", "TUR" => "Turkey", "TWN" => "Taiwan", "UKR" => "Ukraine",
  "USA" => "United States", "VNM" => "Vietnam", "ISO" => "ISO 3166-1", "TLC" => "Lowest common denominator"
}.freeze

# India's official map: Ladakh and Jammu and Kashmir include the areas India claims.
INDIA_OFFICIAL = {
  "Ladakh" => ["Aksai Chin", "Shaksam Valley", "Gilgit-Baltistan", "Siachen Glacier"],
  "Jammu and Kashmir" => ["Azad Kashmir"]
}.freeze

DETAIL = {
  low: { world: [0.2, 0.12], india: [0.025, 0.002], usa: [0.07, 0.01] },
  medium: { world: [0.03, 0.004], india: [0.006, 0.0002], usa: [0.01, 0.0005] }
}.freeze

opts = { cache: File.join(ROOT, "tmp/naturalearth"), only: nil }
OptionParser.new do |o|
  o.on("--cache DIR") { |v| opts[:cache] = v }
  o.on("--only-worldviews LIST") { |v| opts[:only] = v.split(",").map(&:upcase) }
end.parse!
FileUtils.mkdir_p(opts[:cache])

def fetch(name, cache)
  %w[shp dbf cpg].each do |ext|
    path = File.join(cache, "#{name}.#{ext}")
    next if File.exist?(path)

    uri = URI("#{NE_BASE}/#{name}.#{ext}")
    res = Net::HTTP.get_response(uri)
    next if ext == "cpg" && !res.is_a?(Net::HTTPSuccess)
    return nil unless res.is_a?(Net::HTTPSuccess)

    File.binwrite(path, res.body)
  end
  File.join(cache, "#{name}.shp")
end

def area(ring) = Rbplot::Geo::Shapefile.signed_area(ring)

def q(pt) = [(pt[0] * 1e6).round, (pt[1] * 1e6).round]

# ---------------------------------------------------------------- region union (dissolve)

# Union of polygons that share exact vertices: shared edges cancel, the rest chain into rings.
def dissolve(rings)
  edges = Hash.new(0)
  rings.each do |r|
    pts = (area(r).negative? ? r.reverse : r).map { |p| q(p) }
    pts.each_cons(2) { |a, b| edges[[a, b]] += 1 unless a == b }
  end
  edges.keys.each do |a, b|
    m = [edges[[a, b]], edges[[b, a]]].min
    next unless m.positive?

    edges[[a, b]] -= m
    edges[[b, a]] -= m
  end
  nxt = Hash.new { |h, k| h[k] = [] }
  edges.each { |(a, b), c| c.times { nxt[a] << b } }
  out = []
  loop do
    start = nxt.find { |_, v| !v.empty? }&.first or break
    ring = [start]
    cur = start
    while (b = nxt[cur].shift)
      ring << b
      cur = b
      break if b == start
    end
    out << ring.map { |x, y| [x / 1e6, y / 1e6] }
  end
  out.select { |r| r.length >= 4 && area(r).abs > 1e-6 }
end

# ---------------------------------------------------------------- topology-aware simplify

def dp(pts, tol)
  return pts if pts.length < 3

  keep = Array.new(pts.length, false)
  keep[0] = keep[-1] = true
  stack = [[0, pts.length - 1]]
  until stack.empty?
    a, b = stack.pop
    ax, ay = pts[a]
    bx, by = pts[b]
    dx = bx - ax
    dy = by - ay
    len = Math.sqrt(dx * dx + dy * dy)
    best = -1.0
    bi = nil
    ((a + 1)...b).each do |i|
      px, py = pts[i]
      d = len.zero? ? Math.sqrt((px - ax)**2 + (py - ay)**2) : (dy * px - dx * py + bx * ay - by * ax).abs / len
      if d > best
        best = d
        bi = i
      end
    end
    next unless bi && best > tol

    keep[bi] = true
    stack << [a, bi] << [bi, b]
  end
  pts.each_with_index.select { |_, i| keep[i] }.map(&:first)
end

# Simplifies every ring of every feature together. Vertices where the set of neighbouring
# rings changes are junctions; the arcs between junctions are simplified once and shared.
def simplify_all(features, tol, min_area)
  rings = []
  features.each_with_index { |f, fi| f[:rings].each { |r| rings << [fi, r.map { |p| q(p) }] } }
  edge_rings = Hash.new { |h, k| h[k] = Set.new }
  rings.each_with_index do |(_, pts), ri|
    pts.each_cons(2) { |a, b| edge_rings[(a <=> b) <= 0 ? [a, b] : [b, a]] << ri unless a == b }
  end
  arc_cache = {}
  tol_q = tol * 1e6
  out = Array.new(features.length) { [] }
  rings.each_with_index do |(fi, pts), ri|
    pts = pts.each_with_object([]) { |p, acc| acc << p unless acc.last == p }
    next if pts.length < 4

    owners = pts.each_cons(2).map { |a, b| edge_rings[(a <=> b) <= 0 ? [a, b] : [b, a]].to_a.sort }
    cuts = (0...owners.length).select { |i| owners[i] != owners[i - 1] }
    simplified =
      if cuts.empty?
        # Island or a ring with a single neighbour all round: split in half so DP keeps area.
        mid = pts.length / 2
        dp(pts[0..mid], tol_q) + dp(pts[mid..], tol_q)[1..]
      else
        ring_pts = pts[0...-1]
        n = ring_pts.length
        acc = []
        cuts.each_with_index do |c, k|
          stop = cuts[(k + 1) % cuts.length]
          stop += n if stop <= c
          arc = (c..stop).map { |i| ring_pts[i % n] }
          rev = arc.reverse
          canon = (rev <=> arc).negative? ? rev : arc
          s = (arc_cache[canon] ||= dp(canon, tol_q))
          s = s.reverse unless canon.equal?(arc)
          acc.concat(acc.empty? ? s : s[1..])
        end
        acc
      end
    ring = simplified.map { |x, y| [(x / 1e4.to_f).round, (y / 1e4.to_f).round] } # degrees x 100
    ring = ring.each_with_object([]) { |p, a| a << p unless a.last == p }
    next if ring.length < 4 || area(ring).abs / 1e4 < min_area

    out[fi] << ring
  end
  features.each_with_index.map do |f, fi|
    rings_out = out[fi]
    if rings_out.empty? # keep tiny countries visible: their largest ring, lightly simplified
      big = f[:rings].max_by { |r| area(r).abs }
      pts = big.map { |p| q(p) }
      mid = pts.length / 2
      s = dp(pts[0..mid], tol_q / 3) + dp(pts[mid..], tol_q / 3)[1..]
      rings_out = [s.map { |x, y| [(x / 1e4.to_f).round, (y / 1e4.to_f).round] }]
    end
    f.reject { |k, _| k == :rings }.merge(rings: rings_out.map(&:flatten))
  end
end

# ---------------------------------------------------------------- readers

def outer_rings(record) = record.polygons.map(&:first)

def world_features(path)
  Rbplot::Geo::Shapefile.read(path).map do |r|
    a = r.attributes
    iso3 = [a["ISO_A3"], a["ISO_A3_EH"], a["ADM0_A3"]].find { |v| v.to_s.match?(/\A[A-Z]{3}\z/) }
    iso2 = [a["ISO_A2"], a["ISO_A2_EH"]].find { |v| v.to_s.match?(/\A[A-Z]{2}\z/) }
    { id: a["ADM0_A3"], name: a["NAME"], iso_a3: iso3, iso_a2: iso2, continent: a["CONTINENT"], rings: outer_rings(r) }
  end
end

def compact(features)
  features.map { |f| f.compact.transform_keys(&:to_s) }
end

# What a worldview changes: whole features removed, and per feature the base rings it keeps
# (by index) plus the rings it adds. Unchanged rings are not repeated.
def delta(base, view)
  by_id = base.to_h { |f| [f[:id], f] }
  view_ids = view.map { |f| f[:id] }.to_set
  changes = view.filter_map do |f|
    b = by_id[f[:id]]
    next compact([f]).first if b.nil?
    next if b[:rings] == f[:rings] && b[:name] == f[:name]

    keep = b[:rings].each_index.select { |i| f[:rings].include?(b[:rings][i]) }
    add = f[:rings].reject { |r| b[:rings].include?(r) }
    entry = { "id" => f[:id], "keep" => keep, "rings" => add }
    entry["name"] = f[:name] if f[:name] != b[:name]
    entry
  end
  remove = base.map { |f| f[:id] }.reject { |id| view_ids.include?(id) }
  out = {}
  out["change"] = changes unless changes.empty?
  out["remove"] = remove unless remove.empty?
  out
end

# ---------------------------------------------------------------- build

cache = opts[:cache]
puts "Reading Natural Earth (cache: #{cache})"
world_raw = world_features(fetch("ne_10m_admin_0_countries", cache) || abort("download failed"))
admin1 = Rbplot::Geo::Shapefile.read(fetch("ne_10m_admin_1_states_provinces", cache) || abort("download failed"))
disputed = Rbplot::Geo::Shapefile.read(fetch("ne_10m_admin_0_disputed_areas", cache) || abort("download failed"))

india_raw = admin1.select { |r| r.attributes["adm0_a3"] == "IND" }.map do |r|
  { id: r.attributes["iso_3166_2"], name: r.attributes["name"], code: r.attributes["iso_3166_2"], rings: outer_rings(r) }
end
usa_raw = admin1.select { |r| r.attributes["adm0_a3"] == "USA" }.map do |r|
  { id: r.attributes["postal"], name: r.attributes["name"], code: r.attributes["postal"], rings: outer_rings(r) }
end
india_official = india_raw.map do |f|
  extra = INDIA_OFFICIAL[f[:name]]
  next f unless extra

  add = extra.flat_map do |n|
    rec = disputed.find { |d| d.attributes["BRK_NAME"] == n } || abort("disputed area #{n} missing")
    outer_rings(rec)
  end
  f.merge(rings: dissolve(f[:rings] + add))
end

views = {}
(opts[:only] || WORLDVIEWS.keys).each do |code|
  path = fetch("ne_10m_admin_0_countries_#{code.downcase}", cache)
  unless path
    warn "  worldview #{code}: not published, skipped"
    next
  end
  views[code] = world_features(path)
  puts "  worldview #{code}: #{views[code].length} countries"
end

bundle = {}
DETAIL.each do |detail, tols|
  puts "Simplifying (#{detail})"
  world = simplify_all(world_raw, *tols[:world])
  # Simplify India's two variants together so the official states keep flush borders.
  india_all = simplify_all(india_raw + india_official.select { |f| INDIA_OFFICIAL.key?(f[:name]) }, *tols[:india])
  india = india_all.first(india_raw.length)
  india_off = india.map { |f| india_all.drop(india_raw.length).find { |o| o[:id] == f[:id] } || f }
  usa = simplify_all(usa_raw, *tols[:usa])
  wv = views.to_h do |code, raw|
    maps = { "world" => delta(world, simplify_all(raw, *tols[:world])) }
    maps["india"] = delta(india, india_off) if code == "IND"
    [code, { "title" => WORLDVIEWS[code], "maps" => maps.reject { |_, v| v.empty? } }]
  end
  bundle[detail] = {
    "world" => { "format" => "rbplot-map/1", "name" => "world", "detail" => detail.to_s, "source" => SOURCE, "features" => compact(world) },
    "india" => { "format" => "rbplot-map/1", "name" => "india", "detail" => detail.to_s, "source" => SOURCE, "features" => compact(india) },
    "usa" => { "format" => "rbplot-map/1", "name" => "usa", "detail" => detail.to_s, "source" => SOURCE, "features" => compact(usa) },
    "worldviews" => { "format" => "rbplot-worldviews/1", "detail" => detail.to_s, "source" => SOURCE, "worldviews" => wv }
  }
end

geo_dir = File.join(ROOT, "gems/rbplot-maps/lib/rbplot/geo")
bundle[:low].each do |name, data|
  path = File.join(geo_dir, "#{name}.json")
  File.write(path, JSON.generate(data))
  puts format("  %-28s %7.1f KB", path.delete_prefix("#{ROOT}/"), File.size(path) / 1024.0)
end

maps_dir = File.join(ROOT, "docs/maps")
FileUtils.mkdir_p(maps_dir)
pack = { "format" => "rbplot-mappack/1", "detail" => "medium", "source" => SOURCE,
         "maps" => bundle[:medium].except("worldviews"), "worldviews" => bundle[:medium]["worldviews"]["worldviews"] }
body = JSON.generate(pack)
pack_path = File.join(maps_dir, "rbplot-maps-medium.json")
File.write(pack_path, body)
puts format("  %-28s %7.1f KB", pack_path.delete_prefix("#{ROOT}/"), body.bytesize / 1024.0)
manifest = { "format" => "rbplot-packs/1", "base_url" => PACK_URL,
             "packs" => { "medium" => { "file" => File.basename(pack_path), "bytes" => body.bytesize,
                                        "sha256" => Digest::SHA256.hexdigest(body),
                                        "description" => "World, India and US boundaries at medium detail, with every worldview" } } }
File.write(File.join(geo_dir, "packs.json"), JSON.pretty_generate(manifest) + "\n")
puts "Done."
