import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Plain system look: paper, ink and a quiet grey, inverted in dark mode.
enum Theme {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        func rgb(_ h: UInt32) -> (Double, Double, Double) { (Double((h >> 16) & 255) / 255, Double((h >> 8) & 255) / 255, Double(h & 255) / 255) }
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { a in
            let d = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = rgb(d ? dark : light)
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #else
        return Color(uiColor: UIColor { t in
            let c = rgb(t.userInterfaceStyle == .dark ? dark : light)
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #endif
    }
    static let paper = dynamic(light: 0xFFFFFF, dark: 0x000000)
    static let panel = dynamic(light: 0xF6F6F8, dark: 0x1E1E20).opacity(0.72)   // keeps lists readable over the map
    static let raised = dynamic(light: 0xFFFFFF, dark: 0x636366)     // the chosen tab
    static let field = dynamic(light: 0x767680, dark: 0x767680).opacity(0.16)
    static let cell = dynamic(light: 0xFFFFFF, dark: 0x3A3A3C).opacity(0.7)      // a group of rows on the panel
    static let ink = dynamic(light: 0x000000, dark: 0xFFFFFF)
    static let quiet = dynamic(light: 0x66666B, dark: 0x9A9A9F)
    static let good = dynamic(light: 0x1B7A34, dark: 0x30D158), warn = dynamic(light: 0xA34A00, dark: 0xFF9F0A)      // green and orange as text: the system ones are too pale by day
    static let highlight = dynamic(light: 0xB3B3B3, dark: 0x4C4C4C)
    static let frame = dynamic(light: 0xF2F2F2, dark: 0x0D0D0D)
    static let radius: CGFloat = 16

    // Apple HIG: system type.
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }
    static func body(_ size: CGFloat = 14) -> Font { .system(size: size) }
    static func medium(_ size: CGFloat = 14) -> Font { .system(size: size, weight: .medium) }
    static func caption(_ size: CGFloat = 11) -> Font { .system(size: size) }

    // What's read in the chat: these sizes on a Mac, and the ones people choose in Settings on a phone.
    #if os(macOS)
    static let message = Font.system(size: 15), note = Font.system(size: 11)
    #else
    static let message = Font.subheadline, note = Font.caption2
    #endif
}

extension View {
    /// A mode's title, big or small. It grows with the chosen text size, but not so far that it pushes the buttons out.
    func titleStyle(small: Bool) -> some View {
        #if os(macOS)
        font(Theme.title(small ? 21 : 26)).tracking(small ? -0.4 : -0.5).foregroundStyle(Theme.ink)
        #else
        font((small ? Font.title3 : .title2).bold()).lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.accessibility2).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
        #endif
    }
    /// A symbol in a round button, big enough for a finger on a touch screen.
    func buttonSymbol() -> some View {
        #if os(macOS)
        self
        #else
        foregroundStyle(.primary).frame(width: 30, height: 30).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        #endif
    }
    /// Room for a finger round a small button.
    func finger(_ a: Alignment = .center) -> some View {
        #if os(macOS)
        contentShape(Rectangle())
        #else
        frame(minWidth: 44, minHeight: 44, alignment: a).contentShape(Rectangle())
        #endif
    }
    /// What a button does, when a mouse rests on it. Not on a phone or iPad, where VoiceOver would read it out after the name, twice the same.
    func tip(_ s: String) -> some View {
        #if os(macOS)
        help(s)
        #else
        self
        #endif
    }
    /// Easier to hit than it looks, without taking more room.
    func roomy(_ by: CGFloat = 12) -> some View { padding(by).contentShape(Rectangle()).padding(-by) }
    /// Liquid Glass card with the standard corner.
    func glassCard() -> some View { glassEffect(.regular, in: RoundedRectangle(cornerRadius: Theme.radius)) }
}
