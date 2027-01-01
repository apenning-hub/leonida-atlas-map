import Foundation
import CoreGraphics

/// One end of a trip.
struct Spot: Equatable {
    let name: String
    let p: CGPoint          // game coordinates
    var item: MapItem?
    /// How far its middle reaches, for a district: the line of a drive starts and stops at its edge, as it's no address.
    var reach: Double?
    init(_ i: MapItem) { name = i.name; p = CGPoint(x: i.x, y: i.y); item = i }
    init(_ name: String, _ p: CGPoint) { self.name = name; self.p = p }
}

/// A drive from one place to another, along the roads.
struct Trip: Equatable, Identifiable {
    let id = UUID()
    let from: Spot, to: Spot
    let path: [CGPoint]         // game coordinates
    let metres: Double          // by road
    let seconds: Double
    /// Off the road at each end.
    let before: Double, after: Double
    /// Metres on each kind of road: highway, main, street, track.
    let kinds: [Double]
    let via: [String]
    var by = Travel.car
    /// The places it calls at, in order, the last one too. Empty when it goes straight there.
    var calls: [Call] = []
    struct Call { let spot: Spot, at: CGPoint, metres: Double, seconds: Double }        // `at`: where on the road; the rest is from the one before

    var direct: Double { let all = [from.p] + (calls.isEmpty ? [to.p] : calls.map(\.spot.p)); return zip(all, all.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
    /// "to Port Gellhorn", "to Port Gellhorn via Hamlet", "to Hamlet and back"
    var goal: String {
        let on = calls.dropLast().map(\.spot.name).formatted(.list(type: .and))
        return on.isEmpty ? "to \(to.name)" : from.p == to.p ? "to \(on) and back" : "to \(to.name) via \(on)"
    }
    var flying: Double { direct / 55 + 20 }
    var running: Double { direct * 1.25 / 5 }
    var heading: String { Bearing(x: from.p.x, y: from.p.y, to: to.p).direction }
    static func clock(_ s: Double) -> String {
        s < 50 ? "under a minute" : s < 5400 ? "\(max(1, Int((s / 60).rounded()))) min" : "\(Int(s / 3600)) h \(Int(s / 60) % 60) min"
    }
    /// "5.4 km, about 4 min by car"
    var short: String { "\(Bearing.format(metres)), \(seconds < 50 ? "under a minute" : "about " + Self.clock(seconds)) \(by.by)" }
    static func == (a: Trip, b: Trip) -> Bool { a.id == b.id }
}

/// The road network, joined up for finding the quickest way (data/roads.json, from tools/build_roads.py). The same sums as web/roads.js: tools/check_routes.mjs holds the two to one list of answers.
/// A trip goes from piece of road to piece of road, not from point to point, so that turning costs time. Drive 2e goes along piece e from its first end to its second, 2e + 1 back again.
final class Roads: @unchecked Sendable {
    /// A numbered road's sign.
    struct Shield: Codable { let ref: String, x: Double, y: Double }
    /// Where on the road a trip starts or stops: the piece, how far along it (0 to 1), how far off the road, and which stretch of the piece.
    struct Place { let e: Int, t: Double, d: Double, at: CGPoint, i: Int }
    private struct File: Codable { let pace: [Double], points: [Int], edges: [Int], shape: [Int], shields: [Shield] }
    private static let group = [0, 0, 1, 1, 1, 2, 2, 3, 3, 3, 3], gap: UInt8 = 10, main: UInt8 = 4       // kinds as people say them: highway, main road, street, track
    private static let onFoot = 6.0, cell = 200.0
    /// How much further a street may be than a highway and still be where you get on and off: nobody climbs the barrier.
    private static let highway = 150.0
    /// Seconds to turn round on the spot, by kind of road.
    private static let back = [60.0, 60, 60, 45, 45, 35, 30, 20, 15, 15, 15]
    private let ends: [CGPoint], lines: [[CGPoint]]
    private let kind: [UInt8], one: [Bool], under: [Bool], secs: [Double], long: [Double], end: [Int32], out: [Int16], into: [Int16], arms: [UInt8], top: [UInt8]
    private let first: [Int32], next: [Int32]
    private let signs: [(ref: String, on: Set<Int>)]
    let shields: [Shield]
    private var cells: [Int: [(e: Int32, i: Int32)]] = [:]
    private let fast: Double, sea: Sea?

    static var expected: Bool { AtlasData.bundleURL("roads") != nil }
    static func load(_ url: URL? = AtlasData.bundleURL("roads")) -> Roads? {
        guard let u = url, let d = try? Data(contentsOf: u), let f = try? JSONDecoder().decode(File.self, from: d) else { return nil }
        return Roads(f)
    }

    /// Where a boat can go (data/open/water.bin, from tools/build_water.py).
    private struct Sea {
        let x0: Int, y0: Int, cell: Int, w: Int, h: Int, bits: Data
        init?(_ d: Data) {
            guard d.count > 20 else { return nil }
            let v = d.withUnsafeBytes { b in (0..<5).map { Int(b.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self)) } }
            (x0, y0, cell, w, h) = (v[0], v[1], v[2], v[3], v[4]); bits = d.subdata(in: 20..<d.count)
        }
        func wet(_ c: Int, _ r: Int) -> Bool { c >= 0 && r >= 0 && c < w && r < h && bits[r * (w / 8) + c / 8] & (128 >> UInt8(c % 8)) != 0 }
        func wet(_ p: CGPoint) -> Bool { wet(Int((p.x - Double(x0)) / Double(cell)), Int((p.y - Double(y0)) / Double(cell))) }
        /// Open water all the way from one point to another.
        func clear(_ a: CGPoint, _ b: CGPoint) -> Bool {
            let n = max(1, Int(hypot(a.x - b.x, a.y - b.y) / Double(cell) * 2.5))
            for k in 0...n { let t = Double(k) / Double(n); if !wet(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) { return false } }
            return true
        }
    }
    func wet(_ p: CGPoint) -> Bool { sea?.wet(p) ?? false }
    static func water() -> Roads? {
        guard let u = Bundle.main.url(forResource: "water", withExtension: "bin"), let d = try? Data(contentsOf: u), let s = Sea(d) else { return nil }
        var id = [Int](repeating: -1, count: s.w * s.h), p: [CGPoint] = [], e: [Int] = []
        for r in 0..<s.h { for c in 0..<s.w where s.wet(c, r) { id[r * s.w + c] = p.count; p.append(CGPoint(x: Double(s.x0 + c * s.cell + s.cell / 2), y: Double(s.y0 + r * s.cell + s.cell / 2))) } }
        for r in 0..<s.h { for c in 0..<s.w where s.wet(c, r) {
            let i = id[r * s.w + c]
            if s.wet(c + 1, r) { e += [i, id[r * s.w + c + 1], 0] }
            if s.wet(c, r + 1) { e += [i, id[(r + 1) * s.w + c], 0] }
            if s.wet(c + 1, r + 1), s.wet(c + 1, r), s.wet(c, r + 1) { e += [i, id[(r + 1) * s.w + c + 1], 0] }
            if s.wet(c - 1, r + 1), s.wet(c - 1, r), s.wet(c, r + 1) { e += [i, id[(r + 1) * s.w + c - 1], 0] }
        } }
        return Roads(points: p, edges: e, pace: [26], sea: s)
    }

    /// A network from plain lists: points, and for each straight piece the two it joins and its kind (16 more when it's one-way, from the first to the second).
    convenience init(points p: [CGPoint], edges: [Int], pace: [Double] = [40, 25, 33, 27, 24, 21, 18, 8, 5, 12, 5]) { self.init(points: p, edges: edges, pace: pace, sea: nil) }
    private convenience init(points p: [CGPoint], edges: [Int], pace: [Double], sea: Sea?) {
        let m = edges.count / 3
        var lines: [[CGPoint]] = [], secs: [Double] = [], way: [Int] = [], end: [Int32] = [], turn: [Int] = []
        lines.reserveCapacity(m); secs.reserveCapacity(m); way.reserveCapacity(m); end.reserveCapacity(2 * m); turn.reserveCapacity(2 * m)
        for k in 0..<m {
            let a = edges[3 * k], b = edges[3 * k + 1], w = edges[3 * k + 2], h = (Int((atan2(p[b].y - p[a].y, p[b].x - p[a].x) * 180 / .pi).rounded()) + 360) % 360
            lines.append([p[a], p[b]]); way.append(w); end += [Int32(a), Int32(b)]; turn += [h, h]; secs.append(hypot(p[a].x - p[b].x, p[a].y - p[b].y) / pace[w % 16])
        }
        self.init(ends: p, lines: lines, way: way, secs: secs, end: end, turn: turn, shields: [], fast: pace.max() ?? 1, sea: sea)
    }
    private convenience init(_ f: File) {
        let m = f.edges.count / 7, p = (0..<f.points.count / 2).map { CGPoint(x: Double(f.points[2 * $0]) / 10, y: Double(f.points[2 * $0 + 1]) / 10) }
        var lines: [[CGPoint]] = [], secs: [Double] = [], way: [Int] = [], end: [Int32] = [], turn: [Int] = [], s = 0
        for e in 0..<m {
            let k = 7 * e, a = f.edges[k], b = f.edges[k + 1]
            var x = f.points[2 * a], y = f.points[2 * a + 1], l = [p[a]]
            for _ in 0..<f.edges[k + 6] { x += f.shape[s]; y += f.shape[s + 1]; s += 2; l.append(CGPoint(x: Double(x) / 10, y: Double(y) / 10)) }
            l.append(p[b]); lines.append(l); way.append(f.edges[k + 2]); secs.append(Double(f.edges[k + 3]) / 100); end += [Int32(a), Int32(b)]; turn += [f.edges[k + 4], f.edges[k + 5]]
        }
        self.init(ends: p, lines: lines, way: way, secs: secs, end: end, turn: turn, shields: f.shields, fast: f.pace.max() ?? 1, sea: nil)
    }
    private init(ends: [CGPoint], lines: [[CGPoint]], way: [Int], secs: [Double], end: [Int32], turn: [Int], shields: [Shield], fast: Double, sea: Sea?) {
        let n = ends.count, m = lines.count
        self.ends = ends; self.lines = lines; self.secs = secs; self.end = end; self.shields = shields; self.fast = fast; self.sea = sea
        kind = way.map { UInt8($0 % 16) }; one = way.map { $0 & 16 > 0 }; under = way.map { $0 & 32 > 0 }
        var out = [Int16](repeating: 0, count: 2 * m), into = out, arms = [UInt8](repeating: 0, count: n), top = [UInt8](repeating: 99, count: n), start = [Int32](repeating: 0, count: n + 1)
        for e in 0..<m {
            out[2 * e] = Int16(turn[2 * e]); into[2 * e] = Int16(turn[2 * e + 1]); out[2 * e + 1] = Int16((turn[2 * e + 1] + 180) % 360); into[2 * e + 1] = Int16((turn[2 * e] + 180) % 360)
            for q in [Int(end[2 * e]), Int(end[2 * e + 1])] { arms[q] += 1; top[q] = min(top[q], UInt8(way[e] % 16)); start[q + 1] += 1 }
        }
        for i in 0..<n { start[i + 1] += start[i] }
        var fill = start, next = [Int32](repeating: 0, count: 2 * m)
        for u in 0..<(2 * m) { let q = Int(end[u]); next[Int(fill[q])] = Int32(u); fill[q] += 1 }
        // only the network that reaches everywhere counts: roads.json has no other, the sea has lakes
        var part = [Int32](repeating: -1, count: n), sizes: [Int] = []
        for s in 0..<n where part[s] < 0 {
            var stack = [s], size = 0; let g = Int32(sizes.count); part[s] = g
            while let x = stack.popLast() { size += 1; for i in Int(start[x])..<Int(start[x + 1]) { let y = Int(end[Int(next[i]) ^ 1]); if part[y] < 0 { part[y] = g; stack.append(y) } } }
            sizes.append(size)
        }
        let big = Int32(sizes.indices.max { sizes[$0] < sizes[$1] } ?? 0)
        self.out = out; self.into = into; self.arms = arms; self.top = top; first = start; self.next = next
        var long = [Double](repeating: 0, count: m), cells: [Int: [(e: Int32, i: Int32)]] = [:]
        for e in 0..<m {
            let p = lines[e]
            for i in 1..<p.count {
                let u = p[i - 1], v = p[i]; long[e] += hypot(v.x - u.x, v.y - u.y)
                if part[Int(end[2 * e])] != big { continue }
                for c in Self.at(min(u.x, v.x))...Self.at(max(u.x, v.x)) { for r in Self.at(min(u.y, v.y))...Self.at(max(u.y, v.y)) { cells[c * 4096 + r, default: []].append((Int32(e), Int32(i))) } }
            }
        }
        self.long = long; self.cells = cells
        let kind = kind
        signs = shields.map { q in
            let big = q.ref.hasPrefix("I-"), p = CGPoint(x: q.x, y: q.y); var on = Set<Int>()
            for c in -1...1 { for r in -1...1 { for s in cells[(Self.at(p.x) + c) * 4096 + Self.at(p.y) + r] ?? [] {
                let e = Int(s.e), k = kind[e], z = Self.foot(p, lines[e][Int(s.i) - 1], lines[e][Int(s.i)])
                if big ? k < 2 : k > 1 && k <= Self.main, hypot(z.x - p.x, z.y - p.y) < 130 { on.insert(e) }
            } } }
            return (q.ref, on)
        }
    }
    private static func at(_ v: Double) -> Int { Int((v / cell).rounded(.down)) }
    /// The closest point to `p` on the way from `u` to `v`.
    private static func foot(_ p: CGPoint, _ u: CGPoint, _ v: CGPoint) -> CGPoint {
        let dx = v.x - u.x, dy = v.y - u.y, n = dx * dx + dy * dy, t = max(0, min(1, ((p.x - u.x) * dx + (p.y - u.y) * dy) / (n == 0 ? 1 : n)))
        return CGPoint(x: u.x + dx * t, y: u.y + dy * t)
    }

    /// Where to get on or off the road for a place.
    func nearest(_ p: CGPoint) -> Place? {
        var best: (e: Int, i: Int, d: Double, at: CGPoint)?, score = Double.infinity
        let c = Self.at(p.x), r = Self.at(p.y)
        for ring in 0..<80 {
            if Double(ring - 1) * Self.cell >= score { break }
            for i in -ring...ring { for j in stride(from: -ring, through: ring, by: abs(i) == ring ? 1 : max(1, 2 * ring)) {
                for s in cells[(c + i) * 4096 + r + j] ?? [] {
                    let e = Int(s.e), k = kind[e]; if k == Self.gap || under[e] { continue }
                    let z = Self.foot(p, lines[e][Int(s.i) - 1], lines[e][Int(s.i)]), d = hypot(z.x - p.x, z.y - p.y), v = d + (sea == nil && k < 2 && d > 8 ? Self.highway : 0)
                    if v < score { score = Double(v); best = (e, Int(s.i), Double(d), z) }
                }
            } }
        }
        guard let b = best else { return nil }
        let q = lines[b.e]; var l = 0.0
        for i in 1..<max(1, b.i) { l += hypot(q[i].x - q[i - 1].x, q[i].y - q[i - 1].y) }
        return Place(e: b.e, t: min(1, (l + hypot(b.at.x - q[b.i - 1].x, b.at.y - q[b.i - 1].y)) / max(long[b.e], 1e-9)), d: b.d, at: b.at, i: b.i)
    }

    /// Seconds lost from one piece of road to the next, `d` degrees to the left (or right, below 0), at point `q`.
    private func turn(_ from: UInt8, _ to: UInt8, _ d: Int, _ q: Int) -> Double {
        let a = abs(d), sharp = a <= 30 ? 0 : a <= 60 ? 2.5 : a <= 100 ? 5 : a <= 135 ? 6 : 8.0
        if arms[q] < 3 { return sharp }
        let top = top[q], left = d > 60 && top <= Self.main ? 1.5 : 0                                     // a left turn crosses the other side
        let wait = from == 1 && to == 0 ? 1.5 : from > 1 && top > 1 && from > top ? 2.0 : 0               // joining a highway; giving way to a bigger road
        return sharp + left + wait + (from < 7 && to >= 7 ? 3 : 0)                                       // yards, alleys and car parks are for getting there, not for cutting through
    }
    /// Seconds from where drive `u` begins to the place `t` along its piece.
    private func part(_ u: Int, _ t: Double) -> Double { (u & 1 == 1 ? 1 - t : t) * secs[u >> 1] }
    private func drives(_ e: Int) -> [Int] { one[e] ? [2 * e] : [2 * e, 2 * e + 1] }

    struct Spread { fileprivate let time: [Double]; let seconds: Double; fileprivate let drives: [Int] }
    /// Seconds to the end of every drive, or the quickest way to `goal`. At sea a turn costs nothing, so there it goes from point to point, which is quicker to work out.
    func spread(_ from: Place, goal: Place? = nil) -> Spread {
        let m = lines.count, dry = sea == nil, n = dry ? 2 * m : ends.count
        var time = [Double](repeating: .infinity, count: n), back = [Int32](repeating: -1, count: n), by = dry ? [] : back
        func spot(_ u: Int) -> Int { dry ? u : Int(end[u ^ 1]) }
        func left(_ u: Int) -> Double { guard let g = goal else { return 0 }; let p = ends[Int(end[u ^ 1])]; return hypot(p.x - g.at.x, p.y - g.at.y) / fast }
        var heap: [(Double, Int32)] = [], best = Double.infinity, last = -1, final = -1; let arrived = Int32(2 * m)
        func push(_ v: (Double, Int32)) {
            heap.append(v); var i = heap.count - 1
            while i > 0, heap[(i - 1) / 2].0 > v.0 { heap[i] = heap[(i - 1) / 2]; i = (i - 1) / 2 }
            heap[i] = v
        }
        func pop() -> (Double, Int32)? {
            guard let o = heap.first else { return nil }
            let v = heap.removeLast(); if heap.isEmpty { return o }
            var i = 0
            while true { var c = 2 * i + 1; if c >= heap.count { break }; if c + 1 < heap.count, heap[c + 1].0 < heap[c].0 { c += 1 }; if v.0 <= heap[c].0 { break }; heap[i] = heap[c]; i = c }
            heap[i] = v; return o
        }
        for u in drives(from.e) {
            let s = secs[from.e] - part(u, from.t)
            if s < time[spot(u)] { time[spot(u)] = s; if !dry { by[spot(u)] = Int32(u) }; push((s + left(u), Int32(u))) }
            if let g = goal, g.e == from.e, part(u, g.t) >= part(u, from.t), part(u, g.t) - part(u, from.t) < best { best = part(u, g.t) - part(u, from.t); last = -1; final = u; push((best, arrived)) }
        }
        while let (f, o) = pop() {
            if o == arrived { break }
            let u = dry ? Int(o) : Int(by[spot(Int(o))]), now = time[spot(u)]
            if f > now + left(u) + 1e-9 { continue }
            let v = Int(end[u ^ 1]), a = kind[u >> 1]
            for i in Int(first[v])..<Int(first[v + 1]) {
                let w = Int(next[i]), e = w >> 1
                if w & 1 == 1, one[e] { continue }
                var go = now
                if dry { go += w == u ^ 1 ? (arms[v] < 2 ? min(12, Self.back[Int(a)]) : Self.back[Int(a)]) : turn(a, kind[e], (Int(out[w]) - Int(into[u]) + 540) % 360 - 180, v) }
                if let g = goal, e == g.e, go + part(w, g.t) < best { best = go + part(w, g.t); last = u; final = w; push((best, arrived)) }
                let s = go + secs[e], k = spot(w)
                if s < time[k] { time[k] = s; back[k] = Int32(u); if !dry { by[k] = Int32(w) }; push((s + left(w), Int32(w))) }
            }
        }
        var all: [Int] = []
        if final >= 0 { all.append(final); var u = last; while u >= 0 { all.append(u); u = Int(back[spot(u)]) }; all.reverse() }
        return Spread(time: time, seconds: best, drives: all)
    }
    /// Seconds from a place on the road to another, after `spread(from)`.
    func seconds(_ from: Place, _ s: Spread, _ to: Place) -> Double {
        var best = Double.infinity
        for u in sea == nil ? drives(to.e) : [] { let d = s.time[u] - secs[to.e] + part(u, to.t); if to.e != from.e || d >= 0 { best = min(best, d) } }
        if sea != nil, to.e != from.e { for u in drives(to.e) { best = min(best, s.time[Int(end[u])] + part(u, to.t)) } }
        return best < .infinity ? best : spread(from, goal: to).seconds
    }

    /// The quickest way. `pace` is how you drive: 1 is the estimate, less is faster.
    func trip(from a: Spot, to b: Spot, pace: Double = 1, by: Travel = .car) -> Trip? {
        guard let s = nearest(a.p), let t = nearest(b.p) else { return nil }
        let r = spread(s, goal: t)
        guard r.seconds.isFinite, !r.drives.isEmpty else { return nil }
        var line = [s.at], kinds = [0.0, 0, 0, 0], via: [String] = []
        for (k, u) in r.drives.enumerated() {
            let e = u >> 1, p = lines[e], back = u & 1 == 1, end = k == r.drives.count - 1; var l = 0.0
            func to(_ q: CGPoint) { let d = hypot(q.x - line[line.count - 1].x, q.y - line[line.count - 1].y); l += d; if d > 0.05 { line.append(q) } }
            let lo = k > 0 ? (back ? p.count - 1 : 0) : back ? s.i - 1 : s.i, hi = !end ? (back ? 0 : p.count - 1) : back ? t.i : t.i - 1
            for i in stride(from: lo, through: hi, by: back ? -1 : 1) { to(p[i]) }
            if end { to(t.at) }
            kinds[Self.group[Int(kind[e])]] += l
            if k > 0, !end { for q in signs where q.on.contains(e) && !via.contains(q.ref) { via.append(q.ref) } }
        }
        // to an area the line ends once it's in, and from one it starts at the edge. The sums are to the middle
        func within(_ s: Spot, _ p: CGPoint) -> Bool { hypot(p.x - s.p.x, p.y - s.p.y) < s.reach ?? 0 }
        var on = line[...]
        while on.count > 2, within(b, on[on.endIndex - 2]) { on.removeLast() }
        while on.count > 2, within(a, on[on.startIndex + 1]) { on.removeFirst() }
        var path = (a.reach == nil ? [a.p] : []) + on + (b.reach != nil && t.d < 400 ? [] : [b.p])
        if let sea {                // straighten out the squares
            var out = [path[0]], i = 0
            while i < path.count - 1 { var j = min(path.count - 1, i + 120); while j > i + 1, !sea.clear(path[i], path[j]) { j -= 1 }; out.append(path[j]); i = j }
            path = out
        }
        let slow = s.d + t.d
        return Trip(from: a, to: b, path: path, metres: kinds.reduce(0, +) + slow, seconds: (r.seconds + slow / Self.onFoot) * pace, before: s.d, after: t.d, kinds: kinds, via: via, by: by)
    }

    /// One drive that calls at each of these in turn.
    func trip(through all: [Spot], pace: Double = 1) -> Trip? {
        guard all.count > 1, let to = all.last else { return nil }
        var legs: [Trip] = [], calls: [Trip.Call] = [], from = all[0]
        func holds(_ s: Spot, _ p: CGPoint) -> Bool { hypot(s.p.x - p.x, s.p.y - p.y) < s.reach ?? 0 }
        if holds(from, all[1].p) { from.reach = 0 }
        for (i, s) in all.enumerated().dropFirst() {
            var next = s; if i < all.count - 1 || holds(s, from.p) { next.reach = 0 }     // right to the middle of an area it stops in, or of the one its next or last stop is in
            guard let t = trip(from: from, to: next, pace: pace) else { return nil }
            legs.append(t); calls.append(.init(spot: s, at: s.item == nil ? t.path.last ?? s.p : s.p, metres: t.metres, seconds: t.seconds)); from = next
        }
        var via: [String] = []
        for v in legs.flatMap(\.via) where !via.contains(v) { via.append(v) }
        return Trip(from: all[0], to: to, path: legs.flatMap(\.path), metres: legs.reduce(0) { $0 + $1.metres }, seconds: legs.reduce(0) { $0 + $1.seconds }, before: legs[0].before, after: legs[legs.count - 1].after,
                    kinds: (0..<4).map { k in legs.reduce(0) { $0 + $1.kinds[k] } }, via: via, calls: legs.count > 1 ? calls : [])
    }

    /// Seconds to drive to each of these from `p`.
    func times(from p: CGPoint, to all: [CGPoint], pace: Double = 1) -> [Double] {
        guard let s = nearest(p) else { return all.map { _ in .infinity } }
        let r = spread(s)
        return all.map { q in nearest(q).map { (seconds(s, r, $0) + (s.d + $0.d) / Self.onFoot) * pace } ?? .infinity }
    }
}
