import Foundation

/// How a text with numbers turns into the next one: every digit is a wheel that turns through the digits in between, up when
/// the number grows and down when it shrinks, while the signs and words beside it slide along. Ported to Kotlin under the same name.
struct NumberRoll {
    /// Seconds for the whole turn.
    static let time = 0.9

    /// One digit, or the characters between them.
    struct Piece: Equatable {
        let key: String
        /// The number it belongs to, counted from the left.
        let run: Int
        /// Empty for a digit.
        var text: String
        var x: Double
        var alpha = 1.0
        /// Where a digit's wheel stands: 3.5 is halfway between 3 and 4, and 12 shows 2.
        var wheel: Double?
    }

    /// What is on screen at one moment.
    struct Look {
        var pieces: [Piece] = []
        var width: Double
        /// Each number without its point, only to tell which way it goes.
        var values: [Int] = []
    }

    let goal: Look
    private let start: Look
    private let moves: [(from: Piece, to: Piece)]

    /// Nil when there is nothing to turn: a text without a number simply changes.
    init?(from start: Look, to goal: Look) {
        guard !start.values.isEmpty, !goal.values.isEmpty, start.pieces != goal.pieces else { return nil }
        let old = Dictionary(start.pieces.map { ($0.key, $0) }) { first, _ in first }
        let new = Dictionary(goal.pieces.map { ($0.key, $0) }) { first, _ in first }
        func turned(_ wheel: Double?, to digit: Double, _ run: Int) -> Double {
            let before = run < start.values.count ? start.values[run] : 0, after = run < goal.values.count ? goal.values[run] : 0
            return Self.stop(from: wheel ?? 0, at: digit, direction: (abs(after) - abs(before)).signum())  // or -220 goes almost all the way round to -300
        }
        var moves: [(from: Piece, to: Piece)] = []
        // From right to left: a new piece comes out from under the one beside it, and an old one goes there.
        var beside = start.width
        for var to in goal.pieces.reversed() {
            var from = old[to.key] ?? to
            if old[to.key] == nil { (from.x, from.alpha, from.wheel) = (beside, 0, to.wheel.map { _ in 0 }) }
            beside = from.x
            from.text = to.text  // words change at once, or both are read through each other
            to.wheel = to.wheel.map { turned(from.wheel, to: $0, to.run) }
            moves.append((from, to))
        }
        beside = goal.width
        for from in start.pieces.reversed() {
            if let to = new[from.key] { beside = to.x; continue }
            var to = from
            (to.x, to.alpha, to.wheel) = (beside, 0, from.wheel.map { turned($0, to: 0, from.run) })
            moves.append((from, to))
        }
        (self.start, self.goal, self.moves) = (start, goal, moves)
    }

    /// `at` goes evenly from 0 to 1.
    func look(at: Double) -> Look {
        guard at < 1 else { return goal }
        let moved = Self.moved(at: at), faded = Self.faded(at: at)
        func between(_ a: Double, _ b: Double, _ part: Double) -> Double { a + (b - a) * part }
        return Look(pieces: moves.map { from, to in
            var piece = from
            piece.x = between(from.x, to.x, moved)
            piece.alpha = between(from.alpha, to.alpha, faded)
            piece.wheel = from.wheel.map { between($0, to.wheel ?? $0, moved) }
            return piece
        }, width: between(start.width, goal.width, moved), values: goal.values)
    }

    /// A spring without a bounce: quick at first, then slowly into place.
    static func moved(at: Double) -> Double { at >= 1 ? 1 : 1 - (1 + 9.3 * max(at, 0)) * exp(-9.3 * max(at, 0)) }

    /// Colours and what comes or goes are done halfway.
    static func faded(at: Double) -> Double { let left = 1 - min(max(at * 2, 0), 1); return 1 - left * left }

    /// Where a wheel comes to rest on `digit`. One that is nearly there, because it was interrupted, doesn't go all the way round.
    static func stop(from wheel: Double, at digit: Double, direction: Int) -> Double {
        let turn = (digit - wheel).truncatingRemainder(dividingBy: 10), up = turn < 0 ? turn + 10 : turn
        if up < 0.5 || up > 9.5 || direction == 0 { return wheel + (up < 5 ? up : up - 10) }
        return wheel + (direction > 0 ? up : up - 10)
    }

    /// A text at rest. `offsets`: where each character starts, and where the last one ends.
    static func still(_ text: String, offsets: [Double]) -> Look {
        let characters = Array(text)
        func isDigit(_ i: Int) -> Bool { i < characters.count && ("0"..."9").contains(characters[i]) }
        var look = Look(width: offsets.last ?? 0), i = 0, isNegative = false
        while i < characters.count {
            let run = look.values.count
            if isDigit(i) {
                var end = i
                while isDigit(end) || (end < characters.count && ",.".contains(characters[end]) && isDigit(end + 1)) { end += 1 }
                let point = (i..<end).last { characters[$0] == "." } ?? end
                // Counted from the point, so that the ones stay the ones when the number gets longer.
                var place = (i..<point).count { isDigit($0) }, value = 0, decimals = 0
                for k in i..<end {
                    if isDigit(k) {
                        place -= 1
                        let digit = characters[k].wholeNumberValue ?? 0
                        look.pieces.append(Piece(key: "\(run)d\(place)", run: run, text: "", x: offsets[k], wheel: Double(digit)))
                        if k > point { decimals += 1 }
                        if decimals <= 2, value < 1_000_000_000_000_000 { value = value * 10 + digit }
                    } else {
                        look.pieces.append(Piece(key: "\(run)\(characters[k])\(place)", run: run, text: String(characters[k]), x: offsets[k]))
                    }
                }
                for _ in min(decimals, 2)..<2 { value *= 10 }
                look.values.append(isNegative ? -value : value)
                isNegative = false
                i = end
            } else {
                // Words, with each sign on its own: "-RM" becomes "+RM" and only the sign changes.
                var words = 0, signs = 0
                while i < characters.count, !isDigit(i) {
                    let first = i, isSign = "+-−".contains(characters[i])
                    if isSign { isNegative = characters[i] != "+" }
                    i += 1
                    while !isSign, i < characters.count, !isDigit(i), !"+-−".contains(characters[i]) { i += 1 }
                    let text = String(characters[first..<i])
                    if text.contains(" ") { isNegative = false }
                    look.pieces.append(Piece(key: isSign ? "\(run)s\(signs)\(text)" : "\(run)w\(words)", run: run, text: text, x: offsets[first]))
                    if isSign { signs += 1 } else { words += 1 }
                }
            }
        }
        return look
    }
}
