import Foundation
import Testing
@testable import Trekk

/// All data here is synthetic.
@Suite("PagerMath")
struct PagerMathTests {
    @Test func mapsTouchPositionToPage() {
        // 4 pages on a 100pt track: each page owns 25pt.
        #expect(PagerMath.page(atX: 0, width: 100, count: 4) == 0)
        #expect(PagerMath.page(atX: 24.9, width: 100, count: 4) == 0)
        #expect(PagerMath.page(atX: 25, width: 100, count: 4) == 1)
        #expect(PagerMath.page(atX: 99, width: 100, count: 4) == 3)
    }

    @Test func clampsOutsideTheTrackAndHandlesDegenerateInput() {
        #expect(PagerMath.page(atX: -30, width: 100, count: 4) == 0)
        #expect(PagerMath.page(atX: 250, width: 100, count: 4) == 3)
        #expect(PagerMath.page(atX: 10, width: 0, count: 4) == 0)
        #expect(PagerMath.page(atX: 10, width: 100, count: 0) == 0)
    }

    /// Taking hold of a moving card starts from where it is on screen.
    @Test func settlingCardsAreFollowed() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let settle = DeckSettle(from: 0.4, to: 1, velocity: 0, start: start)
        #expect(abs(settle.position(at: start) - 0.4) < 0.001)
        let early = settle.position(at: start + 0.08), later = settle.position(at: start + 0.16)
        #expect(0.4 < early && early < later && later < 1.1)
        #expect(settle.position(at: start + 5) == 1)
    }

    @Test func aSwipeMovesOneCardOrNone() {
        #expect(DeckSettle.step(from: 0, to: 0.2, projected: 0.9) == 1)
        #expect(DeckSettle.step(from: 0, to: -0.2, projected: -0.9) == -1)
        #expect(DeckSettle.step(from: 0, to: 0.08, projected: 0.1) == 0)
        // Pulled far, then flicked back.
        #expect(DeckSettle.step(from: 0, to: 0.4, projected: -0.8) == 0)
        // A second swipe while the first is still settling.
        #expect(DeckSettle.step(from: -0.6, to: -0.05, projected: 1.1) == 1)
    }
}
