import CoreGraphics
import Testing
@testable import Trekk

@Suite("Title of a scrolling page") struct TitleFadeTests {
    /// A normal title and one in the largest text.
    @Test(arguments: [52.0, 90.0]) func neverBothAndNeverStuck(height: Double) {
        let height = CGFloat(height)
        #expect(TitleFade.large(0, height: height) == 1 && TitleFade.compact(0, height: height) == 0)
        for y in [height, height + 1, 200, 10_000] {
            #expect(TitleFade.large(y, height: height) == 0 && TitleFade.compact(y, height: height) == 1)
        }
        for step in 0...200 {
            let y = CGFloat(step) / 2
            #expect(TitleFade.large(y, height: height) == 0 || TitleFade.compact(y, height: height) == 0)
        }
    }

    @Test func comesToRestAtOneEnd() {
        #expect([-30, 0, 10, 25].map { TitleFade.rest($0, height: 52) } == [-30, 0, 0, 0])
        #expect([26, 51, 52, 300].map { TitleFade.rest($0, height: 52) } == [52, 52, 52, 300])
    }
}
