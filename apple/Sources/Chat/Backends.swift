import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: Quick answers

/// Rules, no language model: always available, instant, offline.
@MainActor
final class QuickBackend: ChatBackend {
    func answer(_ q: String, _ ctx: ChatContext, stream: @escaping @MainActor (String) -> Void) async throws -> String {
        await QuickAnswers.answer(q, engine: ctx.tools).text
    }
    func reset() {}
}

// MARK: Apple Intelligence

@MainActor
final class AppleBackend: ChatBackend {
    /// Whether Apple Intelligence can answer, and if not, why, in plain words.
    static var availability: (ok: Bool, message: String) {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available: return (true, "Apple Intelligence is ready.")
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return (false, "This device doesn’t support Apple Intelligence.")
            case .appleIntelligenceNotEnabled: return (false, "Apple Intelligence is switched off. Turn it on in System Settings, then come back.")
            case .modelNotReady: return (false, "The Apple Intelligence model is still downloading. Try again in a while.")
            @unknown default: return (false, "Apple Intelligence isn’t available right now.")
            }
        @unknown default: return (false, "Apple Intelligence isn’t available right now.")
        }
        #else
        return (false, "This build can’t use Apple Intelligence.")
        #endif
    }

    private var sessionStorage: Any?

    func reset() { sessionStorage = nil }

    func prewarm(_ ctx: ChatContext) {
        #if canImport(FoundationModels)
        guard Self.availability.ok, sessionStorage == nil else { return }
        session(ctx).prewarm()
        #endif
    }

    #if canImport(FoundationModels)
    private func session(_ ctx: ChatContext) -> LanguageModelSession {
        if let s = sessionStorage as? LanguageModelSession { return s }
        let s = LanguageModelSession(model: SystemLanguageModel(guardrails: .permissiveContentTransformations), tools: AtlasModelTools.make(engine: ctx.tools) + [DriveTimeTool(talk: ctx.intents)], instructions: Prompts.system)
        sessionStorage = s
        return s
    }
    #endif

    func answer(_ q: String, _ ctx: ChatContext, stream: @escaping @MainActor (String) -> Void) async throws -> String {
        #if canImport(FoundationModels)
        let a = Self.availability
        guard a.ok else { throw ChatTrouble(a.message) }
        do {
            var final = ""
            for try await partial in session(ctx).streamResponse(to: q) { final = partial.content; stream(final) }
            if final.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ChatTrouble("Apple Intelligence had nothing to say to that.") }
            return final
        } catch {
            sessionStorage = nil     // fresh session next time (also covers context overflow)
            throw error is ChatTrouble ? error : ChatTrouble("Apple Intelligence couldn’t answer that (\(error.localizedDescription)).")
        }
        #else
        throw ChatTrouble(Self.availability.message)
        #endif
    }
}

// MARK: Anthropic

/// Calls the Messages API directly with your own key, giving it the tools and running them until it has an answer.
@MainActor
final class AnthropicBackend: ChatBackend {
    private var history: [[String: Any]] = []
    func reset() { history = [] }

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    static func request(key: String, body: [String: Any]) throws -> URLRequest {
        var r = URLRequest(url: endpoint, timeoutInterval: 90)
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }

    /// Sends one request and returns the decoded JSON, or throws something friendly.
    static func send(_ r: URLRequest) async throws -> [String: Any] {
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
            guard code == 200 else { throw ChatTrouble(NetTrouble.http(code == 529 ? 503 : code, (j["error"] as? [String: Any])?["message"] as? String, who: "Anthropic")) }
            return j
        } catch { throw ChatTrouble(NetTrouble.message(error, host: "Anthropic")) }
    }

    func answer(_ q: String, _ ctx: ChatContext, stream: @escaping @MainActor (String) -> Void) async throws -> String {
        let s = ChatSettings.shared
        guard let key = s.anthropicKey else { throw ChatTrouble("Add your Anthropic API key in Settings first.") }
        let tools: [[String: Any]] = ToolSpecs.all.map { ["name": $0.name, "description": $0.about, "input_schema": ToolSpecs.schema($0)] }
        var msgs = history + [["role": "user", "content": q]]
        for _ in 0..<8 {
            let body: [String: Any] = ["model": s.anthropicModel, "max_tokens": 1024, "system": Prompts.system, "tools": tools, "messages": msgs]
            let j = try await Self.send(Self.request(key: key, body: body))
            guard let content = j["content"] as? [[String: Any]] else { throw ChatTrouble("Anthropic’s answer wasn’t in a form I understand.") }
            msgs.append(["role": "assistant", "content": content])
            let uses = content.filter { $0["type"] as? String == "tool_use" }
            if j["stop_reason"] as? String != "tool_use" || uses.isEmpty {
                let t = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { throw ChatTrouble("Claude had nothing to say to that.") }
                history = msgs
                // keep whole turns, so tool calls stay with their results
                while history.count > 24, let i = history.indices.dropFirst().first(where: { history[$0]["role"] as? String == "user" && history[$0]["content"] is String }) { history = Array(history[i...]) }
                return t
            }
            var results: [[String: Any]] = []
            for u in uses {
                let out = await ToolSpecs.run(u["name"] as? String ?? "", u["input"] as? [String: Any] ?? [:], ctx)
                results.append(["type": "tool_result", "tool_use_id": u["id"] as? String ?? "", "content": out])
            }
            msgs.append(["role": "user", "content": results])
        }
        throw ChatTrouble("That took too many steps. Try asking in a simpler way.")
    }

    /// For the "Test connection" button: one tiny request.
    static func test(key: String, model: String) async -> String? {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return "Paste your API key first." }
        do {
            _ = try await send(request(key: k, body: ["model": model, "max_tokens": 8, "messages": [["role": "user", "content": "Say OK."]]]))
            return nil
        } catch { return error.localizedDescription }
    }
}

// MARK: OpenAI-compatible

/// Any server that speaks /chat/completions with function calling: OpenAI, OpenRouter, Ollama, LM Studio.
@MainActor
final class OpenAIBackend: ChatBackend {
    private var history: [[String: Any]] = []
    func reset() { history = [] }

    static func url(_ base: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return URL(string: b + "/chat/completions")
    }

    static func send(base: String, key: String?, body: [String: Any]) async throws -> [String: Any] {
        guard let u = url(base), u.scheme?.hasPrefix("http") == true else { throw ChatTrouble("That address isn’t a web address. It should start with http:// or https://.") }
        var r = URLRequest(url: u, timeoutInterval: 120)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        if let key, !key.isEmpty { r.setValue("Bearer " + key, forHTTPHeaderField: "authorization") }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let host = u.host() ?? "the server"
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
            guard code == 200 else {
                let msg = (j["error"] as? [String: Any])?["message"] as? String ?? j["error"] as? String
                throw ChatTrouble(NetTrouble.http(code, msg, who: host))
            }
            return j
        } catch { throw ChatTrouble(NetTrouble.message(error, host: u.host() ?? "the server")) }
    }

    func answer(_ q: String, _ ctx: ChatContext, stream: @escaping @MainActor (String) -> Void) async throws -> String {
        let s = ChatSettings.shared
        let tools: [[String: Any]] = ToolSpecs.all.map { ["type": "function", "function": ["name": $0.name, "description": $0.about, "parameters": ToolSpecs.schema($0)] as [String: Any]] }
        var msgs: [[String: Any]] = [["role": "system", "content": Prompts.system]] + history + [["role": "user", "content": q]]
        for _ in 0..<8 {
            let j = try await Self.send(base: s.openaiBase, key: s.openaiKey, body: ["model": s.openaiModel, "messages": msgs, "tools": tools, "max_tokens": 1024])
            guard let m = (j["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any] else { throw ChatTrouble("The server’s answer wasn’t in a form I understand. Is it an OpenAI-compatible address?") }
            var am: [String: Any] = ["role": "assistant", "content": m["content"] as? String ?? ""]
            if let c = m["tool_calls"] { am["tool_calls"] = c }
            msgs.append(am)
            if let calls = m["tool_calls"] as? [[String: Any]], !calls.isEmpty {
                for c in calls {
                    let f = c["function"] as? [String: Any] ?? [:]
                    let args = (f["arguments"] as? String).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                    let out = await ToolSpecs.run(f["name"] as? String ?? "", args, ctx)
                    msgs.append(["role": "tool", "tool_call_id": c["id"] as? String ?? "", "content": out])
                }
                continue
            }
            let t = (m["content"] as? String ?? "").replacingOccurrences(of: "<think>[\\s\\S]*?</think>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { throw ChatTrouble("The model had nothing to say to that. Some small models can’t use tools; try a larger one.") }
            history = Array(msgs.dropFirst())
            while history.count > 24, let i = history.indices.dropFirst().first(where: { history[$0]["role"] as? String == "user" }) { history = Array(history[i...]) }
            return t
        }
        throw ChatTrouble("That took too many steps. Try asking in a simpler way.")
    }

    static func test(base: String, key: String?, model: String, needsKey: Bool) async -> String? {
        if needsKey, (key ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return "This service needs an API key. Paste it first." }
        guard !model.trimmingCharacters(in: .whitespaces).isEmpty else { return "Enter a model name first." }
        do {
            _ = try await send(base: base, key: key?.trimmingCharacters(in: .whitespacesAndNewlines), body: ["model": model, "messages": [["role": "user", "content": "Say OK."]], "max_tokens": 8])
            return nil
        } catch { return error.localizedDescription }
    }
}
