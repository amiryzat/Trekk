import Testing
@testable import Trekk

struct NumberRollTests {
    private func still(_ text: String) -> NumberRoll.Look { NumberRoll.still(text, offsets: (0...text.count).map(Double.init)) }

    @Test func endsOnTheNewNumberAlsoWhenInterrupted() throws {
        for (a, b) in [("RM151.90", "RM1,775.28"), ("-RM1,304.49", "+RM3,165.04"), ("53% · 4 entries", "8% · 1 entry")] {
            let roll = try #require(NumberRoll(from: still(a), to: still(b)))
            #expect(roll.look(at: 0).width == Double(a.count) && roll.look(at: 1).pieces == still(b).pieces)
            let back = try #require(NumberRoll(from: roll.look(at: 0.3), to: still(a)))
            #expect(back.look(at: 1).pieces == still(a).pieces)
        }
        #expect(NumberRoll(from: still("RM ••••"), to: still("RM1.00")) == nil)
        #expect(NumberRoll(from: still("RM1.00"), to: still("RM1.00")) == nil)
    }

    @Test func turnsUpWhenItGrowsAndDownWhenItShrinks() throws {
        #expect(NumberRoll.stop(from: 8, at: 2, direction: 1) == 12)
        #expect(NumberRoll.stop(from: 2, at: 8, direction: -1) == -2)
        #expect(NumberRoll.stop(from: 5, at: 5, direction: 1) == 5)
        #expect(still("-RM1,304.4").values == [-130_440])
        // Below zero it goes by the digits: the 2 turns up to the 3, not down through 1 and 0.
        let wheel = try #require(NumberRoll(from: still("-RM220.00"), to: still("-RM300.00"))?.look(at: 0.1).pieces.compactMap(\.wheel).last)
        #expect(wheel > 2 && wheel < 3)
    }
}
