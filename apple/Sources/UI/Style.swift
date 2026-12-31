import SwiftUI

/// Flat colours, one per kind of thing, used for accents and tiles.
enum Tone {
    static let pink = Color(hex: 0xFF4FB8), blush = Color(hex: 0xFFC4D3), lime = Color(hex: 0xC8F031)
    static let blue = Color(hex: 0x3D9BFF), orange = Color(hex: 0xFF9500), green = Color(hex: 0x34C759), purple = Color(hex: 0xC77DEB)
    static let yellow = Color(hex: 0xFFCC00), teal = Color(hex: 0x40C8E0), grey = Color(hex: 0xD1D1D6)
    static let party = [pink, lime, blue, orange, yellow, purple, green]
    static func item(_ i: MapItem) -> Color { let c = Blip.style(for: i.cat).color; return c == Blip.grey || c == Blip.white ? grey : Color(hex: c) }
}

/// The band on top of a card: flat colour with the category's symbol writ large.
struct GlyphBand: View {
    let tone: Color
    var slug = ""
    var size: CGFloat = 58
    var body: some View {
        ZStack {
            tone
            glyph.foregroundStyle(.black)
        }
        .clipped().accessibilityHidden(true)
    }
    @ViewBuilder private var glyph: some View {
        switch Blip.style(for: slug).glyph {
        case .symbol(let n): Image(systemName: n).font(.system(size: size, weight: .bold))
        case .text(let t): Text(t).font(.system(size: size * 1.3, weight: .heavy, design: .rounded))
        case .dot: Image(systemName: "mappin").font(.system(size: size, weight: .bold))
        }
    }
}

/// A puff of dots when something is ticked off. Change `trigger` to set it off.
struct Burst: View {
    var trigger: Int
    var count = 22
    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            if let start {
                TimelineView(.animation) { t in
                    Canvas { c, s in
                        let p = t.date.timeIntervalSince(start) / 0.9
                        guard p < 1 else { return }
                        let out = 1 - pow(1 - p, 3)
                        for i in 0..<count {
                            let a = Double(i) / Double(count) * 2 * .pi + Double(i % 3) * 0.4, far = min(s.width, s.height) / 2 * (0.55 + 0.45 * Double((i * 7) % 10) / 10)
                            let r = (3.2 + Double(i % 4)) * (1 - p)
                            let at = CGPoint(x: s.width / 2 + cos(a) * far * out, y: s.height / 2 + sin(a) * far * out + 26 * p * p)
                            c.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)), with: .color(Tone.party[i % Tone.party.count]))
                        }
                    }
                }
                .frame(width: 190, height: 190)
                .task(id: start) { try? await Task.sleep(for: .seconds(0.95)); if !Task.isCancelled { self.start = nil } }
            }
        }
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .onChange(of: trigger) { _, _ in if !still { start = .now } }
    }
}

/// Buttons that give a little under the finger.
struct PressStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.96 : 1).animation(.spring(duration: 0.25, bounce: 0.4), value: c.isPressed)
    }
}
