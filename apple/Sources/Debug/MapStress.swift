import Foundation
import QuartzCore
#if os(macOS)
import AppKit
typealias StressHost = NSView
#else
import UIKit
typealias StressHost = UIView
#endif

/// Counters the map bumps while `-stress 1` is on.
enum MapStats {
    static let on = UserDefaults.standard.bool(forKey: "stress")
    static let allPins = UserDefaults.standard.bool(forKey: "stressPins")     // every place on the map at once
    private static let lock = NSLock()
    private static var loads: [String: Int] = [:]
    private static var ms = 0.0
    static func tile(_ key: String, _ seconds: Double) {
        guard on else { return }
        lock.lock(); loads[key, default: 0] += 1; ms += seconds * 1000; lock.unlock()
    }
    static var report: String {
        lock.lock(); defer { lock.unlock() }
        let n = loads.values.reduce(0, +)
        return "tile loads \(n), distinct \(loads.count), repeats \(n - loads.count), tile CPU \(Int(ms)) ms"
    }
}

/// Launch with `-stress 1`: drives the map through a fixed pan/zoom path every frame, prints frame timing, then quits.
@MainActor
final class MapStress: NSObject {
    static var running: MapStress?
    /// (centre x, centre y, game units per point)
    private let set: (Double, Double, Double) -> Void
    private var start = 0.0, last = 0.0
    private var deltas: [Double] = []
    private var lateAt: [String] = []
    private var work: [Double] = []
    private var link: CADisplayLink?
    private let seconds = max(15, UserDefaults.standard.double(forKey: "stressSeconds"))
    var extra: () -> String = { "" }

    init(host: StressHost, set: @escaping (Double, Double, Double) -> Void) {
        self.set = set
        super.init()
        MapStress.running = self
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [self] in
            #if os(macOS)
            link = host.displayLink(target: self, selector: #selector(tick(_:)))
            #else
            link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link?.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)
            #endif
            link?.add(to: .main, forMode: .common)
        }
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        if start == 0 { start = now; last = now; return }
        deltas.append(now - last)
        if now - last > 0.013 { lateAt.append(String(format: "%.1f:%.0f", now - start, (now - last) * 1000)) }
        last = now
        let t = now - start
        if t > seconds { finish(); return }
        // a 15 s lap, three times: zoom in, sweep across, zoom out, quick zoom wobble
        let lap = t.truncatingRemainder(dividingBy: 15)
        func ease(_ a: Double, _ b: Double, _ p: Double) -> Double { let q = min(1, max(0, p)); return a + (b - a) * q * q * (3 - 2 * q) }
        let wide = 20.0, close = 1.2
        var z = wide, x = -3200.0, y = 300.0
        let zoom = { (p: Double) in exp(ease(log(wide), log(close), p)) }
        switch lap {
        case ..<3: z = zoom(lap / 3); x = ease(-3200, -1500, lap / 3); y = ease(300, -3500, lap / 3)
        case ..<8: let p = (lap - 3) / 5; z = close; x = ease(-1500, 2600, p); y = ease(-3500, 3500, p)
        case ..<10: z = close * (1 + 1.5 * (0.5 - 0.5 * cos((lap - 8) * .pi * 2))); x = 2600; y = 3500
        default: let p = (lap - 10) / 4; z = zoom(1 - p); x = ease(2600, -3200, p); y = ease(3500, 300, p)
        }
        let c = CACurrentMediaTime()
        set(x, y, z)
        work.append(CACurrentMediaTime() - c)
    }

    private func finish() {
        link?.invalidate()
        let s = deltas.sorted(), w = work.sorted()
        func pc(_ a: [Double], _ p: Double) -> Double { a.isEmpty ? 0 : a[min(a.count - 1, Int(Double(a.count) * p))] * 1000 }
        let frame = s.isEmpty ? 0 : s[s.count / 2]
        let late = deltas.filter { $0 > frame * 1.5 }.count
        print(String(format: "STRESS frames %d, %.0f fps median, p99 %.1f ms, worst %.1f ms, late %d (%.1f%%), map work p50 %.2f p99 %.2f ms",
                     deltas.count, 1 / max(frame, 0.001), pc(s, 0.99), pc(s, 1), late, 100 * Double(late) / Double(max(deltas.count, 1)), pc(w, 0.5), pc(w, 0.99)))
        print("STRESS " + MapStats.report + " " + extra())
        if lateAt.count < 80 { print("STRESS late at (s:ms) " + lateAt.joined(separator: " ")) }
        fflush(stdout)
        exit(0)
    }
}
