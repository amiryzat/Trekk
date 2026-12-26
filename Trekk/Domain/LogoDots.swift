import Foundation

/// The moving logo of the sign-in page: small dashes drift in a round swirl, gather into the Trekk logo and drift apart
/// again. Everything follows from the time, so nothing is stored between frames. Ported to Kotlin; change both.
struct LogoDots {
    /// Position from -1 to 1 in both directions, y downwards. `angle` in radians, `length` in the same unit.
    struct Dash: Equatable { var x, y, angle, length, alpha: Double }

    /// One round: swirl, gather, logo, scatter.
    static let gatherAt = 0.5, scatterAt = 4.6, move = 1.7, round = 6.6
    /// How much of the page the logo itself takes.
    static let logoSize = 0.64
    static let shared = LogoDots()

    private struct Dot { var logoX, logoY, radius, turn, bend, jitter, side: Double }
    private let dots: [Dot]
    var count: Int { dots.count }

    init(cells: Int = 30) {
        var logo: [(x: Double, y: Double)] = []
        for row in 0..<cells {
            for column in 0..<cells {
                let x = (Double(column) + 0.5) / Double(cells), y = (Double(row) + 0.5) / Double(cells)
                if Self.isLogo(x, y) { logo.append((x * 2 - 1, y * 2 - 1)) }
            }
        }
        // Outermost first, each to the nearest free place in the swirl, so the dashes don't all cross the middle.
        logo.sort { ($0.x * $0.x + $0.y * $0.y, $0.x, $0.y) > ($1.x * $1.x + $1.y * $1.y, $1.x, $1.y) }
        let golden = Double.pi * (3 - 5.0.squareRoot())
        var places = logo.indices.map { i in (radius: ((Double(i) + 0.5) / Double(logo.count)).squareRoot(), turn: Double(i) * golden) }
        dots = logo.enumerated().map { i, point in
            let nearest = places.indices.min { a, b in
                func away(_ p: (radius: Double, turn: Double)) -> Double {
                    let dx = p.radius * cos(p.turn) - point.x, dy = p.radius * sin(p.turn) - point.y
                    return dx * dx + dy * dy
                }
                return away(places[a]) < away(places[b])
            }!
            let place = places.remove(at: nearest)
            // The shortest way to turn a dash: it looks the same after half a turn.
            let bend = (-Double.pi / 4 - (place.turn + .pi / 2)).remainder(dividingBy: .pi)
            let noise = sin(Double(i) * 12.9898) * 43758.5453
            let jitter = noise - noise.rounded(.down)
            return Dot(logoX: point.x * Self.logoSize, logoY: point.y * Self.logoSize, radius: place.radius * 0.95,
                       turn: place.turn, bend: bend, jitter: jitter, side: i.isMultiple(of: 2) ? 1 : -1)
        }
    }

    /// The logo's shape in a square from 0 to 1, as in `TrekkMark`: two bars, and two corners filled up to a curve.
    static func isLogo(_ x: Double, _ y: Double) -> Bool {
        let side = 0.396, top = 0.4051
        if abs(x - 0.5) <= 0.5 - side || abs(y - 0.5) <= 0.5 - top { return true }
        guard (x < 0.5) == (y < 0.5) else { return false }
        let dx = min(x, 1 - x) / side, dy = min(y, 1 - y) / top
        return dx * dx + dy * dy > 1
    }

    /// The finished logo, for people who don't want movement.
    var still: [Dash] { dots.map { dash($0, gathered: 1, time: 0) } }

    /// `called` from 0 to 1 brings every dash into the logo from wherever it is, and keeps it there.
    func dashes(at time: Double, called: Double = 0) -> [Dash] {
        let t = time.truncatingRemainder(dividingBy: Self.round)
        return dots.map { dot in
            // They leave in a wave from the top left, and come together from the bottom right.
            let wave = 0.5 + 0.36 * (dot.logoX + dot.logoY) / Self.logoSize + 0.2 * (dot.jitter - 0.5)
            let gathered = Self.part(t - Self.gatherAt, delay: 1 - wave) - Self.part(t - Self.scatterAt, delay: wave)
            return dash(dot, gathered: gathered + (1 - gathered) * called, time: time, light: 1 - called)
        }
    }

    // MARK: The way into Trekk: the dashes are called together, then the logo comes closer until it is past

    static let callTime = 0.45, zoomTime = 0.95

    /// Whether the logo is complete at this moment, so there is nothing to wait for.
    static func isComplete(at time: Double) -> Bool {
        let t = time.truncatingRemainder(dividingBy: round)
        return t >= gatherAt + move && t < scatterAt
    }

    static func ease(_ p: Double) -> Double {
        let p = min(1, max(0, p))
        return p * p * (3 - 2 * p)
    }

    /// How large the logo is `s` seconds after it starts to come closer: a small step back, then faster and faster.
    static func zoom(at s: Double) -> Double {
        let near = min(1, max(0, (s - 0.2) / (zoomTime - 0.2)))
        return exp(log(0.9) * ease(s / 0.3) + log(18) * near * near)
    }

    /// The dashes are gone before the last of them would stand still in front of Home.
    static func zoomAlpha(at s: Double) -> Double { 1 - ease((s - 0.62) / 0.3) }

    /// How far one dash is, 0 to 1, `since` its movement began. The last one leaves when the first is half-way.
    private static func part(_ since: Double, delay: Double) -> Double {
        let p = min(1, max(0, (since / move - min(1, max(0, delay)) * 0.5) / 0.5))
        return p * p * p * (p * (p * 6 - 15) + 10)
    }

    private func dash(_ dot: Dot, gathered p: Double, time: Double, light: Double = 1) -> Dash {
        let drift = time * 0.1
        let radius = dot.radius * (1 + 0.025 * sin(time * 1.3 + dot.turn * 2))
        let x = radius * cos(dot.turn + drift), y = radius * sin(dot.turn + drift)
        let away = sin(.pi * p)  // off the straight line on the way
        let dx = dot.logoX - x, dy = dot.logoY - y
        let curl = away * dot.side * (0.1 + 0.25 * dot.jitter)
        // A light runs over the finished logo.
        let shine = light * p * max(0, 1 - abs(dot.logoX + dot.logoY - (time.truncatingRemainder(dividingBy: Self.round) - 3.4) * 1.6) * 2.6)
        return Dash(x: x + dx * p - dy * curl, y: y + dy * p + dx * curl,
                    angle: dot.turn + .pi / 2 + dot.bend * p + drift * (1 - p) + away * dot.side * 0.9,
                    length: 0.05 + (0.026 - 0.05) * p,
                    alpha: min(1, 0.4 + 0.4 * p + 0.2 * shine))
    }
}
