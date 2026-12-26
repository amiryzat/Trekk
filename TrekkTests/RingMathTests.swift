import Testing
@testable import Trekk

struct RingMathTests {
    @Test func aFingerIsOnThePartItTouches() {
        let amounts = [50, 25, 25]  // the right half, then the lower left and the upper left quarter
        #expect(RingMath.part(x: 0.8, y: 0, of: amounts) == 0 && RingMath.part(x: 0.01, y: 0.8, of: amounts) == 0)
        #expect(RingMath.part(x: -0.5, y: 0.6, of: amounts) == 1)
        #expect(RingMath.part(x: -0.01, y: -0.8, of: amounts) == 2)
        #expect(RingMath.part(x: 0.2, y: 0.2, of: amounts) == nil && RingMath.part(x: 1, y: 1, of: amounts) == nil)
        #expect(RingMath.part(x: 0.8, y: 0, of: []) == nil)
    }

    @Test func coloursOnWhiteStayAsTheyAreWhenTheyCan() {
        #expect(RingMath.onWhite(0x7C3AED) == 0x7C3AED)
        #expect(RingMath.onWhite(0xFACC15) != 0xFACC15 && RingMath.onWhite(0) == 0)
    }
}
