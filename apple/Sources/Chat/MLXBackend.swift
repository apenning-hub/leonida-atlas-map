import Foundation
import Observation
import MLXLLM
import MLXLMCommon
#if os(iOS)
import UIKit
#endif

/// Small open models that can be downloaded and run on this device (4-bit, from mlx-community).
struct MLXModel: Identifiable, Hashable, Sendable {
    let id: String          // Hugging Face repo
    let name: String
    let bytes: Int64        // about; shown before anything downloads
    let note: String
    var sizeText: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

enum MLXModels {
    static let all = [
        MLXModel(id: "mlx-community/Qwen3-0.6B-4bit", name: "Qwen3 0.6B", bytes: 350_000_000, note: "Smallest and fastest. Fine for simple questions."),
        MLXModel(id: "mlx-community/Qwen3-1.7B-4bit", name: "Qwen3 1.7B", bytes: 980_000_000, note: "A good balance for most devices."),
        MLXModel(id: "mlx-community/Llama-3.2-3B-Instruct-4bit", name: "Llama 3.2 3B", bytes: 1_800_000_000, note: "Clearest answers. Wants 8 GB of memory or more."),
    ]
    static func model(_ id: String) -> MLXModel? { all.first { $0.id == id } }

    /// What suits this device: by memory, and the smallest on iPhone.
    static var recommended: MLXModel {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone { return all[0] }
        #endif
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        return gb >= 16 ? all[2] : gb >= 8 ? all[1] : all[0]
    }
    static var memoryText: String { ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory) }

    /// MLX needs the GPU, which the iOS Simulator doesn't provide.
    static var supported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }
    static let unsupportedText = "Not available in the Simulator. Run on a real device or a Mac."
}

/// Downloads, deletes and loads the on-device models. Nothing is fetched until `download` is called.
@MainActor @Observable
final class MLXManager {
    static let shared = MLXManager()
    enum State: Equatable { case absent, downloading(Double), ready, failed(String) }
    private(set) var states: [String: State] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored fileprivate var loaded: (id: String, container: ModelContainer)?

    private init() { refresh() }

    private func directory(_ id: String) -> URL { ModelConfiguration(id: id).modelDirectory(hub: defaultHubApi) }
    private func installed(_ id: String) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory(id).path)) ?? []
        return files.contains { $0.hasSuffix(".safetensors") } && files.contains("config.json")
    }
    func refresh() { for m in MLXModels.all { if case .downloading = states[m.id] { continue }; states[m.id] = installed(m.id) ? .ready : .absent } }
    func state(_ id: String) -> State { states[id] ?? .absent }

    /// Only call this after the person has confirmed, having seen the size.
    func download(_ m: MLXModel) {
        guard MLXModels.supported, tasks[m.id] == nil else { return }
        states[m.id] = .downloading(0)
        tasks[m.id] = Task { [weak self] in
            do {
                let c = try await loadModelContainer(configuration: ModelConfiguration(id: m.id)) { p in
                    let f = p.fractionCompleted
                    Task { @MainActor in self?.states[m.id] = .downloading(f) }
                }
                self?.loaded = (m.id, c)
                self?.states[m.id] = .ready
            } catch {
                self?.states[m.id] = Task.isCancelled ? .absent : .failed(NetTrouble.message(error, host: "Hugging Face"))
            }
            self?.tasks[m.id] = nil
        }
    }
    func cancel(_ id: String) { tasks[id]?.cancel(); tasks[id] = nil; states[id] = .absent }

    func delete(_ id: String) {
        tasks[id]?.cancel(); tasks[id] = nil
        if loaded?.id == id { loaded = nil }
        try? FileManager.default.removeItem(at: directory(id))
        states[id] = .absent
    }

    fileprivate func container(_ id: String) async throws -> ModelContainer {
        if let l = loaded, l.id == id { return l.container }
        guard installed(id) else { throw ChatTrouble("That model isn’t downloaded yet. Open Settings to get it.") }
        let c = try await loadModelContainer(configuration: ModelConfiguration(id: id))
        loaded = (id, c)
        return c
    }
}

/// Retrieve, then answer: small models are poor at calling tools, so the app searches first, hands over the best matches
/// and pins them, and the model only has to put them into a sentence or two.
@MainActor
final class MLXBackend: ChatBackend {
    func reset() {}

    func prewarm(_ ctx: ChatContext) {
        let id = ChatSettings.shared.localModel
        guard MLXModels.supported, MLXManager.shared.state(id) == .ready else { return }
        Task { _ = try? await MLXManager.shared.container(id) }
    }

    func answer(_ q: String, _ ctx: ChatContext, stream: @escaping @MainActor (String) -> Void) async throws -> String {
        guard MLXModels.supported else { throw ChatTrouble(MLXModels.unsupportedText) }
        let id = ChatSettings.shared.localModel
        guard MLXManager.shared.state(id) == .ready else { throw ChatTrouble("No on-device model is downloaded yet. Pick one in Settings.") }
        let facts = await Retrieval.facts(q, ctx)
        let container = try await MLXManager.shared.container(id)
        let session = ChatSession(container, instructions: Prompts.grounded, generateParameters: GenerateParameters(maxTokens: 220, temperature: 0.3),
                                  additionalContext: ["enable_thinking": false])
        var out = ""
        do {
            for try await chunk in session.streamResponse(to: "Question: \(q)\n\nFacts:\n\(facts)") {
                out += chunk
                stream(Self.clean(out))
            }
        } catch { throw ChatTrouble("The on-device model stopped: \(error.localizedDescription)") }
        let t = Self.clean(out)
        if t.isEmpty { throw ChatTrouble("The on-device model had nothing to say to that.") }
        return t
    }

    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "<think>[\\s\\S]*?(</think>|$)", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The search half of retrieve-then-answer.
@MainActor
enum Retrieval {
    static func facts(_ q: String, _ ctx: ChatContext) async -> String {
        let data = ctx.data
        var out: [String] = []
        let district = data.detectDistrict(in: q)
        let cats = Array(data.detectCategory(in: q).prefix(3))
        let asksMissable = q.range(of: "miss|point of no return|lose|lost|before|chapter|permanent|lock", options: [.regularExpression, .caseInsensitive]) != nil
        if asksMissable, !ctx.atlas.missables.missables.isEmpty {
            let m = ctx.atlas.missables
            var chapter: Int?
            if let r = q.range(of: "chapter\\s*(\\d)", options: [.regularExpression, .caseInsensitive]) { chapter = Int(q[r].filter(\.isNumber)) }
            let list = m.search(chapter: chapter, character: q.lowercased().contains("lucia") ? "Lucia" : q.lowercased().contains("jason") ? "Jason" : nil)
            let norm = " " + TextUtil.normalise(q) + " "
            if let n = m.noReturn.first(where: { norm.contains(" " + TextUtil.normalise($0.mission) + " ") }) {
                out.append("Before \(n.mission): " + (n.note ?? "") + "\n" + m.lines(m.locked(by: n), limit: 8))
                await ctx.atlas.showMissables(m.locked(by: n))
            } else if !list.isEmpty, list.count < m.missables.count || chapter != nil {
                out.append("Missables (things that can be lost for good):\n" + m.lines(list, limit: 8))
                await ctx.atlas.showMissables(list)
            }
        }
        if !cats.isEmpty {
            let items = data.items(inCategories: Set(cats.map(\.slug)), district: district)
            let label = cats.map(\.name).joined(separator: " + ") + (district.map { " in \($0)" } ?? "")
            out.append("\(items.count) places for \(label)." + (items.isEmpty ? "" : " Most in: " + data.districtCounts(for: items).prefix(3).map { "\($0.0) (\($0.1))" }.joined(separator: ", ") + ". Examples:\n" + items.prefix(6).map(ctx.tools.line).joined(separator: "\n")))
            if !items.isEmpty { _ = await ctx.tools.showOnMap(title: label, refs: nil, categories: cats.map(\.slug), within: district, highlight: nil) }
        } else if out.isEmpty {
            let r = data.search(query: TextUtil.contentTokens(q).joined(separator: " "), category: nil, district: district, limit: 8)
            if r.results.isEmpty { out.append("No matching places.") } else {
                out.append("\(r.total) matching places. Top results:\n" + r.results.map(ctx.tools.line).joined(separator: "\n"))
                _ = await ctx.tools.showOnMap(title: r.results[0].name, refs: r.results.map(\.ref), categories: nil, within: nil, highlight: nil)
            }
        }
        return out.joined(separator: "\n\n")
    }
}
