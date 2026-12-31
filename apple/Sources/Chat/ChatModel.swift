import Accessibility
import Foundation
import Observation

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
    var streaming = false
    var cards: [MapItem] = []        // the places just pinned, as cards under the answer
    var trip: Trip?
    var refs: [String] = []          // the places a quick answer named, whose names can be tapped
    var chips: [String] = []         // things to say next
    var note: String?                // what went wrong with the chosen engine, if anything
}

@MainActor @Observable
final class ChatModel {
    var messages: [ChatMessage] = []
    var input = ""
    var busy = false
    private unowned let atlas: AtlasModel
    let settings = ChatSettings.shared
    private var backends: [EngineKind: ChatBackend] = [:]
    // what the conversation is about, so "it" and "the next one" mean something
    var caption: String?        // an answer shown over the map, when Ask isn’t open
    @ObservationIgnored var focus: Spot?
    @ObservationIgnored var options: [MapItem] = []
    @ObservationIgnored var offer: Trip?         // a drive the model worked out

    /// The questions on the empty chat page.
    static let suggestions = [
        "What can I miss in Chapter 1?",
        "Nearest Ammu-Nation to Vice Beach",
        "How far is Port Gellhorn from Key Lento?",
        "Where are the flamingos?",
        "What should I do next?",
        "What’s lost before Tourist Trap?",
    ]

    init(atlas: AtlasModel) { self.atlas = atlas }

    /// What is answering right now, in a few words.
    var modeNote: String {
        switch settings.kind {
        case .quick: "Quick answers"
        case .apple: AppleBackend.availability.ok ? "Apple Intelligence" : "Quick answers (Apple Intelligence unavailable)"
        case .anthropic: settings.hasAnthropicKey ? "Claude · \(settings.anthropicModel)" : "Quick answers (add an API key in Settings)"
        case .openai: "\(settings.preset.name) · \(settings.openaiModel)"
        case .local: MLXModels.supported ? (MLXManager.shared.state(settings.localModel) == .ready ? "On-device · \(MLXModels.model(settings.localModel)?.name ?? "model")" : "Quick answers (download a model in Settings)") : "Quick answers (on-device model not available in the Simulator)"
        }
    }

    /// A language model answers, not only the rules.
    var thinks: Bool {
        switch settings.kind {
        case .quick: false
        case .apple: AppleBackend.availability.ok
        case .anthropic: settings.hasAnthropicKey
        case .openai: true
        case .local: MLXModels.supported && MLXManager.shared.state(settings.localModel) == .ready
        }
    }

    private func backend(_ k: EngineKind) -> ChatBackend {
        if let b = backends[k] { return b }
        let b: ChatBackend = switch k { case .quick: QuickBackend(); case .apple: AppleBackend(); case .anthropic: AnthropicBackend(); case .openai: OpenAIBackend(); case .local: MLXBackend() }
        backends[k] = b
        return b
    }
    /// The engine's conversation starts again (after changing settings).
    func resetEngines() { backends.values.forEach { $0.reset() } }

    /// Called when the input field gains focus: warm the model.
    func prewarm() {
        guard let data = atlas.data else { return }
        let k = settings.kind
        backend(k).prewarm(context(data))
    }

    private func context(_ data: AtlasData) -> ChatContext {
        ChatContext(tools: toolsStorage ?? { let e = AtlasEngine(data: data, atlas: atlas); toolsStorage = e; return e }(), intents: Intents(atlas: atlas, data: data, chat: self), data: data, atlas: atlas)
    }
    @ObservationIgnored private var toolsStorage: AtlasEngine?

    func submit() { let t = input; input = ""; send(t) }

    func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        messages.append(ChatMessage(role: .user, text: text))
        messages.append(ChatMessage(role: .assistant, text: "", streaming: true))
        busy = true
        Task { await respond(to: text) }
    }

    private func setReply(_ t: String, streaming: Bool) {
        guard let i = messages.indices.last else { return }
        messages[i].text = t
        messages[i].streaming = streaming
    }

    /// Puts cards under a finished answer: the places just pinned.
    private func finish(since was: UUID) {
        guard let i = messages.indices.last, messages[i].role == .assistant else { return }
        let plain = messages[i].text
        AccessibilityNotification.Announcement(AnswerText.plain(plain)).post()       // VoiceOver reads it out, wherever you are in the app
        if !(atlas.panelOpen && atlas.mode == .ask) {
            caption = plain
            Task { try? await Task.sleep(for: .seconds(5 + Double(plain.count) * 0.05)); if caption == plain { caption = nil } }
        }     // answered on the map
        if atlas.layer.fitID != was { messages[i].cards = Array(atlas.layer.items.prefix(12)) }
        if messages[i].trip != nil { messages[i].cards = [] }
        if let o = offer { messages[i].trip = o; offer = nil }
        if atlas.layer.fitID != was, messages[i].trip == nil { if let f = atlas.layer.items.first { focus = Spot(f) }; options = atlas.layer.items }
        if messages[i].chips.isEmpty, atlas.layer.fitID != was { messages[i].chips = atlas.layer.items.count > 1 ? ["Which is closest?", "Start a run"] : atlas.layer.items.isEmpty ? [] : ["How far is it?", "What’s near it?"] }
    }

    private func respond(to text: String) async {
        let was = atlas.layer.fitID
        defer { busy = false; finish(since: was) }
        guard let data = await atlas.waitUntilLoaded() else {
            setReply("The map data failed to load: \(atlas.loadError ?? "unknown")", streaming: false); return
        }
        let ctx = context(data)
        ctx.tools.question = text
        let before = atlas.layer.fitID
        while atlas.roads == nil && Roads.expected || !atlas.quickReady { try? await Task.sleep(for: .milliseconds(60)) }

        // doing things in the app never needs a language model
        if let r = ctx.intents.reply(to: text) {
            setReply(TextUtil.sentences(r.text), streaming: false)
            if let i = messages.indices.last { messages[i].trip = r.trip; messages[i].chips = r.chips }
            return
        }
        // nor does anything worked out from the data: distances, drive times, "nearest", missables, progress, "where are the…"
        let quick = atlas.quickAnswer(text)
        var note: String?
        let kind = settings.kind
        if kind != .quick, !quick.sure {
            do {
                let a = try await backend(kind).answer(text, ctx) { [weak self] partial in self?.setReply(partial, streaming: true) }
                setReply(TextUtil.sentences(a), streaming: false)
                // small models sometimes forget to pin: make sure place answers still reach the map
                if atlas.layer.fitID == before, quick.way != nil, kind == .apple || kind == .openai { atlas.show(quick) }
                return
            } catch {
                note = error.localizedDescription
            }
        }
        say(quick)
        if let note, let i = messages.indices.last { messages[i].note = "\(kind.short) couldn’t answer: \(note) Showing a quick answer instead." }
    }

    /// Shows a quick answer: the words, the pins or the drive, and what to say next.
    private func say(_ a: QuickAnswers.Answer) {
        setReply(a.text.replacingOccurrences(of: "\n- ", with: "\n• "), streaming: false)
        let trip = atlas.show(a)
        guard let i = messages.indices.last else { return }
        messages[i].trip = trip; messages[i].refs = a.refs
        if let trip { focus = trip.to; messages[i].chips = ["What’s near it?", "Got it"] }
        else if a.asks { messages[i].chips = ["I’m in Key Lento", "I’m in Downtown", "I’m in Port Gellhorn"] }
        else if a.way == "here" { messages[i].chips = ["What’s around here?", "Nearest gas station", "Start a run"] }
        else if a.way == "missable" { messages[i].chips = ["Points of no return", "What can I miss in Chapter 2?"] }
        else if a.way == "near", a.refs.count > 1 { messages[i].chips = ["Next one", "Start a run"] }
    }
}
