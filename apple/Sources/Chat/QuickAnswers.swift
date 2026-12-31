import Foundation
import JavaScriptCore

/// Quick answers: rules, no language model, so they're instant, offline, and the default. The rules are web/answers.js, the same file the web app
/// uses, so both apps understand and say the same things; the system's own JavaScript engine runs it. This side tells it what the data can't:
/// where you are, what you've found, how far through the 100% list you are, and how long a drive takes.
final class QuickAnswers: @unchecked Sendable {        // one question at a time, from the main actor
    /// What the app knows when a question is asked.
    struct Now {
        var me: CGPoint?, selected: String?          // your pin, and the ref of the place you tapped
        var found: Set<String> = []
        var percent = 0.0, done = 0, values: [String: Int] = [:]      // the 100% list: how far, lines done, and your number on each line
        var roads: Roads?, pace = 1.0
    }
    struct End { let name: String, ref: String?, p: CGPoint; var reach: Double? }      // `reach`: how far its middle reaches, for a district
    struct Answer {
        var text = ""
        var way: String?              // the rule that understood it; nil when none did, or for two questions in one
        var title = "", refs: [String] = [], highlight: [String] = [], draws = false
        var drive: (from: End, to: End)?
        var calls: [End] = []         // a drive with stops: every place in order, the first and last too
        var me: End?                  // "I'm in Hamlet"
        var asks = false              // it asked where you are
        var stops = false             // the places are the stops of a route, in order
        var line: [CGPoint] = []      // the way along the roads, when it isn't a drive of its own
        /// Worked out from the data, so a language model has nothing to add.
        var sure: Bool { way.map(Self.worked.contains) ?? false }
        private static let worked: Set = ["here", "missable", "progress", "totals", "most", "trip", "near", "follow", "kinds", "stops", "tour", "sides", "along", "nth", "both", "extreme", "compass", "reach", "span", "every", "size",
                                          "codes", "need", "counts", "standing", "perset", "beside", "sets", "islands", "airport", "length", "mission", "chapter", "begins"]
    }

    private let js: JSContext
    private var now = Now()

    static func load(_ bundle: Bundle = .main) -> QuickAnswers? {
        func read(_ n: String, _ e: String = "json") -> String? { bundle.url(forResource: n, withExtension: e).flatMap { try? String(contentsOf: $0, encoding: .utf8) } }
        guard let rules = read("answers", "js"), let places = read("locations") else { return nil }
        return QuickAnswers(rules: rules, places: places, works: read("roadworks"), missables: read("missables"), checklist: read("checklist"))
    }

    init?(rules: String, places: String, works: String?, missables: String?, checklist: String?) {
        #if targetEnvironment(simulator)
        LowMemory.lend(); defer { LowMemory.keep() }
        #endif
        guard let c = JSContext() else { return nil }
        js = c
        c.evaluateScript(rules.replacingOccurrences(of: #"\bexport (?=(?:async|function|const|let|class)\b)"#, with: "", options: .regularExpression))       // a plain script: this engine has no modules. Only the keyword: “export car” is also something people ask for
        c.setObject([places, works ?? "null", missables ?? "null", checklist ?? "null"], forKeyedSubscript: "FILES" as NSString)
        let trip: @convention(block) ([Double], [Double]) -> [String: Any]? = { [unowned self] a, b in       // x, y and, for an area, its reach
            func spot(_ v: [Double]) -> Spot { var s = Spot("", CGPoint(x: v[0], y: v[1])); s.reach = v.count > 2 ? v[2] : nil; return s }
            return now.roads?.trip(from: spot(a), to: spot(b), pace: now.pace).map { ["m": $0.metres, "s": $0.seconds, "off": $0.before, "gap": $0.after, "via": $0.via, "path": $0.path.map { [Double($0.x), Double($0.y)] }] }
        }
        let signs: @convention(block) () -> [[String: Any]] = { [unowned self] in now.roads?.shields.map { ["ref": $0.ref, "x": $0.x, "y": $0.y] } ?? [] }
        let times: @convention(block) (Double, Double, [Double], [Double]) -> [Double] = { [unowned self] x, y, xs, ys in
            now.roads?.times(from: CGPoint(x: x, y: y), to: zip(xs, ys).map { CGPoint(x: $0, y: $1) }, pace: now.pace) ?? []
        }
        c.setObject(trip, forKeyedSubscript: "driveTo" as NSString)
        c.setObject(times, forKeyedSubscript: "driveTimes" as NSString)
        c.setObject(signs, forKeyedSubscript: "roadSigns" as NSString)
        c.evaluateScript("""
        var NOW = {values: {}}, OUT = null; const spot3 = p => p.r == null ? [p.x, p.y] : [p.x, p.y, p.r];
        { const [places, works, missables, checklist] = FILES.map(f => JSON.parse(f)); FILES = null;
          load({places, works, missables, checklist}, {lineValue: l => NOW.values[l.id] || 0, counts: slug => NOW.counts.includes(slug),
            official: () => ({percent: NOW.percent, done: NOW.done, lines: CK.lines.map(l => ({...l, value: NOW.values[l.id] || 0}))}),
            roads: () => !NOW.roads ? null : {get signs() { return roadSigns(); }, trip: (a, c) => driveTo(spot3(a), spot3(c)), times: (p, all) => driveTimes(p.x, p.y, all.map(q => q.x), all.map(q => q.y))}}); }
        function ask(q, now) {
          NOW = now; OUT = null; HOST.FOUND = new Set(now.found);
          if (!now.me) mem.me = null; else if (!mem.me || crow(mem.me, now.me) > 1) mem.me = {name: "your pin", ...now.me};
          if (now.selected) mem.place = LOC.get(now.selected) || mem.place;
          const me = mem.me, end = p => p && {name: p.name, ref: p.ref, x: p.x, y: p.y, r: p.r};
          quick(q).then(r => OUT = {t: r.t, way: r.way, draws: !!r.d, title: r.d?.title, refs: r.d?.refs, highlight: r.d?.highlight, stops: !!r.d?.stops, path: r.d?.path, from: end(r.d?.trip?.from), to: end(r.d?.trip?.to), calls: r.d?.trip?.at?.map(end), me: mem.me === me ? null : end(mem.me), asks: !!mem.ask}, e => OUT = {t: "", error: String(e)});
        }
        """)
        guard c.exception == nil, c.evaluateScript("!!D")?.toBool() == true else { return nil }
        _ = answer("nearest hospital to hamlet", Now())          // reads the names once, so your first question is quick
        c.evaluateScript("Object.assign(mem, {cats: [], areas: [], list: [], place: null})")
    }

    func answer(_ question: String, _ now: Now) -> Answer {
        #if targetEnvironment(simulator)
        LowMemory.lend(); defer { LowMemory.keep() }
        #endif
        self.now = now
        var n: [String: Any] = ["found": Array(now.found), "percent": now.percent, "done": now.done, "values": now.values, "roads": now.roads != nil, "counts": Self.counted(js)]
        if let m = now.me { n["me"] = ["x": m.x, "y": m.y] }
        n["selected"] = now.selected
        js.exception = nil
        js.objectForKeyedSubscript("ask")?.call(withArguments: [question, n])
        guard let o = js.objectForKeyedSubscript("OUT"), o.isObject else { return Answer(text: "Something went wrong with that one. Try asking another way.") }
        func text(_ v: JSValue?, _ k: String) -> String? { v?.objectForKeyedSubscript(k).flatMap { $0.isString ? $0.toString() : nil } }
        func list(_ k: String) -> [String] { o.objectForKeyedSubscript(k).flatMap { $0.isArray ? $0.toArray() as? [String] : nil } ?? [] }
        func place(_ e: JSValue?) -> End? {
            guard let e, e.isObject, let name = text(e, "name") else { return nil }
            func number(_ k: String) -> Double? { e.objectForKeyedSubscript(k).flatMap { $0.isNumber ? $0.toDouble() : nil } }
            return End(name: name, ref: text(e, "ref"), p: CGPoint(x: number("x") ?? 0, y: number("y") ?? 0), reach: number("r"))
        }
        func end(_ k: String) -> End? { place(o.objectForKeyedSubscript(k)) }
        var a = Answer(text: text(o, "t") ?? "", way: text(o, "way"), title: text(o, "title") ?? "", refs: list("refs"), highlight: list("highlight"), draws: o.objectForKeyedSubscript("draws").toBool())
        if a.text.isEmpty { a.text = "Something went wrong with that one. Try asking another way." }
        if let f = end("from"), let t = end("to") { a.drive = (f, t) }
        if let c = o.objectForKeyedSubscript("calls"), c.isArray { a.calls = (0..<Int(c.objectForKeyedSubscript("length").toInt32())).compactMap { place(c.atIndex($0)) } }
        a.stops = o.objectForKeyedSubscript("stops").toBool()
        a.line = (o.objectForKeyedSubscript("path").flatMap { $0.isArray ? $0.toArray() as? [[Double]] : nil } ?? []).filter { $0.count == 2 }.map { CGPoint(x: $0[0], y: $0[1]) }
        a.me = end("me"); a.asks = o.objectForKeyedSubscript("asks").toBool()
        return a
    }

    /// The kind of place these words stand for: "guns" are the gun shops, "petrol" the gas stations.
    func kind(of words: String) -> String? {
        #if targetEnvironment(simulator)
        LowMemory.lend(); defer { LowMemory.keep() }
        #endif
        js.setObject(words, forKeyedSubscript: "SAID" as NSString)
        return js.evaluateScript("book().get(keyOf(SAID))?.cat").flatMap { $0.isString ? $0.toString() : nil }
    }

    /// The kinds of place that count towards 100%.
    private static func counted(_ js: JSContext) -> [String] {
        if let c = js.objectForKeyedSubscript("COUNTED"), c.isArray { return c.toArray() as? [String] ?? [] }
        let all = (js.evaluateScript("[...CAT.keys()]")?.toArray() as? [String] ?? []).filter(Checklist.counts)
        js.setObject(all, forKeyedSubscript: "COUNTED" as NSString)
        return all
    }
}

/// An answer the way it's shown: bold where the rules say so and, as on the web (linkUp in web/app.js), a place's name that shows its pin
/// and an example question that asks itself.
enum AnswerText {
    enum Tap: Equatable { case place(String), ask(String) }

    static func plain(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
    /// `refs`: the places the answer pinned; `name`: what each is called.
    static func linked(_ text: String, refs: [String], name: (String) -> String?) -> AttributedString {
        var out = plain(text), at: [String: [String]] = [:]
        for r in refs { if let n = name(r) { at[n.replacing(#/^"(.*)"$/#) { $0.1 }, default: []].append(r) } }
        for run in out.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true && run.link == nil {
            let n = String(out[run.range].characters)
            guard let r = at[n]?.first else { continue }
            if at[n]!.count > 1 { at[n]!.removeFirst() }          // the same name again is the next place called that
            out[run.range].link = url("place", r)
        }
        let s = String(out.characters)
        for m in example.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            if let q = Range(m.range(at: 1), in: s), let r = Range<AttributedString.Index>(m.range, in: out) { out[r].link = url("ask", String(s[q])) }
        }
        return out
    }
    static func tap(_ u: URL) -> Tap? {
        guard u.scheme == "atlas", let v = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first?.value else { return nil }
        return switch u.host() { case "place": .place(v); case "ask": .ask(v); default: nil }
    }
    private static let example = try! NSRegularExpression(pattern: "(?<=\\b(?:ask|for|like|or|say) )“([^”]{6,})”", options: .caseInsensitive)
    private static func url(_ what: String, _ v: String) -> URL? {
        var c = URLComponents(); c.scheme = "atlas"; c.host = what; c.queryItems = [URLQueryItem(name: "v", value: v)]
        return c.url
    }
}

#if targetEnvironment(simulator)
/// The simulator's JavaScriptCore is built like the iPhone's: it takes every address to be under 64 GB and drops the bits above that. On a phone
/// that's so. On a Mac there's under 2 GB free down there, the rest of the app soon has it all, and then the engine's memory lands higher up and the
/// app crashes. So this keeps what is free from the start, and lends it out only while the engine runs. Nothing of this is in the app on a device.
enum LowMemory {
    nonisolated(unsafe) private static var held: [(UnsafeMutableRawPointer, Int)] = [], loans = 0
    static func keep() {
        loans -= 1
        guard loans <= 0 else { return }
        loans = 0
        var at: vm_address_t = 0
        while at < 1 << 36 {
            var start = at, size: vm_size_t = 0, info = vm_region_basic_info_data_64_t(), object: mach_port_t = 0
            var n = mach_msg_type_number_t(MemoryLayout<vm_region_basic_info_data_64_t>.size / MemoryLayout<Int32>.size)
            let r = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: Int32.self, capacity: Int(n)) { vm_region_64(mach_task_self_, &start, &size, VM_REGION_BASIC_INFO_64, $0, &n, &object) } }
            let end = r == KERN_SUCCESS ? min(start, 1 << 36) : 1 << 36, free = end > at ? Int(end - at) : 0
            // only asked for, never used, so it costs nothing
            if free >= 1 << 20, let p = mmap(UnsafeMutableRawPointer(bitPattern: at), free, PROT_NONE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0), p != MAP_FAILED {
                if UInt(bitPattern: p) == at { held.append((p, free)) } else { munmap(p, free) }
            }
            if r != KERN_SUCCESS { break }
            at = start + size
        }
    }
    static func lend() {
        loans += 1
        setenv("JSC_useJIT", "0", 1)        // its compiler would take half of it, and apps on a phone have to do without anyway
        for (p, n) in held { munmap(p, n) }
        held = []
    }
}
#endif
