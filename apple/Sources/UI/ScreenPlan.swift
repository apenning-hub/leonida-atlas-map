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

    /// A phone on its side: there's no height for cards over the tab bar, so they stand beside the map like the panel does.
    var sideways: Bool { phone && wide }

    /// The tabs stand in the panel, over what they switch. Elsewhere they are a bar of their own, under a thumb.
    var tabsInPanel: Bool { wide && !phone }

    static let gap: CGFloat = 8
    static let tabs: CGFloat = 60 + gap         // the tab bar and the space under it, on an upright screen
    static let card: CGFloat = 320              // a card beside the map

    /// How wide the panel beside the map is, from what was last chosen by dragging its edge.
    /// While typing on a phone on its side the keyboard hides most of the map, so the panel takes all but the map's buttons.
    func sidebar(normal: Double, low narrow: Double) -> CGFloat {
        if sideways, typing { return size.width - 72 }
        return low ? min(max(narrow, 310), size.width * 0.45) : min(max(normal, 340), min(680, size.width * 0.42))      // the map always has the bigger half
    }
    /// How high the panel under the map is. While typing it takes all there is above the keyboard.
    func sheet(tall: Bool, bigText: Bool = false) -> CGFloat {
        if typing { return max(120, size.height - keyboard - Self.gap) }
        return min(size.height * (tall ? 0.82 : bigText ? 0.64 : 0.42), size.height - Self.tabs - Self.gap)
    }
    /// The most a card may take, so the map's buttons stay reachable.
    /// With very large text a card would always take it all, so it stops where the panel does and scrolls.
    /// Where a card and the panel under the map are both up (a small iPad held upright), it also stops over the panel: `sheet`.
    func cardRoom(bigText: Bool = false, sheet: CGFloat = 0) -> CGFloat {
        if !wide, !phone { return size.height - 60 - Self.tabs - 2 * Self.gap - (sheet > 0 ? sheet + Self.gap : 0) }
        let most = sideways ? size.height - 2 * Self.gap : wide ? size.height - 60 - (low ? 66 : 92) - Self.gap : size.height - Self.tabs - 2 * Self.gap - 60
        return bigText && !sideways ? min(most, size.height * (wide ? 0.5 : 0.64)) : most
    }
    /// The space under a card that sits over the tab bar, and over the panel under the map when that's up.
    /// While typing the panel fills what's left above the keyboard: asking for more would push it down behind the keys, and the question with it.
    func overPanel(_ up: Bool) -> CGFloat {
        if sideways { return Self.gap }
        if typing { return min(size.height - keyboard, Self.gap) }
        return (wide ? 12 : Self.tabs) + (up && !wide ? sheet(tall: false) + Self.gap : 0) + Self.gap
    }
    /// How wide each tab can be.
    func tab(_ n: Int, beside: CGFloat) -> CGFloat { min(88, (size.width - beside - 2 * Self.gap - 8) / CGFloat(max(1, n))) }

    /// How much of that the whole island can do without: it's round, so the map's buttons fit in its corners.
    var slack: EdgeInsets { EdgeInsets(top: low && wide ? 12 : 48, leading: 16, bottom: wide ? phone ? 62 : 20 : 20, trailing: 54) }

    /// What covers the map, from the edges of the safe area: `side` is the panel or card beside it (0 for none),
    /// `sheet` the panel under it, `card` whatever sits over the tab bar, `high` a place's card in the top corner,
    /// `title` whether the name of what's shown stands over the top of the map.
    func covered(side: CGFloat, sheet: CGFloat, card: CGFloat, high: CGFloat = 0, title: Bool = false) -> EdgeInsets {
        var e: EdgeInsets
        if wide { e = EdgeInsets(top: low && !title ? 24 : 60, leading: side > 0 ? side + 36 : 30, bottom: (phone ? 78 : 36) + (card > 0 ? card + Self.gap : 0), trailing: 70) } else {
            let over = max(sheet, card)
            e = EdgeInsets(top: 60, leading: 24, bottom: Self.tabs + (over > 0 ? over + Self.gap : 0) + 24, trailing: 62)      // clear of the map's buttons
        }
        // the map keeps to whichever side of the corner card has the most room
        if high > 0 {
            let beside = size.width - e.leading - Self.card - e.trailing, under = size.height - e.top - high - e.bottom
            if beside >= 300 || beside * 1.3 >= under { e.leading += Self.card } else { e.top += high + Self.gap }
        }
        return e
    }
}
