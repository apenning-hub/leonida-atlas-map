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
    static let ink = dynamic(light: 0x000000, dark: 0xFFFFFF)
    static let quiet = dynamic(light: 0x86868B, dark: 0x797974)
    static let highlight = dynamic(light: 0xB3B3B3, dark: 0x4C4C4C)
    static let frame = dynamic(light: 0xF2F2F2, dark: 0x0D0D0D)
    static let radius: CGFloat = 16

    // Apple HIG: system type.
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }
    static func body(_ size: CGFloat = 14) -> Font { .system(size: size) }
    static func medium(_ size: CGFloat = 14) -> Font { .system(size: size, weight: .medium) }
    static func caption(_ size: CGFloat = 11) -> Font { .system(size: size) }
}

extension View {
    func titleStyle(_ size: CGFloat) -> some View { font(Theme.title(size)).tracking(-0.02 * size).foregroundStyle(Theme.ink) }
    /// Liquid Glass card with the standard corner.
    func glassCard() -> some View { glassEffect(.regular, in: RoundedRectangle(cornerRadius: Theme.radius)) }
}
