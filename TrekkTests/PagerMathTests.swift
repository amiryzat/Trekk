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
}
