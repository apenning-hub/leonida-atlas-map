import AVFoundation
import Foundation
import Observation

/// Cal Hampton, who looks after the map. Everything he says is written here and is a joke. The answers never pass through here: what he adds stands under one, in a bubble of his own (`ChatMessage.aside`).
@MainActor @Observable
final class Cal {
    var on = UserDefaults.standard.object(forKey: "cal") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "cal"); if !on { hush() } } }
    /// Reads his own lines out loud, with the system's voice.
    var aloud = UserDefaults.standard.bool(forKey: "calAloud") { didSet { UserDefaults.standard.set(aloud, forKey: "calAloud"); if aloud { speak("Radio check. You got Cal.") } else { hush() } } }
    /// He needs his picture: without it nobody would know who's talking.
    var here: Bool { on && art.hasArt }
    /// What he's saying over the map right now.
    private(set) var line: String?
    @ObservationIgnored private var decks: [String: [String]] = [:]
    @ObservationIgnored private(set) lazy var voice = CalVoice()
    @ObservationIgnored private var due: Task<Void, Never>?
    @ObservationIgnored private let art: Fanart
    init(art: Fanart = .shared) { self.art = art }

    enum Moment: String { case hello, done, poke, complete }

    /// He sails by at a big moment: a run finished, or the last of something found. `after`: seconds to wait first, while the banner is up. Hushed by then, he stays away.
    func say(_ m: Moment, after: Double = 0) {
        guard here else { return }
        due?.cancel()
        let s = next(m.rawValue, Self.lines[m] ?? [])
        if after <= 0 { begin(s); return }
        due = Task { try? await Task.sleep(for: .seconds(after)); if !Task.isCancelled, here { begin(s) } }
    }
    private func begin(_ s: String) {
        line = s
        speak(s)
        Task { try? await Task.sleep(for: .seconds(2.6 + Double(s.count) * 0.045)); if line == s { line = nil } }
    }
    func hush() { due?.cancel(); line = nil; voice.hush() }
    func greeting() -> String { next("hello", Self.lines[.hello]!) }
    func theory() -> String { next("poke", Self.lines[.poke]!) }

    /// Shuffled, with no repeats until he's been through the lot.
    private func next(_ key: String, _ all: [String]) -> String {
        if decks[key, default: []].isEmpty { decks[key] = all.shuffled() }
        return decks[key]?.popLast() ?? ""
    }

    /// Something to put under an answer, to suit what was asked. About one answer in three, or it gets old.
    func aside(for question: String, chance: Int = 3) -> String? {
        guard here, Int.random(in: 0..<max(1, chance)) == 0 else { return nil }
        let q = " " + TextUtil.normalise(question) + " "
        for (words, lines) in Self.asides where words.contains(where: q.contains) { return next(words[0], lines) }
        return next("aside", Self.anyAside)
    }

    func speak(_ s: String) { if aloud, here { voice.speak(s) } }

    // MARK: lines

    /// Everything he can say.
    static var all: [String] { lines.values.flatMap { $0 } + asides.flatMap(\.1) + anyAside }

    private static let lines: [Moment: [String]] = [
        .hello: ["Scanner’s on, beer’s cold. What are we looking for?",
                 "Cal’s Charts and Navigation. Cash only, no names.",
                 "I marked up the whole island, man. Took me three weeks and a lot of snacks.",
                 "Coast Guard’s quiet today. Too quiet. Anyway, where to?",
                 "Ask me anything. Except where I was Tuesday."],
        .done: ["That’s a full cooler, my friend. Get back here, I’m grilling.", "Nice run! They’re gonna write songs. Short ones.", "Run’s over. Beer’s open. These facts are related."],
        .poke: ["I’ve been on the scanner since four. They’ve said “copy” eleven times. Eleven, man.",
                "If this map’s so accurate, who drew it? And from how high up?",
                "I called a psychic hotline and they put me on hold. How’d they not know?",
                "My phone said it’d rain, and then it rained. That’s surveillance.",
                "I’d come with you, but I’ve got a fish on and a beer open. Priorities.",
                "Nobody’s ever seen a baby pigeon. Draw your own conclusions.",
                "You ever been followed by the same cloud?",
                "Every flamingo on this island’s standing on one leg. Who told them to?",
                "I’m not paranoid. I’m early."],
        .complete: ["That’s all of them. ALL of them! I’m telling everybody. I’m telling nobody.", "You cleaned it out, man. There’s none left. I checked under the couch."],
    ]
    private static let asides: [([String], [String])] = [
        ([" gun", " ammu", " weapon", " rifle", " pistol", " shotgun"], ["Pay cash. They’ve got a list, man.", "And wear a hat. Two hats.", "I only bring a fishing knife, and look how relaxed I am."]),
        ([" boat", " jet ski", " marina", " dock", " fish", " shark", " dive", " underwater"], ["Now you’re talking my language. Take sunscreen.", "Watch for the Coast Guard. I’ll be listening to them listening to you.", "Bring back something we can grill."]),
        ([" car ", " cars", " vehicle", " bike", " truck", " fast"], ["If it’s got a tracker, we never spoke.", "Boats are better. But sure, wheels, fine.", "Just don’t park it at my sister’s."]),
        ([" police", " cop", " sheriff", " wanted", " star ", " stars "], ["I’ve got the scanner on. Keep your head down.", "They can’t arrest you in a canoe. Look it up."]),
        ([" food", " bar ", " bars ", " beer", " eat ", " eating ", " restaurant", " drink", " liquor"], ["Get me a six-pack while you’re there. I’ll owe you. I already owe you.", "Don’t drink the tap water there. I’ve seen the paperwork."]),
        ([" cloth", " shop", " buy", " store"], ["You want a shirt with flowers on it. Trust me.", "Keep the receipt. Then burn the receipt."]),
        ([" animal", " gator", " alligator", " bird", " wildlife", " hunt"], ["Don’t look it in the eye. Or do. I forget which.", "It’s more scared of you than… no, it isn’t."]),
        ([" jason", " lucia", " safehouse", " house", " home"], ["Door’s open. The door’s always open. I should fix that door.", "I moved the coffee table again. You’ll hate it."]),
        ([" gellhorn", " keys", " key lento", " vice", " hamlet", " ambrosia"], ["Nice spot. Weird lights at night, but nice spot.", "Take the back road. The front road has cameras."]),
    ]
    private static let anyAside = ["You didn’t hear it from me.", "That’s straight off the scanner, man.", "Anyway, that’s what they’ll admit to.", "I’d go early, before the helicopters.", "Trust me. Or don’t. That’s actually smarter.", "Tell nobody. Tell Brian. No, tell nobody.", "I’ve got a whole folder on that, if you want it."]
}

/// His voice: the one built into the system, a little low and in no hurry.
@MainActor
final class CalVoice: NSObject, AVSpeechSynthesizerDelegate {
    var volume: Float = 1
    var talking: Bool { mouth.isSpeaking }
    /// What he should be saying. Stopping does nothing to a line that hasn't begun yet, so one he's been told to leave is stopped as it begins.
    private var now: AVSpeechUtterance?
    private lazy var mouth: AVSpeechSynthesizer = {
        let m = AVSpeechSynthesizer()
        #if os(iOS)
        m.usesApplicationAudioSession = false       // the system turns the music down for him, and up again
        #endif
        m.delegate = self
        return m
    }()
    static func line(_ s: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: s)
        u.voice = AVSpeechSynthesisVoice(language: "en-US"); u.pitchMultiplier = 0.82; u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        return u
    }
    func speak(_ s: String) {
        mouth.stopSpeaking(at: .immediate)
        let u = Self.line(s)
        u.volume = volume
        now = u
        mouth.speak(u)
    }
    func hush() { if now == nil { return }; now = nil; mouth.stopSpeaking(at: .immediate) }

    nonisolated func speechSynthesizer(_ m: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let begun = ObjectIdentifier(u)
        Task { @MainActor in
            if let n = now, ObjectIdentifier(n) == begun { return }
            if let n = now { speak(n.speechString) } else { mouth.stopSpeaking(at: .immediate) }        // stopping took the line waiting behind it too
        }
    }
}
