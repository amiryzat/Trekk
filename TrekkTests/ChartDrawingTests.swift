import Testing
@testable import Trekk

struct ChartDrawingTests {
    @Test func startsEmptyEndsWholeAndNeverGoesBack() {
        for count in [1, 2, 31] {
            for i in 0..<count {
                let steps = (0...100).map { ChartDrawing.bar(i, of: count, at: Double($0) / 100) }
                #expect(steps.first == 0 && steps.last == 1)
                #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 })
            }
        }
        #expect(ChartDrawing.bar(0, of: 31, at: 0.3) > ChartDrawing.bar(20, of: 31, at: 0.3))
        for place in [0, 0.5, 1] {
            let steps = (0...100).map { ChartDrawing.point(place, at: Double($0) / 100) }
            #expect(steps.first == 0 && steps.last == 1 && zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 })
        }
        #expect(ChartDrawing.line(at: 0) == 0 && ChartDrawing.line(at: 1) == 1)
        #expect(ChartDrawing.dot(at: 0.75) == 0 && ChartDrawing.dot(at: 1) == 1)
    }
}
