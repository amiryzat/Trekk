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

    /// The middle of every dot and of the plus belongs to its own page, whichever dot is the wide one.
    @Test func everyDotChoosesItsOwnPage() {
        for count in 2...13 {
            for current in 0..<count {
                var x: CGFloat = 0
                for page in 0..<count {
                    let width: CGFloat = page == count - 1 ? 13 : page == current ? 18 : 6
                    #expect(PagerMath.page(atX: x + width / 2, current: current, count: count) == page)
                    x += width + 7
                }
                #expect(PagerMath.page(atX: -14, current: current, count: count) == 0)
                #expect(PagerMath.page(atX: x + 14, current: current, count: count) == count - 1)
            }
        }
    }

    /// The dots move when another one becomes the wide one. A finger that stays where it is must not change the card again.
    @Test func aStillFingerKeepsItsCard() {
        for count in 2...13 {
            // The row is centred and 6 pt further left while a dot is the wide one instead of the plus.
            func start(_ current: Int) -> CGFloat { current == count - 1 ? 6 : 0 }
            for current in 0..<count {
                for finger in stride(from: -14, through: CGFloat(count) * 13 + 26, by: 0.5) {
                    let page = PagerMath.page(atX: finger - start(current), current: current, count: count)
                    #expect(PagerMath.page(atX: finger - start(page), current: page, count: count) == page)
                }
            }
        }
    }

    /// Taking hold of a moving card starts from where it is on screen.
    @Test func settlingCardsAreFollowed() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let settle = DeckSettle(from: 0.4, to: 1, speed: 0, start: start)
        #expect(abs(settle.position(at: start) - 0.4) < 0.001)
        let early = settle.position(at: start + 0.08), later = settle.position(at: start + 0.16)
        #expect(0.4 < early && early < later && later < 1.1)
        #expect(settle.position(at: start + 5) == 1)
    }

    /// Tapping on while the cards still move: the new spring takes over their place and speed.
    @Test func aSecondMoveKeepsTheSpeed() {
        let start = Date(timeIntervalSinceReferenceDate: 0), tap = start + 0.1
        let first = DeckSettle(from: 0, to: 1, speed: 3, start: start)
        #expect(abs(first.speed(at: start) - 3) < 0.01)
        let second = DeckSettle(from: first.position(at: tap), to: 2, speed: first.speed(at: tap), start: tap)
        #expect(abs(second.position(at: tap) - first.position(at: tap)) < 0.001)
        #expect(abs(second.speed(at: tap) - first.speed(at: tap)) < 0.01)
        #expect(second.position(at: tap + 5) == 2)
    }

    /// At the moment of the catch, the cards must be drawn where they were.
    @Test func catchingNeverMovesTheCards() {
        // On the way back from an edge pull.
        for shown in [-0.2, -0.05, 0, 0.1] as [CGFloat] {
            #expect(abs(DeckSettle.give(for: DeckSettle.pull(for: shown)) - shown) < 0.0001)
        }
        // Caught half way from the side without a card: not an edge pull.
        #expect(!DeckSettle.pullsEdge(-0.5, from: -0.5, already: false))
        #expect(DeckSettle.held(-0.5, from: -0.5) == -0.5)
        // At rest, or in the last tiny overshoot, a pull there does move the edge.
        #expect(DeckSettle.pullsEdge(-0.3, from: 0, already: false))
        #expect(DeckSettle.pullsEdge(-0.3, from: -0.003, already: false))
        // Several quick taps: more than one card behind.
        #expect(DeckSettle.held(-1.3, from: -1.3) == -1.3)
        #expect(DeckSettle.held(-1.6, from: -0.2) == -1)
    }

    @Test func aSwipeMovesOneCardOrNone() {
        // Flicked before it moved.
        #expect(DeckSettle.step(from: 0, to: 0, projected: 0.5) == 1)
        #expect(DeckSettle.step(from: 0, to: 0, projected: -0.5) == -1)
        #expect(DeckSettle.step(from: 0, to: 0.2, projected: 0.9) == 1)
        #expect(DeckSettle.step(from: 0, to: -0.2, projected: -0.9) == -1)
        #expect(DeckSettle.step(from: 0, to: 0.08, projected: 0.1) == 0)
        // Pulled far, then flicked back.
        #expect(DeckSettle.step(from: 0, to: 0.4, projected: -0.8) == 0)
        // A second swipe while the first is still settling.
        #expect(DeckSettle.step(from: -0.6, to: -0.05, projected: 1.1) == 1)
    }
}
