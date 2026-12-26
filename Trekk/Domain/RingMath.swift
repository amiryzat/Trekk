import Foundation

/// The ring of categories: which part a finger is on, and its colours. Ported to Kotlin under the same name.
enum RingMath {
    /// The part under a finger, which is `x` and `y` radii from the middle. Nil in the hole and outside the ring.
    static func part(x: Double, y: Double, of amounts: [Int]) -> Int? {
        let total = amounts.reduce(0, +), far = (x * x + y * y).squareRoot()
        guard total > 0, far > 0.5, far < 1.2 else { return nil }
        // Clockwise from the top, from 0 to 1.
        let turn = atan2(x, -y) / (2 * .pi), at = (turn < 0 ? turn + 1 : turn) * Double(total)
        var end = 0
        for (i, amount) in amounts.enumerated() {
            end += amount
            if at < Double(end) { return i }
        }
        return amounts.count - 1
    }

    /// A category's colour, only as dark as it must be to stand out from a white card.
    static func onWhite(_ hex: Int) -> Int {
        func light(_ value: Int) -> Double {
            let v = Double(value) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        for part in stride(from: 100, through: 4, by: -4) {
            let (r, g, b) = ((hex >> 16 & 255) * part / 100, (hex >> 8 & 255) * part / 100, (hex & 255) * part / 100)
            if 1.05 / (0.2126 * light(r) + 0.7152 * light(g) + 0.0722 * light(b) + 0.05) >= 3.4 { return r << 16 | g << 8 | b }
        }
        return 0
    }
}
