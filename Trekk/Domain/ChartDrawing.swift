import Foundation

/// How a chart draws itself when its page has opened. Ported to Kotlin under the same name.
enum ChartDrawing {
    /// Seconds for the page to open before anything is drawn, and then for the whole chart.
    static let wait = 0.35, time = 0.9

    /// How much of bar `i` of `count` stands at `at` (0 to 1). One starts after the other, and each slows down at its height.
    static func bar(_ i: Int, of count: Int, at: Double) -> Double {
        let left = 1 - min(max((at - 0.5 * Double(i) / Double(max(count - 1, 1))) / 0.5, 0), 1)
        return 1 - left * left * left
    }

    /// How far a line has come, from left to right.
    static func line(at: Double) -> Double { let p = min(max(at / 0.85, 0), 1); return p * p * (3 - 2 * p) }

    /// Seconds for a line to become another one: Home's spending trend between week, month and year.
    static let change = 0.65

    /// How far a point is on the way to its new height. The left ones (`place` 0) go first, the right ones (`place` 1) last.
    static func point(_ place: Double, at: Double) -> Double {
        let left = 1 - min(max((at - 0.4 * place) / 0.6, 0), 1)
        return 1 - left * left * left
    }

    /// The size of the dot at the end of the line, which comes last.
    static func dot(at: Double) -> Double { min(max((at - 0.75) / 0.25, 0), 1) }
}
