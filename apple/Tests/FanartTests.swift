import XCTest
import AVFoundation
import CoreGraphics
import ImageIO

/// Coloured blocks in the place of the six postcards' lettering, as big as the web app expects it (`CARDS` in web/app.js), so the code for it is tested without the real one.
enum SampleLettering {
    static let art: Fanart = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lettering-\(UUID().uuidString)"), t = dir.appendingPathComponent("titles")
        try! FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        for (id, h) in ["vicecity": 82.7, "leonidakeys": 70.5, "grassrivers": 32, "portgellhorn": 64.9, "ambrosia": 45.7, "mountkalaganationalpark": 70.6] as [String: CGFloat] {
            // the rim is added on every side, so the letters themselves are that much smaller
            let w = Region.all.first { $0.id == id }!.width, letters = w / (1 + 2 * Fanart.rim), high = h - 2 * Fanart.rim * letters
            let c = CGContext(data: nil, width: Int(letters * 4), height: Int(high * 4), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(CGColor(srgbRed: 1, green: 0.4, blue: 0.7, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
            let to = CGImageDestinationCreateWithURL(t.appendingPathComponent("title-\(id).webp") as CFURL, "public.png" as CFString, 1, nil)!       // read by what is in it, not by its name
            CGImageDestinationAddImage(to, c.makeImage()!, nil); precondition(CGImageDestinationFinalize(to))
        }
        let art = Fanart(root: dir)
        for r in Region.all { precondition(art.lettering(r.title, px: AreaTitles.Title.sharp) != nil) }
        try? FileManager.default.removeItem(at: dir)
        return art
    }()
}

/// Rockstar's art in `fanart/`: what the app does with it, and that it does without.
final class FanartTests: XCTestCase {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let none = Fanart(root: nil), real = Fanart(root: repo.appendingPathComponent("fanart"))
    private static let open = try! JSONDecoder().decode(OpenFile.self, from: Data(contentsOf: repo.appendingPathComponent("data/locations.json")))
    private static let overlay = MapOverlay.load(vector: repo.appendingPathComponent("data/vector.json"), roads: repo.appendingPathComponent("data/roads.json"))!
    private static let pins = (Outline.read(repo.appendingPathComponent("web/pins.json")) as PinArt?)!
    private static let places = AtlasData(open: open).items.filter { $0.kind == .location }
    private static func names() -> [MapLabel] { MapLabel.all(overlay.names + Region.areas(), open.sections, open.landmarks) }
    private static func plan(_ art: Fanart) -> LabelPlan { LabelPlan(names(), titles: AreaTitles(art)) }
    private func art() throws -> Fanart { if Self.real.isEmpty { throw XCTSkip("no fanart folder") }; return Self.real }
    private static let steps = LabelPlan.step(MapCamera.farthest)...LabelPlan.step(MapCamera.closest)
    private static let screens = [CGSize(width: 393, height: 852), CGSize(width: 820, height: 1180), CGSize(width: 1180, height: 820), CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900)]

    // MARK: without it

    /// No folder, an empty one, or one with the list but none of the pictures: plain names, our own pins, no stickers and no Cal.
    @MainActor func testWithoutTheFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fanart-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("pins"), withIntermediateDirectories: true)
        try Data(#"{"g:vehicle-spawn-001": "abc"}"#.utf8).write(to: dir.appendingPathComponent("pics.json"))
        for art in [Self.none, Fanart(root: dir), Fanart(root: dir.appendingPathComponent("nowhere"))] {
            XCTAssertTrue(art.isEmpty); XCTAssertFalse(art.hasArt); XCTAssertNil(art.sticker("g:vehicle-spawn-001")); XCTAssertNil(art.ride)
            XCTAssertNil(art.picture("art/cal", px: 100)); XCTAssertNil(art.size("art/cal"))
            XCTAssertNil(AreaTitles(art))
            XCTAssertTrue(Stickers.room(Self.places, art: art).isEmpty)
            let cal = Cal(art: art); cal.on = true
            XCTAssertFalse(cal.here); XCTAssertNil(cal.aside(for: "where are the gun shops", chance: 1)); cal.say(.done); XCTAssertNil(cal.line)
            XCTAssertNotNil(Self.pins.image("bank", side: 78, art: art))
        }
        let c = MapCamera.fitting(GameWorld.island, in: Self.screens[0], top: 60, left: 0, bottom: 420, right: 0)
        let areas = Self.plan(Self.none).placed(LabelPlan.step(c.units)).filter { $0.label.kind == .region }
        XCTAssertEqual(areas.filter { !$0.label.extra }.count, 10); XCTAssertTrue(areas.allSatisfy { $0.title == nil && !$0.lines.isEmpty })
    }

    // MARK: titles

    func testPostcardTitles() throws {
        let t = try XCTUnwrap(AreaTitles(SampleLettering.art))
        XCTAssertEqual(t.titles.map(\.name), Region.all.map(\.name))
        for x in t.titles {
            let i = try XCTUnwrap(x.image(t.art))
            XCTAssertEqual(CGFloat(i.width) / CGFloat(i.height), x.bounds.width / x.bounds.height, accuracy: 0.03, "\(x.name) is stretched")
        }
        // none touches another, at any zoom they're shown at
        let at = (Self.overlay.names + Region.areas()).filter { t.title($0.text) != nil }
        XCTAssertEqual(at.count, 6)
        for z in stride(from: LabelPlan.zoom(MapCamera.farthest), through: 10.7, by: 0.05) {
            let u = 64 / pow(2, z - 8), r = at.map { l in t.title(l.text)!.frame(t.size(z)).offsetBy(dx: l.at.x / u, dy: l.at.y / u) }
            for i in r.indices { for j in 0..<i { XCTAssertFalse(r[i].intersects(r[j]), "\(at[i].text) and \(at[j].text) at \(z)") } }
        }
    }

    /// With the lettering or the plain names, as a filter makes it: no name twice at one zoom, none touching another, the ten areas always there, and the seas still named.
    func testNoNameTwiceAndNoneTouching() {
        let plan = Self.plan(SampleLettering.art)
        for lettered in [true, false] {
            plan.lettered = lettered
            for step in Self.steps {
                let units = 64 / pow(2, CGFloat(step) / LabelPlan.steps - 8), on = plan.placed(step)
                let named = on.filter { [.region, .district, .sea, .sight, .water, .hill].contains($0.label.kind) }.map { ($0.title?.name ?? $0.label.text).lowercased() }
                let areas = Set(on.filter { $0.label.kind == .region || $0.label.kind == .district }.map { $0.label.text.lowercased() })
                XCTAssertTrue(areas.allSatisfy { a in named.filter { $0 == a }.count == 1 }, "twice at step \(step)")
                if !lettered { XCTAssertTrue(on.allSatisfy { $0.title == nil }) }
                let boxes = on.map { ($0.label.text, $0.box.offsetBy(dx: $0.label.at.x / units, dy: $0.label.at.y / units)) }.sorted { $0.1.minX < $1.1.minX }
                for (i, a) in boxes.enumerated() { for b in boxes[(i + 1)...] { if b.1.minX > a.1.maxX { break }; XCTAssertFalse(a.1.intersects(b.1), "\(a.0) and \(b.0) at step \(step), lettered \(lettered)") } }
            }
            for s in Self.screens {
                let c = MapCamera.fitting(GameWorld.island, in: s, top: 20, left: 0, bottom: 20, right: 0), on = plan.placed(LabelPlan.step(c.units))
                let areas = on.filter { $0.label.kind == .region }
                XCTAssertEqual(areas.filter { !$0.label.extra }.count, 10, "\(s)"); if lettered { XCTAssertEqual(areas.count, 13, "\(s)") }
                if s.width > 500 { XCTAssertEqual(on.filter { $0.label.kind == .sea }.count, 3, "seas on \(s), lettered \(lettered)") }
            }
        }
    }

    /// Every place at once: the numbers still find room beside the lettering.
    func testGroupsKeepClearOfPostcardTitles() throws {
        let plan = Self.plan(SampleLettering.art), t = try XCTUnwrap(AreaTitles(SampleLettering.art))
        for level in 7...13 {
            let far = MapPin.far(level), pins = MapPin.groups(Self.places, level, names: plan.areaBoxes(level))
            XCTAssertEqual(pins.reduce(0) { $0 + $1.items.count }, Self.places.count)
            for u in [far, far / 1.4] {
                let boxes = plan.areas.compactMap { a in t.title(a.1.text)?.frame(t.size(LabelPlan.zoom(u))).offsetBy(dx: a.1.at.x / u, dy: a.1.at.y / u) }
                for g in pins where g.item == nil {
                    let c = CGPoint(x: g.at.x / u, y: g.at.y / u)
                    XCTAssertFalse(boxes.contains { hypot(max($0.minX - c.x, 0, c.x - $0.maxX), max($0.minY - c.y, 0, c.y - $0.maxY)) < g.radius }, "\(g.items.count) under a title at level \(level)")
                }
            }
        }
    }

    /// With a filter on, the plain names make way for the numbers, and the numbers still keep off each other.
    func testNumbersKeepOffEachOther() throws {
        let cars = Self.places.filter { $0.cat == "vehicle" }, plan = Self.plan(SampleLettering.art)
        for lettered in [true, false] {
            plan.lettered = lettered
            for level in 7...13 {
                let u = MapPin.far(level), g = MapPin.groups(cars, level, names: plan.areaBoxes(level)).filter { $0.item == nil }
                XCTAssertGreaterThan(g.count, 5)
                for (i, a) in g.enumerated() { for b in g[..<i] { XCTAssertGreaterThanOrEqual(hypot(a.at.x - b.at.x, a.at.y - b.at.y) / u, a.radius + b.radius - 0.01, "\(a.items.count) and \(b.items.count) at level \(level), lettered \(lettered)") } }
            }
        }
    }

    // MARK: pins and stickers

    func testTheGamesIcons() throws {
        let art = try art()
        func dots(_ k: String, _ a: Fanart) throws -> Data { try XCTUnwrap(Self.pins.image(k, side: 78, art: a)?.dataProvider?.data) as Data }
        let with = Self.open.categories.map(\.slug).filter { art.icon($0) != nil }
        XCTAssertGreaterThan(with.count, 30)
        for k in with { XCTAssertNotEqual(try dots(k, art), try dots(k, Self.none), k) }
        XCTAssertEqual(try dots("hunting", art), try dots("hunting", Self.none), "no icon, so the drawn pin")
        XCTAssertNotEqual(try dots("doubloon", art), try dots("treasure", art), "the same icon, but told apart")
        XCTAssertNotEqual(try dots("magazine", art), try dots("bookswap", art))
    }

    /// The cars' stickers never lie over each other, at any zoom, and nearly all of them get to show theirs.
    func testStickersKeepClearOfEachOther() throws {
        let art = try art(), room = Stickers.room(Self.places, art: art), cars = Self.places.filter { $0.cat == "vehicle" && art.sticker($0.ref) != nil }
        XCTAssertGreaterThan(cars.count, 350); XCTAssertGreaterThan(Double(room.count) / Double(cars.count), 0.9)
        for u: CGFloat in [1.85, 1.4, 1, 0.7, 0.45] {
            let on = cars.filter { u < room[$0.ref] ?? 0 }
            if u > 0.71 { for a in on { for b in Self.places where b.cat == "vehicle" && b.ref != a.ref { XCTAssertFalse(abs(a.x - b.x) / u < Stickers.width / 2 && abs(a.y - b.y) / u < Stickers.width / 3, "the pin of \(b.name) on \(a.name) at \(u)") } } }
            for (i, a) in on.enumerated() { for b in on[..<i] {
                XCTAssertFalse(abs(a.x - b.x) / u < Stickers.width - 0.01 && abs(a.y - b.y) / u < Stickers.width * 2 / 3 - 0.01, "\(a.name) and \(b.name) at \(u)")
            } }
        }
    }

    func testEveryPictureIsThere() throws {
        let art = try art(), refs = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: Self.repo.appendingPathComponent("fanart/pics.json")))
        XCTAssertEqual(refs.keys.filter { art.sticker($0) == nil }, [])
        for f in Region.all.flatMap({ [$0.title, $0.postcard] }) + ["art/cal", "art/calhead", "art/couple", "art/palms1", "art/palms2"] { XCTAssertNotNil(art.size(f), f) }
        for f in Set(refs.values).prefix(40) {
            let i = try XCTUnwrap(art.picture("pins/" + f, px: Stickers.pixels), f), s = Stickers.size(i, 70)
            XCTAssertLessThanOrEqual(max(i.width, i.height), Stickers.pixels); XCTAssertLessThanOrEqual(s.width, 70.01); XCTAssertLessThanOrEqual(s.height, 47)
        }
        XCTAssertNotNil(art.ride)
    }

    // MARK: Cal

    /// Cal's jokes stand under an answer, never in it: for one in four of the questions the app is tested with.
    @MainActor func testCalNeverGetsIntoAnAnswer() async throws {
        struct Q: Decodable { let q: String }
        let bundle = Bundle(for: Self.self), art = try art()
        let q = try XCTUnwrap(QuickAnswers.load(bundle)), qs = try JSONDecoder().decode([Q].self, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: "questions", withExtension: "json")))).map(\.q)
        let was = UserDefaults.standard.object(forKey: "cal"); defer { UserDefaults.standard.set(was, forKey: "cal") }
        let cal = Cal(art: art); cal.on = true; cal.aloud = false
        let his = Set(Cal.all)
        XCTAssertEqual(his.count, Cal.all.count, "he repeats himself")
        for (n, x) in qs.enumerated() where n % 4 == 0 {
            let a = q.answer(x, .init()).text
            var m = ChatMessage(role: .assistant, text: a); m.joke(cal, to: x, chance: 1)
            XCTAssertEqual(m.text, a); XCTAssertTrue(his.contains(try XCTUnwrap(m.aside, x)), x)
            XCTAssertFalse(his.contains { a.contains($0) }, x); XCTAssertFalse(a.contains("Cal "), x)
        }
        // not under a question, an answer still coming in, or one where something went wrong; and not at all when he's off
        for m in [ChatMessage(role: .user, text: "hi"), ChatMessage(role: .assistant, text: "a", streaming: true), ChatMessage(role: .assistant, text: "a", note: "Claude couldn’t answer"), ChatMessage(role: .assistant, text: "")] {
            var m = m; m.joke(cal, to: "hi", chance: 1); XCTAssertNil(m.aside)
        }
        XCTAssertLessThan((0..<600).filter { _ in cal.aside(for: "x") != nil }.count, 300, "now and then, not every time")
        cal.say(.complete); XCTAssertNotNil(cal.line)
        cal.hush(); cal.say(.done, after: 0.05); XCTAssertNil(cal.line, "waits for the banner"); cal.hush()
        try await Task.sleep(for: .seconds(0.2)); XCTAssertNil(cal.line, "hushed while he waited")
        cal.say(.done, after: 0.05); try await Task.sleep(for: .seconds(0.4)); XCTAssertNotNil(cal.line)
        cal.on = false; XCTAssertNil(cal.line); XCTAssertNil(cal.aside(for: "gun", chance: 1)); cal.say(.done); XCTAssertNil(cal.line)
    }

    /// "start" isn't about the police, nor a barber about a bar.
    @MainActor func testJokesSuitTheQuestion() throws {
        let was = UserDefaults.standard.object(forKey: "cal"); defer { UserDefaults.standard.set(was, forKey: "cal") }
        let cal = Cal(art: try art()); cal.on = true
        func said(_ q: String) -> String { Set((0..<12).compactMap { _ in cal.aside(for: q, chance: 1) }).joined() }
        XCTAssertFalse(said("where do I start").contains("arrest")); XCTAssertTrue(said("how do I lose a wanted star").contains("arrest"))
        XCTAssertFalse(said("nearest barber").contains("six-pack")); XCTAssertTrue(said("nearest bar").contains("six-pack"))
    }

    /// His lines, written to a file instead of played: every one has sound in it. And he stops when he's switched off, even before he has begun.
    @MainActor func testHisVoice() async throws {
        let was = ["cal", "calAloud"].map { ($0, UserDefaults.standard.object(forKey: $0)) }; defer { for (k, v) in was { UserDefaults.standard.set(v, forKey: k) } }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("cal-\(UUID().uuidString).caf"); defer { try? FileManager.default.removeItem(at: file) }
        let lines = Cal.all.sorted { $0.count > $1.count }
        for s in [lines[0], lines[lines.count / 2], lines[lines.count - 1]] {
            let rest = try await Self.write(CalVoice.line(s), to: file)
            let sound = try AVAudioFile(forReading: file), b = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: AVAudioFrameCount(sound.length)))
            try sound.read(into: b)
            let loud = (0..<Int(b.frameLength)).reduce(Float(0)) { max($0, abs(b.floatChannelData![0][$1])) }, secs = Double(sound.length) / sound.fileFormat.sampleRate
            XCTAssertTrue(rest, s); XCTAssertGreaterThan(loud, 0.05, "silence: \(s)"); XCTAssertGreaterThan(secs, Double(s.count) * 0.03, s)
        }

        let cal = Cal(art: try art()); cal.aloud = false; cal.on = true; cal.voice.volume = 0
        func talks(within s: Double) async throws -> Bool { for _ in 0..<Int(s * 50) { if cal.voice.talking { return true }; try await Task.sleep(for: .milliseconds(20)) }; return false }
        cal.say(.complete); let quiet = try await talks(within: 0.3); XCTAssertFalse(quiet, "only when he's asked to talk")
        cal.aloud = true
        guard try await talks(within: 4) else { throw XCTSkip("no sound on this machine") }
        cal.on = false; try await Task.sleep(for: .seconds(0.3)); var still = try await talks(within: 0.7); XCTAssertFalse(still, "switched off")
        cal.speak(lines[0]); still = try await talks(within: 0.5); XCTAssertFalse(still, "off already")
        cal.on = true; cal.speak(lines[0]); cal.on = false; try await Task.sleep(for: .seconds(0.3)); still = try await talks(within: 1); XCTAssertFalse(still, "switched off before he began")
        cal.on = true; cal.speak(lines[0]); cal.aloud = false; try await Task.sleep(for: .seconds(0.3)); still = try await talks(within: 1); XCTAssertFalse(still, "told not to talk")
        // tapped again and again he only says the last one
        cal.aloud = true; for s in lines.prefix(5) { cal.speak(s) }; cal.speak("Hey."); let began = Date.now
        while Date.now.timeIntervalSince(began) < 6, try await talks(within: 0.6) { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertLessThan(Date.now.timeIntervalSince(began), 5, "reads them all out")
    }
    /// Whether all of it was written.
    @MainActor private static func write(_ u: AVSpeechUtterance, to file: URL) async throws -> Bool {
        try? FileManager.default.removeItem(at: file)
        final class Ear: NSObject, AVSpeechSynthesizerDelegate {
            let ended = XCTestExpectation(description: "spoken")
            func speechSynthesizer(_ m: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { ended.fulfill() }
        }
        let mouth = AVSpeechSynthesizer(), ear = Ear(); ear.ended.assertForOverFulfill = false; mouth.delegate = ear
        nonisolated(unsafe) var out: AVAudioFile?
        mouth.write(u) { b in
            guard let b = b as? AVAudioPCMBuffer, b.frameLength > 0 else { return }
            if out == nil { out = try? AVAudioFile(forWriting: file, settings: b.format.settings, commonFormat: b.format.commonFormat, interleaved: b.format.isInterleaved) }
            try? out?.write(from: b)
        }
        let all = await XCTWaiter().fulfillment(of: [ear.ended], timeout: 20) == .completed
        out = nil       // closes the file
        return all
    }

    /// What a language model is told has nothing of Cal in it either.
    func testNoCalInThePrompts() throws {
        for f in ["Backends", "ChatBackend", "Engine", "Tools", "QuickAnswers", "MLXBackend", "Intents"] {
            let s = try String(contentsOf: Self.repo.appendingPathComponent("apple/Sources/Chat/\(f).swift"), encoding: .utf8)
            XCTAssertNil(s.range(of: #"\bCal\b"#, options: .regularExpression), f)
        }
    }
}
