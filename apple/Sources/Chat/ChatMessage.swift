import Foundation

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
    var aside: String?               // something Cal adds: a joke, in a bubble of its own, never part of the answer

    /// Cal adds something under a finished answer, now and then. Not when something went wrong: that's no time for jokes.
    @MainActor mutating func joke(_ cal: Cal, to question: String, chance: Int = 3) {
        guard role == .assistant, !streaming, note == nil, !text.isEmpty else { return }
        aside = cal.aside(for: question, chance: chance)
    }
}
