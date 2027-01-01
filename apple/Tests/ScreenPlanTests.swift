import XCTest
import SwiftUI

/// The layout on real screens: sizes inside the safe area.
final class ScreenPlanTests: XCTestCase {
    private let iPhone = CGSize(width: 402, height: 778), iPhoneSide = CGSize(width: 750, height: 382), small = CGSize(width: 375, height: 647)
    private let mini = CGSize(width: 744, height: 1089), miniSide = CGSize(width: 1133, height: 700), big = CGSize(width: 1032, height: 1332)

    func testWhoGetsASidebar() {
        XCTAssertFalse(ScreenPlan(size: iPhone).wide); XCTAssertFalse(ScreenPlan(size: small).wide); XCTAssertFalse(ScreenPlan(size: mini).wide)
        XCTAssertTrue(ScreenPlan(size: iPhoneSide).wide, "a sheet on a phone on its side would be 180 points high")
        XCTAssertTrue(ScreenPlan(size: miniSide).wide); XCTAssertTrue(ScreenPlan(size: big).wide)
    }

    func testOneThingAtATimeOnlyOnPhones() {
        for s in [iPhone, iPhoneSide, small] { XCTAssertTrue(ScreenPlan(size: s).phone) }
        for s in [mini, miniSide, big] { XCTAssertFalse(ScreenPlan(size: s).phone) }
        XCTAssertFalse(ScreenPlan(size: CGSize(width: 820, height: 460), touch: false).phone, "never on a Mac")
        XCTAssertTrue(ScreenPlan(size: iPhone).stacked); XCTAssertFalse(ScreenPlan(size: iPhoneSide).stacked)
    }

    /// The keyboard must not turn an iPad into a small one, or leave a phone's search with no room for results.
    func testKeyboard() {
        let up = ScreenPlan(size: big, keyboard: 420)
        XCTAssertEqual(up.low, ScreenPlan(size: big).low); XCTAssertEqual(up.wide, true); XCTAssertTrue(up.typing)
        for s in [iPhone, small] {
            let p = ScreenPlan(size: s, keyboard: 300)
            XCTAssertLessThanOrEqual(p.sheet(tall: false), s.height - 300); XCTAssertGreaterThan(p.sheet(tall: false), 330)
        }
        XCTAssertFalse(ScreenPlan(size: big, keyboard: 60).typing, "the bar above a hardware keyboard")
    }

    /// What's framed on the map has to land between the top and whatever covers the bottom.
    func testCoveredMatchesWhatIsDrawn() {
        for s in [iPhone, small, mini] {
            let p = ScreenPlan(size: s)
            for tall in [false, true] {
                let h = p.sheet(tall: tall)
                XCTAssertLessThanOrEqual(h + ScreenPlan.tabs + ScreenPlan.gap, s.height + 0.01, "the sheet fits over the tab bar")
                XCTAssertGreaterThanOrEqual(p.covered(side: 0, sheet: h, card: 0).bottom, h + ScreenPlan.tabs + ScreenPlan.gap)
            }
            XCTAssertGreaterThan(p.covered(side: 0, sheet: 0, card: 230).bottom, p.covered(side: 0, sheet: 0, card: 0).bottom + 200)
            XCTAssertLessThan(p.covered(side: 0, sheet: 0, card: p.cardRoom()).bottom, s.height)
            if p.stacked { XCTAssertLessThan(p.cardRoom(bigText: true), s.height * 0.65, "very large text leaves a third of the map") }
        }
        let p = ScreenPlan(size: iPhoneSide), side = p.sidebar(normal: 460, low: 350)
        XCTAssertGreaterThan(p.size.width - p.covered(side: side, sheet: 0, card: 0).leading - 70, 250, "enough map left beside the panel")
    }

    /// A place's card in the corner never leaves its own pin without room.
    func testCornerCardLeavesRoomForItsPin() {
        for (s, side, sheet) in [(big, 460.0, 0.0), (CGSize(width: 1376, height: 988), 460, 0), (miniSide, 350, 0), (mini, 0, 520)] {
            let p = ScreenPlan(size: s)
            XCTAssertLessThanOrEqual(p.cardRoom(), s.height - ScreenPlan.tabs - 60, "a long card stops over the tab bar")
            for high in [280.0, 460] {
                let e = p.covered(side: side, sheet: sheet, card: 0, high: high)
                XCTAssertGreaterThan(s.width - e.leading - e.trailing, 200, "\(s) \(high)"); XCTAssertGreaterThan(s.height - e.top - e.bottom, 200, "\(s) \(high)")
                XCTAssertTrue(e.leading >= side + ScreenPlan.card || e.top >= high, "clear of the card")
            }
        }
    }

    /// On a small iPad held upright the card and the panel are up together: the card's buttons must not end up behind the panel.
    func testCardStopsOverThePanel() {
        let p = ScreenPlan(size: mini)
        for big in [false, true] {
            let sheet = p.sheet(tall: false, bigText: big), room = p.cardRoom(bigText: big, sheet: sheet)
            XCTAssertLessThanOrEqual(60 + room, mini.height - ScreenPlan.tabs - ScreenPlan.gap - sheet); XCTAssertGreaterThan(room, 200)
        }
        XCTAssertGreaterThan(p.cardRoom(), 800, "all the way down when the panel is away")
    }

    /// On a phone on its side the tab bar stands next to a card, not on top of it.
    func testTabBarFitsBesideACardOnItsSide() {
        for s in [iPhoneSide, CGSize(width: 667, height: 375)] {
            let p = ScreenPlan(size: s); XCTAssertTrue(p.sideways)
            let tab = p.tab(4, beside: ScreenPlan.card + 16)
            XCTAssertLessThanOrEqual(ScreenPlan.card + 16 + 4 * tab + 8, s.width); XCTAssertGreaterThanOrEqual(tab, 44, "still a finger wide")
        }
        XCTAssertFalse(ScreenPlan(size: iPhone).sideways); XCTAssertFalse(ScreenPlan(size: miniSide).sideways)
    }

    func testTabBarFits() {
        for w in [320.0, 375, 390, 402, 440] {
            let p = ScreenPlan(size: CGSize(width: w, height: 700))
            XCTAssertLessThanOrEqual(4 * p.tab(4, beside: 0) + 8 + 2 * ScreenPlan.gap, w + 0.01)
        }
        let p = ScreenPlan(size: iPhoneSide), side = p.sidebar(normal: 460, low: 350)
        XCTAssertLessThanOrEqual(side + 4 * p.tab(4, beside: side + 16) + 8, iPhoneSide.width)
    }

    /// The map is what it's about: it keeps more than half of any screen with the panel beside it.
    func testTheMapHasTheBiggerHalf() {
        for s in [CGSize(width: 834, height: 1150), miniSide, big, CGSize(width: 820, height: 600), CGSize(width: 1400, height: 900)] {
            XCTAssertLessThan(ScreenPlan(size: s, touch: s.height != 600 && s.height != 900).sidebar(normal: 680, low: 510), s.width / 2, "\(s)")
        }
        XCTAssertTrue(ScreenPlan(size: big).tabsInPanel); XCTAssertFalse(ScreenPlan(size: iPhoneSide).tabsInPanel); XCTAssertFalse(ScreenPlan(size: mini).tabsInPanel)
    }

    /// A question is asked before it's searched for; a name isn't.
    func testWhatReadsLikeAQuestion() {
        for q in ["where are the gun shops", "nearest hospital", "what’s left?", "murals?", "How far is Hamlet"] { XCTAssertTrue(TextUtil.reads(q), q) }
        for q in ["gun", "ammu-nation", "Key Lento", "vice beach hospital", "route", ""] { XCTAssertFalse(TextUtil.reads(q), q) }
    }

    /// On a phone on its side the keyboard leaves about 170 points: the panel takes all but the map's buttons, and its results get the lot.
    func testTypingOnItsSide() {
        for s in [iPhoneSide, CGSize(width: 667, height: 375)] {
            let p = ScreenPlan(size: s, keyboard: 210)
            XCTAssertGreaterThan(p.sidebar(normal: 460, low: 350), s.width * 0.85); XCTAssertLessThanOrEqual(p.sidebar(normal: 460, low: 350) + 2 * ScreenPlan.gap + 54, s.width, "the map's buttons stay in reach")
            XCTAssertEqual(ScreenPlan(size: s).sidebar(normal: 460, low: 350), min(350, s.width * 0.45))
        }
        XCTAssertEqual(ScreenPlan(size: miniSide, keyboard: 400).sidebar(normal: 460, low: 350), 350, "an iPad's map stays where it is")
    }

    /// Pins that are framed keep clear of the map's buttons down the side and the name of what's shown along the top.
    func testFramedPinsKeepClearOfButtonsAndTitle() {
        for s in [iPhone, small, mini, iPhoneSide, miniSide, big] {
            let p = ScreenPlan(size: s)
            XCTAssertGreaterThanOrEqual(p.covered(side: 0, sheet: 0, card: 0).trailing, 60, "\(s)")
            XCTAssertGreaterThanOrEqual(p.covered(side: 0, sheet: 0, card: 0, title: true).top, 60, "\(s)")
        }
        XCTAssertLessThan(ScreenPlan(size: iPhoneSide).covered(side: 0, sheet: 0, card: 0).top, 30, "no title, no margin")
    }

    /// Nothing over the map may ask for more height than there is, or everything slides down behind the keyboard.
    func testTheQuestionStaysOverTheKeyboard() {
        for s in [iPhone, small, mini, iPhoneSide, miniSide, big] {
            for keys: CGFloat in [0, 210, 301, 420] where keys < s.height - 100 {
                let p = ScreenPlan(size: s, keyboard: keys)
                if keys > 100 || !p.phone { XCTAssertLessThanOrEqual(p.overPanel(true), s.height - keys, "\(s) with \(keys) of keyboard") }
                if !p.wide { XCTAssertLessThanOrEqual(p.sheet(tall: false) + ScreenPlan.gap, s.height - keys) }
            }
        }
        XCTAssertGreaterThan(ScreenPlan(size: mini).overPanel(true), ScreenPlan(size: mini).sheet(tall: false) + ScreenPlan.tabs, "a card stands clear over the panel")
    }
}
