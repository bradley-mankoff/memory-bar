import XCTest
import MemoryCore

/// The redraw rule at the seam MemoryStore crosses: the menu bar item is
/// redrawn only when the Bar label's text or colour differs from what is
/// shown, because each redraw costs about 35 to 40 milliseconds per display.
final class DisplayedBarLabelTests: XCTestCase {
    func testTheFirstBarLabelIsReportedChanged() {
        var shown = DisplayedBarLabel()

        let changed = shown.update(text: "47G \u{00B7} 46%", color: .green)

        XCTAssertTrue(changed)
    }

    func testTheSameTextAndColorAgainIsReportedUnchanged() {
        var shown = DisplayedBarLabel()
        _ = shown.update(text: "47G \u{00B7} 46%", color: .green)

        let changed = shown.update(text: "47G \u{00B7} 46%", color: .green)

        XCTAssertFalse(changed)
    }

    func testDifferentTextIsReportedChanged() {
        var shown = DisplayedBarLabel()
        _ = shown.update(text: "47G \u{00B7} 46%", color: .green)

        let changed = shown.update(text: "48G \u{00B7} 46%", color: .green)

        XCTAssertTrue(changed)
    }

    func testDifferentColorIsReportedChanged() {
        var shown = DisplayedBarLabel()
        _ = shown.update(text: "47G \u{00B7} 46%", color: .green)

        let changed = shown.update(text: "47G \u{00B7} 46%", color: .yellow)

        XCTAssertTrue(changed)
    }
}
