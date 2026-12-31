import Foundation
import CoreGraphics

/// One end of a trip.
struct Spot: Equatable {
    let name: String
    let p: CGPoint          // game coordinates
    var item: MapItem?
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

    var direct: Double { hypot(to.p.x - from.p.x, to.p.y - from.p.y) }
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

/// The road network, joined up for finding the quickest way (data/roads.json, from tools/build_roads.py).
final class Roads: @unchecked Sendable {
    private struct File: Codable { struct Shield: Codable { let ref: String, x: Double, y: Double }; let points: [Int], edges: [Int], shields: [Shield] }
    private let pts: [CGPoint]
    private let first: [Int32], next: [Int32], kind: [UInt8], len: [Float], cost: [Float]      // neighbours of n are first[n]..<first[n+1]
    private let main: [Bool]                                                    // on the network that reaches everywhere
    private let shields: [File.Shield]
    private var cells: [Int: [Int32]] = [:]
    private static let cell = 250.0
    /// Metres a second on a highway, main road, street and track. Guesses, at the pace people really drive in these games.
    private static let driving: [Float] = [38, 27, 19, 12]
    private let speeds: [Float]
    /// Going the wrong way down a one-way road counts this many times over: a last resort, never impossible.
    private static let wrongWay: Float = 8
    private let sea: Sea?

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
        return Roads(p, edges: e, shields: [], speeds: [26, 26, 26, 26], sea: s)
    }

    /// A network from plain lists, laid out as in roads.json.
    convenience init(points: [CGPoint], edges: [Int]) { self.init(points, edges: edges, shields: [], speeds: Self.driving, sea: nil) }
    private convenience init(_ f: File) { self.init((0..<f.points.count / 2).map { CGPoint(x: f.points[2 * $0], y: f.points[2 * $0 + 1]) }, edges: f.edges, shields: f.shields, speeds: Self.driving, sea: nil) }
    private init(_ p: [CGPoint], edges: [Int], shields: [File.Shield], speeds: [Float], sea: Sea?) {
        let n = p.count, e = edges.count / 3
        self.speeds = speeds; self.sea = sea
        var start = [Int32](repeating: 0, count: n + 1)
        for k in 0..<e { start[edges[3 * k] + 1] += 1; start[edges[3 * k + 1] + 1] += 1 }
        for i in 1...n { start[i] += start[i - 1] }
        var fill = start, to = [Int32](repeating: 0, count: 2 * e), kd = [UInt8](repeating: 0, count: 2 * e), ln = [Float](repeating: 0, count: 2 * e), cs = [Float](repeating: 0, count: 2 * e)
        for k in 0..<e {
            let a = edges[3 * k], b = edges[3 * k + 1], d = Float(hypot(p[a].x - p[b].x, p[a].y - p[b].y))
            let way = edges[3 * k + 2]       // 4 more than the kind: one-way, from a to b
            for (s, t) in [(a, b), (b, a)] { let i = Int(fill[s]); fill[s] += 1; to[i] = Int32(t); kd[i] = UInt8(way % 4); ln[i] = d; cs[i] = way > 3 && s == b ? d * Self.wrongWay : d }
        }
        var group = [Int32](repeating: -1, count: n), sizes: [Int] = []
        for s in 0..<n where group[s] < 0 {
            var stack = [s], size = 0; let g = Int32(sizes.count); group[s] = g
            while let x = stack.popLast() { size += 1; for i in Int(start[x])..<Int(start[x + 1]) where group[Int(to[i])] < 0 { group[Int(to[i])] = g; stack.append(Int(to[i])) } }
            sizes.append(size)
        }
        let big = Int32(sizes.indices.max { sizes[$0] < sizes[$1] } ?? 0)
        pts = p; first = start; next = to; kind = kd; len = ln; cost = cs; self.shields = shields
        main = group.map { $0 == big }
        for i in 0..<n where main[i] { cells[Self.key(p[i].x, p[i].y), default: []].append(Int32(i)) }
    }
    private static func key(_ x: Double, _ y: Double) -> Int { Int((x + 20000) / cell) * 1000 + Int((y + 20000) / cell) }

    /// The closest point on the road, and how far off it is.
    func nearest(_ p: CGPoint) -> (Int, Double) {
        var best = -1, d = Double.infinity
        for ring in 0..<40 {
            for i in -ring...ring { for j in -ring...ring where max(abs(i), abs(j)) == ring {
                for n in cells[Self.key(p.x + Double(i) * Self.cell, p.y + Double(j) * Self.cell)] ?? [] {
                    let m = hypot(pts[Int(n)].x - p.x, pts[Int(n)].y - p.y)
                    if m < d { d = m; best = Int(n) }
                }
            } }
            if d < Double(ring) * Self.cell { break }
        }
        return (best, d)
    }

    /// Seconds from one point to every other (or until it reaches `goal`).
    func spread(_ s: Int, goal: Int = -1) -> (time: [Float], back: [Int32]) {
        var time = [Float](repeating: .infinity, count: pts.count), back = [Int32](repeating: -1, count: pts.count)
        let top = speeds[0]
        func left(_ n: Int) -> Float { goal < 0 ? 0 : Float(hypot(pts[n].x - pts[goal].x, pts[n].y - pts[goal].y)) / top }
        var heap: [(Float, Int32)] = []
        func push(_ v: (Float, Int32)) {
            heap.append(v); var i = heap.count - 1
            while i > 0, heap[(i - 1) / 2].0 > heap[i].0 { heap.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
        }
        func pop() -> (Float, Int32)? {
            guard let out = heap.first else { return nil }
            let last = heap.removeLast(); if heap.isEmpty { return out }
            heap[0] = last; var i = 0
            while true { var c = 2 * i + 1; if c >= heap.count { break }; if c + 1 < heap.count, heap[c + 1].0 < heap[c].0 { c += 1 }; if heap[i].0 <= heap[c].0 { break }; heap.swapAt(i, c); i = c }
            return out
        }
        time[s] = 0; push((left(s), Int32(s)))
        while let (f, n32) = pop() {
            let n = Int(n32)
            if n == goal { break }
            if f > time[n] + left(n) + 0.01 { continue }
            for i in Int(first[n])..<Int(first[n + 1]) {
                let m = Int(next[i]), t = time[n] + cost[i] / speeds[Int(kind[i])]
                if t < time[m] { time[m] = t; back[m] = n32; push((t + left(m), Int32(m))) }
            }
        }
        return (time, back)
    }

    /// The quickest way. `pace` is how you drive: 1 is the guess, less is faster.
    func trip(from a: Spot, to b: Spot, pace: Double = 1, by: Travel = .car) -> Trip? {
        let (s, off) = nearest(a.p), (t, gap) = nearest(b.p)
        guard s >= 0, t >= 0 else { return nil }
        let (time, back) = spread(s, goal: t)
        guard time[t].isFinite else { return nil }
        var nodes = [t]; while nodes.last != s { nodes.append(Int(back[nodes.last!])) }
        nodes.reverse()
        var kinds = [0.0, 0, 0, 0]
        for (u, v) in zip(nodes, nodes.dropFirst()) { for i in Int(first[u])..<Int(first[u + 1]) where Int(next[i]) == v { kinds[Int(kind[i])] += Double(len[i]); break } }
        var path = [a.p] + nodes.map { pts[$0] } + [b.p]
        if let sea {                // straighten out the squares
            var out = [path[0]], i = 0
            while i < path.count - 1 { var j = min(path.count - 1, i + 120); while j > i + 1, !sea.clear(path[i], path[j]) { j -= 1 }; out.append(path[j]); i = j }
            path = out
        }
        var via: [String] = []
        for n in nodes { for q in shields where hypot(pts[n].x - q.x, pts[n].y - q.y) < 130 && !via.contains(q.ref) { via.append(q.ref) } }
        let driven = kinds.reduce(0, +), slow = off + gap
        return Trip(from: a, to: b, path: path, metres: driven + slow, seconds: (Double(time[t]) + slow / 6) * pace, before: off, after: gap, kinds: kinds, via: via, by: by)
    }

    /// Seconds to drive to each of these from `p`.
    func times(from p: CGPoint, to all: [CGPoint], pace: Double = 1) -> [Double] {
        let (s, off) = nearest(p)
        guard s >= 0 else { return all.map { _ in .infinity } }
        let time = spread(s).time
        return all.map { q in let (n, gap) = nearest(q); return n < 0 ? .infinity : (Double(time[n]) + (off + gap) / 6) * pace }
    }
}
