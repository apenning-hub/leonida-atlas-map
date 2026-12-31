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
            XCTAssertLessThan(p.covered(side: 0, sheet: 0, card: p.cardRoom).bottom, s.height)
        }
        let p = ScreenPlan(size: iPhoneSide), side = p.sidebar(normal: 460, low: 350)
        XCTAssertGreaterThan(p.size.width - p.covered(side: side, sheet: 0, card: 0).leading - 70, 250, "enough map left beside the panel")
    }

    func testTabBarFits() {
        for w in [320.0, 375, 390, 402, 440] {
            let p = ScreenPlan(size: CGSize(width: w, height: 700))
            XCTAssertLessThanOrEqual(5 * p.tab(5, beside: 0) + 8 + 10 + 60 + 2 * ScreenPlan.gap, w + 0.01)
        }
        let p = ScreenPlan(size: iPhoneSide), side = p.sidebar(normal: 460, low: 350)
        XCTAssertLessThanOrEqual(side + 5 * p.tab(5, beside: side + 16) + 78, iPhoneSide.width)
    }
}
