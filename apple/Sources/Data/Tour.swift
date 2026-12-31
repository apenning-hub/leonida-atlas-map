import Foundation
import CoreGraphics

/// How you're getting about.
enum Travel: String, CaseIterable, Identifiable, Sendable {
    case car, boat, air
    var id: String { rawValue }
    var name: String { switch self { case .car: "Car"; case .boat: "Boat"; case .air: "Helicopter" } }
    var by: String { switch self { case .car: "by car"; case .boat: "by boat"; case .air: "by helicopter" } }
    var symbol: String { switch self { case .car: "car.fill"; case .boat: "ferry.fill"; case .air: "fanblades.fill" } }
    /// Seconds spent at each stop: getting out, finding it, getting back in. A dive takes longer.
    var stopping: Double { switch self { case .car: 8; case .boat: 35; case .air: 20 } }
}

/// The quickest way round a whole set of things.
struct Tour: Equatable, Identifiable, Sendable {
    let id = UUID()
    let name: String
    let by: Travel
    let pool: [MapItem]             // what it was picked from
    let keep: Int?                  // how many are enough, if not all of them
    let stops: [MapItem]
    let legs: [Trip?]               // the way to each stop; nothing for the first if you could start anywhere
    var seconds: Double { legs.reduce(0) { $0 + ($1?.seconds ?? 0) } + Double(stops.count) * by.stopping }
    var metres: Double { legs.reduce(0) { $0 + ($1?.metres ?? 0) } }
    /// Stretches with no road or channel between them, which go straight across.
    var gaps: Int { by == .air ? 0 : legs.filter { ($0?.path.count ?? 0) == 2 && ($0?.metres ?? 0) > 250 }.count }
    /// The line still to go, from stop `n` on.
    func path(from n: Int) -> [CGPoint] { n < legs.count ? legs[n...].flatMap { $0?.path ?? [] } : [] }
    /// Where its best time is kept. A different set of stops is a different record.
    var record: String { "best|\(name)|\(by.rawValue)|\(stops.count)" }
    static func == (a: Tour, b: Tour) -> Bool { a.id == b.id }

    /// Works one out. Takes a second or two for a big set, so keep it off the main thread.
    static func plan(_ name: String, _ pool: [MapItem], from start: CGPoint?, by: Travel, keep: Int?, roads: Roads?, water: Roads?, pace: Double) -> Tour {
        let net = by == .car ? roads : by == .boat ? water : nil
        let pts = (start.map { [$0] } ?? []) + pool.map { CGPoint(x: $0.x, y: $0.y) }
        let fixed = start == nil ? 0 : 1, n = pts.count
        let d: [Float] = net?.matrix(pts, pace: pace) ?? {
            var m = [Float](repeating: 0, count: n * n)
            for i in 0..<n { for j in 0..<n where i != j { m[i * n + j] = Float(hypot(pts[i].x - pts[j].x, pts[i].y - pts[j].y) / 50) } }
            return m
        }()
        var order = Order(d: d, n: n, fixed: fixed)
        order.solve(seconds: 1.2)
        if let keep, keep < pool.count { order.trim(to: max(1, keep) + fixed); order.solve(seconds: 0.6, fresh: false) }
        let stops = order.path.dropFirst(fixed).map { pool[$0 - fixed] }
        let spots: [Spot?] = [start.map { Spot("your pin", $0) }] + stops.map { Spot($0) }
        var legs = [Trip?](repeating: nil, count: stops.count)
        legs.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            DispatchQueue.concurrentPerform(iterations: b.count) { i in
                guard let a = spots[i], let to = spots[i + 1] else { return }
                b[i] = net?.leg(from: a, to: to, pace: pace, by: by) ?? Trip.straight(a, to, by: by, speed: 50)
            }
        }
        return Tour(name: name, by: by, pool: pool, keep: keep, stops: stops, legs: legs)
    }

    /// The order to go in: nearest first, then untangled and nudged until it stops getting shorter.
    private struct Order {
        let d: [Float], n: Int, fixed: Int
        var path: [Int] = []
        init(d: [Float], n: Int, fixed: Int) { self.d = d; self.n = n; self.fixed = fixed }
        private func at(_ a: Int, _ b: Int) -> Float { a < 0 || b < 0 ? 0 : d[a * n + b] }
        private func length(_ p: [Int]) -> Float { var t: Float = 0; for i in 1..<max(1, p.count) { t += d[p[i - 1] * n + p[i]] }; return t }

        mutating func solve(seconds: Double, fresh: Bool = true) {
            guard n > 2 else { path = Array(0..<n); return }
            let until = Date.now.addingTimeInterval(seconds)
            if fresh {
                var best = Float.infinity
                // with nowhere to start from, try a few
                for s in fixed == 1 ? [0] : stride(from: 0, to: n, by: max(1, n / 12)).map({ $0 }) {
                    var left = Array(0..<n).filter { $0 != s }, p = [s]
                    while !left.isEmpty { let k = left.indices.min { at(p[p.count - 1], left[$0]) < at(p[p.count - 1], left[$1]) }!; p.append(left[k]); left.remove(at: k) }
                    let l = length(p)
                    if l < best { best = l; path = p }
                }
            }
            improve(&path, until: until.addingTimeInterval(0.8))
            var best = length(path), seed: UInt64 = 7
            func roll(_ m: Int) -> Int { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Int(seed % UInt64(m)) }
            while path.count > 7, Date.now < until {      // swap two stretches over and tidy up again; keep it if it's better
                let len = path.count - fixed
                var c = [roll(len - 1), roll(len - 1), roll(len - 1)].map { $0 + fixed + 1 }.sorted()
                if c[2] - c[0] > 60 { c = [c[0], c[0] + 1 + roll(25), c[0] + 27 + roll(25)] }
                guard c[0] < c[1], c[1] < c[2], c[2] <= path.count else { continue }
                var p = Array(path[..<c[0]] + path[c[1]..<c[2]] + path[c[0]..<c[1]] + path[c[2]...])
                improve(&p, until: until, around: path.count > 250 ? (max(fixed, c[0] - 30), min(p.count, c[2] + 30)) : nil)
                let l = length(p)
                if l < best - 0.01 { best = l; path = p }
            }
        }
        /// Takes out whichever stops cost the most to visit.
        mutating func trim(to k: Int) {
            while path.count > k {
                var worst = fixed, most = -Float.infinity
                for i in fixed..<path.count {
                    let a = i > 0 ? path[i - 1] : -1, b = i + 1 < path.count ? path[i + 1] : -1
                    let save = at(a, path[i]) + at(path[i], b) - (a < 0 || b < 0 ? 0 : at(a, b))
                    if save > most { most = save; worst = i }
                }
                path.remove(at: worst)
                if path.count % 12 == 0 { var p = path; improve(&p, until: .now.addingTimeInterval(0.15)); path = p }
            }
        }
        private func improve(_ p: inout [Int], until: Date, around: (Int, Int)? = nil) {
            let lo = around?.0 ?? fixed, hi = around?.1 ?? p.count
            guard hi - lo > 1 else { return }
            var better = true, rounds = 0
            while better, rounds < 40, Date.now < until {
                better = false; rounds += 1
                for i in lo..<(hi - 1) {                         // turn a stretch round
                    let before = i > 0 ? p[i - 1] : -1
                    for j in (i + 1)..<hi {
                        let after = j + 1 < p.count ? p[j + 1] : -1
                        if at(before, p[j]) + at(p[i], after) < at(before, p[i]) + at(p[j], after) - 0.01 { p[i...j].reverse(); better = true }
                    }
                }
                for size in 1...3 where hi - lo > size + 1 {     // move one, two or three stops somewhere else
                    var i = lo
                    while i + size <= hi {
                        let a = i > 0 ? p[i - 1] : -1, b = i + size < p.count ? p[i + size] : -1, f = p[i], l = p[i + size - 1]
                        let out = at(a, f) + at(l, b) - (a < 0 || b < 0 ? 0 : at(a, b))
                        var gain: Float = 0.01, to = -1, flip = false
                        for k in lo...hi where k < i || k > i + size {          // before what is now p[k]
                            let x = k > 0 ? p[k - 1] : -1, y = k < p.count ? p[k] : -1
                            let gap = x < 0 || y < 0 ? 0 : at(x, y)
                            let one = out - (at(x, f) + at(l, y) - gap), two = out - (at(x, l) + at(f, y) - gap)
                            if one > gain { gain = one; to = k; flip = false }
                            if two > gain { gain = two; to = k; flip = true }
                        }
                        if to >= 0 {
                            var s = Array(p[i..<(i + size)]); if flip { s.reverse() }
                            p.removeSubrange(i..<(i + size)); p.insert(contentsOf: s, at: to > i ? to - size : to)
                            better = true
                        }
                        i += 1
                    }
                }
            }
        }
    }
}

extension Trip {
    static func straight(_ a: Spot, _ b: Spot, by: Travel, speed: Double) -> Trip {
        let m = hypot(a.p.x - b.p.x, a.p.y - b.p.y)
        return Trip(from: a, to: b, path: [a.p, b.p], metres: m, seconds: m / speed, before: 0, after: 0, kinds: [0, 0, 0, 0], via: [], by: by)
    }
}

extension Roads {
    /// Seconds between every pair of these. All the cores have a go.
    func matrix(_ p: [CGPoint], pace: Double) -> [Float] {
        let n = p.count
        var out = [Float](repeating: 0, count: n * n)
        out.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            let near = p.map { nearest($0) }
            DispatchQueue.concurrentPerform(iterations: n) { i in
                guard near[i].0 >= 0 else { for j in 0..<n { b[i * n + j] = .greatestFiniteMagnitude / 4096 }; return }
                let time = spread(near[i].0).time
                for j in 0..<n where j != i {
                    let gap = Float(near[i].1 + near[j].1) / 6, by = near[j].0 >= 0 && time[near[j].0].isFinite ? (time[near[j].0] + gap) * Float(pace) : 1e6
                    b[i * n + j] = min(by, Float(hypot(p[i].x - p[j].x, p[i].y - p[j].y)) / 6)       // or just walk it
                }
            }
        }
        for i in 0..<n { for j in 0..<i { let m = min(out[i * n + j], out[j * n + i]); out[i * n + j] = m; out[j * n + i] = m } }
        return out
    }
    func leg(from a: Spot, to b: Spot, pace: Double, by: Travel) -> Trip {
        let walk = Trip.straight(a, b, by: by, speed: 6)
        guard let t = trip(from: a, to: b, pace: pace, by: by), t.seconds < walk.seconds else { return walk }
        return t
    }
}

/// Where the numbers of a route's stops go, so that no two of them lie over each other.
enum StopNumbers {
    /// For every stop, how far its number's middle is from the stop, or nil when there's no room for it at this zoom. The first stops choose first.
    /// `at` is where they are on screen, `side` how big a number is and `pin` how big a stop's own pin; a stop with no pin (`bare`) has its number right on it.
    static func offsets(_ at: [CGPoint], side: CGFloat, pin: CGFloat, bare: Set<Int> = []) -> [CGSize?] {
        let near = (pin + side) / 3        // over the corner of the pin
        let ring = [-45.0, 0, -90, 45, -135, 90, 180, 135].map { CGPoint(x: cos($0 * .pi / 180), y: sin($0 * .pi / 180)) }        // top right first
        let round = [near, near + side * 0.8, near + side * 1.6].flatMap { r in ring.map { CGSize(width: $0.x * r, height: $0.y * r) } }
        var taken: [CGPoint] = []
        return at.enumerated().map { i, p in
            func middle(_ o: CGSize) -> CGPoint { CGPoint(x: p.x + o.width, y: p.y + o.height) }
            func far(_ q: CGPoint, _ all: [CGPoint], _ d: CGFloat) -> Bool { all.allSatisfy { hypot($0.x - q.x, $0.y - q.y) >= d } }
            let free = ((bare.contains(i) ? [.zero] : []) + round).filter { far(middle($0), taken, side) }
            let others = at.enumerated().filter { $0.offset != i && !bare.contains($0.offset) }.map(\.element)
            guard let o = free.first(where: { far(middle($0), others, (pin + side) / 2 - 2) }) ?? free.first else { return nil }
            taken.append(middle(o))
            return o
        }
    }
}
