import Foundation
import Security
import Observation

/// The ways the chat can answer. They all share the same tools (find places, pin them, drive times, missables),
/// so a place answer looks the same whichever one is picked.
enum EngineKind: String, CaseIterable, Identifiable, Sendable {
    case quick, apple, anthropic, openai, local
    var id: String { rawValue }
    var title: String {
        switch self {
        case .quick: "Quick answers"; case .apple: "Apple Intelligence"; case .anthropic: "Claude (your API key)"
        case .openai: "OpenAI-compatible (your key or server)"; case .local: "On-device model (download)"
        }
    }
    var short: String {
        switch self { case .quick: "Quick answers"; case .apple: "Apple Intelligence"; case .anthropic: "Claude"; case .openai: "OpenAI-compatible"; case .local: "On-device model" }
    }
    var symbol: String {
        switch self { case .quick: "bolt.fill"; case .apple: "apple.intelligence"; case .anthropic: "key.fill"; case .openai: "server.rack"; case .local: "arrow.down.circle.fill" }
    }
    /// What it is, in plain words.
    var about: String {
        switch self {
        case .quick: "Finds places, distances, drive times and missables by matching what you type. It can’t chat, but it’s instant and always works."
        case .apple: "Apple’s own on-device model. It understands loose questions and picks the right places to pin."
        case .anthropic: "Claude, the most capable choice. You paste a key from your own Anthropic account."
        case .openai: "Works with OpenAI, OpenRouter, or a model running on your own computer with Ollama or LM Studio."
        case .local: "Downloads a small open model once, then runs it on this device. It answers in short sentences from the places it finds."
        }
    }
    /// Cost and privacy, one line.
    var costAndPrivacy: String {
        switch self {
        case .quick: "Free. Everything stays on your device."
        case .apple: "Free. Everything stays on your device. Needs Apple Intelligence turned on."
        case .anthropic: "Pay as you go to Anthropic, usually a fraction of a cent per question. Your question and the places found are sent to Anthropic. The key stays in your Keychain."
        case .openai: "Cost depends on the provider; Ollama and LM Studio are free. Questions go to the address you enter, and nowhere else."
        case .local: "Free after the download (about 0.4 to 2 GB). Private, and works offline."
        }
    }
}

/// What a chat engine needs to look things up.
@MainActor
struct ChatContext {
    let tools: AtlasEngine
    let intents: Intents
    let data: AtlasData
    let atlas: AtlasModel
}

@MainActor
protocol ChatBackend: AnyObject {
    /// Answers `question`, calling `stream` with the text so far when it can. Throws a friendly error on any failure.
    func answer(_ question: String, _ ctx: ChatContext, stream: @escaping @MainActor (String) -> Void) async throws -> String
    /// Forget the conversation.
    func reset()
    /// Get ready ahead of the first question.
    func prewarm(_ ctx: ChatContext)
}
extension ChatBackend { func prewarm(_ ctx: ChatContext) {} }

struct ChatTrouble: LocalizedError {
    let errorDescription: String?
    init(_ m: String) { errorDescription = m }
}

// MARK: settings

/// Which engine answers, and its settings. Keys live in the Keychain; everything else in UserDefaults.
@MainActor @Observable
final class ChatSettings {
    static let shared = ChatSettings()
    private let d = UserDefaults.standard

    var kind: EngineKind { didSet { d.set(kind.rawValue, forKey: "engine") } }
    var anthropicModel: String { didSet { d.set(anthropicModel, forKey: "anthropicModel") } }
    var openaiPreset: String { didSet { d.set(openaiPreset, forKey: "openaiPreset") } }
    var openaiBase: String { didSet { d.set(openaiBase, forKey: "openaiBase") } }
    var openaiModel: String { didSet { d.set(openaiModel, forKey: "openaiModel") } }
    var localModel: String { didSet { d.set(localModel, forKey: "localModel") } }
    /// Whether a key is stored (the key itself is never kept in memory longer than needed).
    private(set) var hasAnthropicKey: Bool
    private(set) var hasOpenAIKey: Bool

    static let anthropicModels = [("claude-sonnet-5-5", "Claude Sonnet 5.5 (default)"), ("claude-opus-5-5", "Claude Opus 5.5 (most capable)"), ("claude-haiku-5-5", "Claude Haiku 5.5 (fastest, cheapest)")]
    struct Preset: Identifiable, Hashable { let id: String, name: String, base: String, model: String, needsKey: Bool }
    static let presets = [
        Preset(id: "openai", name: "OpenAI", base: "https://api.openai.com/v1", model: "gpt-4o-mini", needsKey: true),
        Preset(id: "openrouter", name: "OpenRouter", base: "https://openrouter.ai/api/v1", model: "openai/gpt-4o-mini", needsKey: true),
        Preset(id: "ollama", name: "Ollama (on this network)", base: "http://localhost:11434/v1", model: "llama3.2", needsKey: false),
        Preset(id: "lmstudio", name: "LM Studio (on this network)", base: "http://localhost:1234/v1", model: "local-model", needsKey: false),
        Preset(id: "custom", name: "Custom", base: "", model: "", needsKey: false),
    ]

    private init() {
        let first = d.string(forKey: "engine") == nil
        kind = EngineKind(rawValue: d.string(forKey: "engine") ?? "") ?? .quick
        anthropicModel = d.string(forKey: "anthropicModel") ?? "claude-sonnet-5-5"
        openaiPreset = d.string(forKey: "openaiPreset") ?? "openai"
        openaiBase = d.string(forKey: "openaiBase") ?? "https://api.openai.com/v1"
        openaiModel = d.string(forKey: "openaiModel") ?? "gpt-4o-mini"
        localModel = d.string(forKey: "localModel") ?? MLXModels.recommended.id
        hasAnthropicKey = Keychain.get("anthropic") != nil
        hasOpenAIKey = Keychain.get("openai") != nil
        // first launch: Apple Intelligence if this device has it, otherwise quick answers (which always work)
        if first { kind = AppleBackend.availability.ok ? .apple : .quick; d.set(kind.rawValue, forKey: "engine") }
    }

    var anthropicKey: String? { Keychain.get("anthropic") }
    var openaiKey: String? { Keychain.get("openai") }
    func setAnthropicKey(_ k: String) { let t = k.trimmingCharacters(in: .whitespacesAndNewlines); Keychain.set(t.isEmpty ? nil : t, "anthropic"); hasAnthropicKey = !t.isEmpty }
    func setOpenAIKey(_ k: String) { let t = k.trimmingCharacters(in: .whitespacesAndNewlines); Keychain.set(t.isEmpty ? nil : t, "openai"); hasOpenAIKey = !t.isEmpty }

    func applyPreset(_ p: Preset) {
        openaiPreset = p.id
        if !p.base.isEmpty { openaiBase = p.base; openaiModel = p.model }
    }
    var preset: Preset { Self.presets.first { $0.id == openaiPreset } ?? Self.presets[0] }
}

enum Keychain {
    private static let service = "io.github.leonidaatlas.LeonidaAtlas"
    static func get(_ account: String) -> String? {
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ value: String?, _ account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: the words

enum Prompts {
    /// Manner and rules, shared by every engine that can call tools.
    static let system = """
    You are Leonida Atlas, an unofficial fan companion for the map of Leonida in Grand Theft Auto VI. Be brief: one to four short sentences, no preamble.
    Never invent places, counts, coordinates, distances or facts. Use your tools.
    - find_places looks places up by name, keyword, category or district. list_categories gives category slugs such as 'loot', 'shop:ammu-nation', 'food:bar'; never guess a slug.
    - For every answer about places, call show_on_map so the places are pinned: pass refs from find_places, or category slugs with the optional district. Then say what you pinned. If nothing matches, say so and suggest a category.
    - For how far or how long to drive, call drive_time. Times are estimates.
    - For what can be lost for good in the story, or points of no return, call missables.
    Use **bold** for names. No headings or lists.
    """
    /// For small models that can't run a tool loop: the facts are handed over, and it only has to put them into words.
    static let grounded = """
    You are Leonida Atlas, an unofficial fan companion for the map of Leonida in Grand Theft Auto VI. Answer in one to three short sentences, using ONLY the facts under "Facts". \
    If they don't answer the question, say you couldn't find it and suggest a category. Never invent places, numbers or story details. The places named have already been pinned on the map.
    """
}

/// The tools as plain data, for engines that talk to a web API.
enum ToolSpecs {
    struct Spec { let name: String, about: String, props: [String: [String: Any]], need: [String] }
    private static func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    private static func list(_ d: String) -> [String: Any] { ["type": "array", "items": ["type": "string"], "description": d] }
    static let all: [Spec] = [
        Spec(name: "find_places", about: "Search places and landmarks by name, keyword, category or district. Returns up to 15 rows 'ref | name | category | district | desc'.",
             props: ["query": str("name or keywords; may be empty if category is given"), "category": str("category slug or name"), "district": str("district name")], need: ["query"]),
        Spec(name: "list_categories", about: "Every category as slug=Name (count).", props: [:], need: []),
        Spec(name: "category_summary", about: "Counts for a category, in total and by district.", props: ["slug": str("category slug")], need: ["slug"]),
        Spec(name: "describe_district", about: "A district: county, number of places, top categories, landmarks.", props: ["name": str("district name")], need: ["name"]),
        Spec(name: "show_on_map", about: "Pin places on the map and frame them. Give refs from find_places, or category slugs with an optional district. Call this for every answer about places.",
             props: ["title": str("short title"), "refs": list("refs from find_places"), "categories": list("category slugs"), "within": str("only inside this district"), "highlight": list("districts to outline")], need: ["title"]),
        Spec(name: "drive_time", about: "Distance and estimated time by road between two places. Leave out 'from' to start at the player's pin.", props: ["to": str("place name"), "from": str("place name")], need: ["to"]),
        Spec(name: "missables", about: "Things that can be lost for good in the story, with the point of no return that loses them.",
             props: ["chapter": ["type": "integer", "description": "chapter 1 to 5"], "character": str("Jason or Lucia"), "query": str("keywords or a mission name")], need: []),
    ]
    static func schema(_ s: Spec) -> [String: Any] { ["type": "object", "properties": s.props, "required": s.need] }

    @MainActor static func run(_ name: String, _ a: [String: Any], _ ctx: ChatContext) async -> String {
        func s(_ k: String) -> String? { (a[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        func n(_ k: String) -> Int? { (a[k] as? Int) ?? (a[k] as? Double).map(Int.init) ?? (a[k] as? String).flatMap(Int.init) }
        let e = ctx.tools
        switch name {
        case "find_places": return e.findPlaces(query: s("query") ?? "", category: s("category"), district: s("district"))
        case "list_categories": return e.listCategories()
        case "category_summary": return e.categorySummary(slug: s("slug") ?? "")
        case "describe_district": return e.describeDistrict(name: s("name") ?? "")
        case "show_on_map": e.question = ""; return await e.showOnMap(title: s("title") ?? "", refs: a["refs"] as? [String], categories: a["categories"] as? [String], within: s("within"), highlight: a["highlight"] as? [String])
        case "drive_time": return ctx.intents.time(from: s("from"), to: s("to") ?? "")
        case "missables": return await e.missables(chapter: n("chapter"), character: s("character"), query: s("query"))
        default: return "unknown tool"
        }
    }
}

/// Friendly words for things that go wrong on the way to a web API.
enum NetTrouble {
    static func message(_ error: Error, host: String) -> String {
        if let e = error as? ChatTrouble { return e.errorDescription ?? "Something went wrong." }
        let c = (error as? URLError)?.code
        switch c {
        case .notConnectedToInternet?, .dataNotAllowed?: return "You appear to be offline."
        case .timedOut?: return "\(host) took too long to answer."
        case .cannotFindHost?, .cannotConnectToHost?, .dnsLookupFailed?: return "Couldn’t reach \(host). Check the address, and that the server is running."
        case .appTransportSecurityRequiresSecureConnection?: return "That address needs https."
        case .secureConnectionFailed?, .serverCertificateUntrusted?: return "The secure connection to \(host) failed."
        default: return error.localizedDescription
        }
    }
    static func http(_ code: Int, _ detail: String?, who: String) -> String {
        switch code {
        case 401, 403: return "\(who) didn’t accept the key. Check that you pasted all of it, and that it’s switched on."
        case 404: return "\(who) doesn’t know that model or address. Check the model name and the base URL."
        case 429: return "\(who) says you’ve sent too many requests, or you’re out of credit. Try again shortly."
        case 400: return "\(who) rejected the request" + (detail.map { ": " + TextUtil.clip($0, 160) } ?? ".")
        case 500...599: return "\(who) is having trouble right now. Try again in a minute."
        default: return "\(who) answered with an error (\(code))" + (detail.map { ": " + TextUtil.clip($0, 160) } ?? ".")
        }
    }
}
