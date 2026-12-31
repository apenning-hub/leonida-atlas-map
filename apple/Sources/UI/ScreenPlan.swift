import SwiftUI

/// Who goes where on a screen of any size: the panel beside the map or under it, and how much of the map they cover.
/// Everything is measured inside the safe area.
struct ScreenPlan: Equatable {
    /// The room there is, as if there were no keyboard.
    let size: CGSize
    /// How much of its height the keyboard covers.
    let keyboard: CGFloat
    /// iPhone or iPad. A Mac window always has room for everything.
    let touch: Bool

    init(size: CGSize, keyboard: CGFloat = 0, touch: Bool = true) { self.size = size; self.keyboard = max(0, keyboard); self.touch = touch }

    /// The bar above a hardware keyboard doesn't count.
    var typing: Bool { keyboard > 100 }
    /// The panel stands beside the map. Also on a phone on its side, where there's no height for a sheet.
    var wide: Bool { size.width >= 820 || (size.width > size.height && size.width >= 560) }
    /// A small iPad, or a phone on its side: less room up and down, so things sit side by side.
    var low: Bool { touch && size.width >= 560 && (size.height < 800 || size.width < 820) }
    /// Only room for one thing at a time: a place's card takes the panel's spot until it's closed.
    var phone: Bool { touch && (size.width < 560 || size.height < 500) }
    /// Cards sit at the bottom, over the tab bar, where a thumb can reach and the map stays clear above.
    var stacked: Bool { phone && !wide }

    static let gap: CGFloat = 8
    static let tabs: CGFloat = 60 + gap         // the tab bar and the space under it, on an upright screen
    static let card: CGFloat = 320              // a card beside the map

    /// How wide the panel beside the map is, from what was last chosen by dragging its edge.
    func sidebar(normal: Double, low narrow: Double) -> CGFloat {
        low ? min(max(narrow, 310), size.width * 0.45) : min(max(normal, 360), min(680, size.width - 400))
    }
    /// How high the panel under the map is. While typing it takes all there is above the keyboard.
    func sheet(tall: Bool, bigText: Bool = false) -> CGFloat {
        if typing { return max(120, size.height - keyboard - Self.gap) }
        return min(size.height * (tall ? 0.82 : bigText ? 0.64 : 0.48), size.height - Self.tabs - Self.gap)
    }
    /// The most a card may take, so the map's buttons stay reachable.
    var cardRoom: CGFloat { wide ? size.height - 2 * Self.gap : size.height - Self.tabs - 2 * Self.gap - 60 }
    /// How wide each tab can be, next to the search button.
    func tab(_ n: Int, beside: CGFloat) -> CGFloat { min(n > 4 ? 62 : 74, (size.width - beside - 2 * Self.gap - 10 - 60 - 8) / CGFloat(max(1, n))) }

    /// What covers the map, from the edges of the safe area: `side` is the panel or card beside it (0 for none),
    /// `sheet` the panel under it, `card` whatever sits over the tab bar.
    func covered(side: CGFloat, sheet: CGFloat, card: CGFloat) -> EdgeInsets {
        if wide { return EdgeInsets(top: low ? 24 : 60, leading: side > 0 ? side + 36 : 30, bottom: (low ? 78 : 100) + (card > 0 ? card + Self.gap : 0), trailing: 70) }
        let over = max(sheet, card)
        return EdgeInsets(top: 60, leading: 24, bottom: Self.tabs + (over > 0 ? over + Self.gap : 0) + 24, trailing: 24)
    }
}
