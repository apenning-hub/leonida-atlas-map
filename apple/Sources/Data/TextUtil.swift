import Foundation

enum TextUtil {
    /// Starts each sentence with a capital.
    static func sentences(_ s: String) -> String {
        var up = true, prev: Character = " ", out = ""
        for c in s {
            if c.isWhitespace, ".!?".contains(prev) || c.isNewline { up = true } else if c.isLetter || c.isNumber { out += up ? c.uppercased() : String(c); up = false; prev = c; continue }
            out.append(c); prev = c
        }
        return out
    }

    /// Is the point inside the ring?
    static func inside(_ p: CGPoint, _ ring: [CGPoint]) -> Bool {
        guard ring.count > 2 else { return false }
        var hit = false, j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { hit.toggle() }
            j = i
        }
        return hit
    }

    static let stop: Set<String> = ["where", "are", "is", "the", "a", "an", "all", "show", "me", "in", "of", "on", "at", "to", "for", "and", "what", "whats", "s", "can", "i", "find", "buy", "get", "there", "any", "list", "map", "my", "do", "does", "how", "many", "near", "around", "with", "from", "which", "tell", "about", "give", "locations", "location", "places", "place", "please"]

    /// lowercase, apostrophes removed, everything else non-alphanumeric -> space
    static func normalise(_ s: String) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(s.utf8.count)
        for c in s.utf8 {            // nearly everything is plain ASCII: no need to walk characters
            switch c {
            case 65...90: out.append(c + 32)
            case 97...122, 48...57: out.append(c)
            case 39: break
            case 128...: return slow(s)
            default: out.append(32)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
    private static func slow(_ s: String) -> String {
        var out = ""
        for ch in s.lowercased() {
            if ch == "'" || ch == "\u{2019}" { continue }
            out.append(ch.isLetter || ch.isNumber ? ch : " ")
        }
        return out
    }

    static func tokens(_ s: String) -> [String] {
        normalise(s).split(separator: " ").map(String.init)
    }

    /// crude singularisation so "boxes"/"box", "nations"/"nation" match
    static func stem(_ t: String) -> String {
        if t.count > 4, t.hasSuffix("ies") { return String(t.dropLast(3)) + "y" }
        if t.count > 4, t.hasSuffix("es"), let c = t.dropLast(2).last, "xsch".contains(c) { return String(t.dropLast(2)) }
        if t.count > 3, t.hasSuffix("s"), !t.hasSuffix("ss") { return String(t.dropLast()) }
        return t
    }

    static func contentTokens(_ s: String) -> [String] {
        tokens(s).filter { !stop.contains($0) }.map(stem)
    }

    static func clip(_ s: String, _ n: Int) -> String {
        s.count <= n ? s : String(s.prefix(n - 1)) + "…"
    }
}

// What's typed in the box that both searches and asks.
extension TextUtil {
    /// Whether what's typed reads like a question, so asking it comes before the places it may name. The same rule as on the web (web/app.js, reads).
    static func reads(_ q: String) -> Bool {
        let w = words(q)
        return q.trimmingCharacters(in: .whitespaces).hasSuffix("?") || w.count > 4 || w.count > 1 && asking.contains(w[0])
    }
    private static func words(_ q: String) -> [String] { q.lowercased().replacing(/[’']/, with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    private static let asking: Set<String> = ["who", "what", "where", "when", "which", "why", "how", "is", "are", "am", "can", "could", "do", "does", "did", "will", "should", "nearest", "closest", "show", "plan", "find", "list", "take", "drive", "route", "from", "tell", "give", "whats", "wheres", "hows", "i", "im", "id", "ive"]
    private static let filler: Set<String> = ["near", "we", "my", "me", "the", "a", "an", "to", "for", "of", "in", "all", "any", "some", "there", "get", "buy", "go"]
    /// A question without its question words: what it's about.
    static func subject(_ q: String) -> String { words(q).filter { !asking.contains($0) && !filler.contains($0) }.joined(separator: " ") }
}
