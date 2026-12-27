import CoreGraphics
import Foundation

/// Screen-space geometry for the Spending Trend scrub readout: where the plotted curve runs, and where a
/// text box can sit without touching it. Plain CoreGraphics, no SwiftUI.
enum TrendGeometry {
    /// Points along a monotone cubic curve through `points` (sorted by x), about `step` apart in x.
    /// Same family of curve Swift Charts draws for `.monotone`, so the samples track the drawn line.
    static func curve(through points: [CGPoint], step: CGFloat = 3) -> [CGPoint] {
        guard points.count > 1 else { return points }
        let n = points.count
        let d = (0..<n - 1).map { (points[$0 + 1].y - points[$0].y) / max(points[$0 + 1].x - points[$0].x, .leastNonzeroMagnitude) }
        var m = [CGFloat](repeating: 0, count: n)
        m[0] = d[0]; m[n - 1] = d[n - 2]
        for k in 1..<n - 1 { m[k] = d[k - 1] * d[k] <= 0 ? 0 : (d[k - 1] + d[k]) / 2 }
        for k in 0..<n - 1 {  // Fritsch-Carlson: keep each segment monotone
            if d[k] == 0 { m[k] = 0; m[k + 1] = 0; continue }
            let a = m[k] / d[k], b = m[k + 1] / d[k], s = a * a + b * b
            if s > 9 { let t = 3 / s.squareRoot(); m[k] = t * a * d[k]; m[k + 1] = t * b * d[k] }
        }
        var out: [CGPoint] = []
        for k in 0..<n - 1 {
            let p0 = points[k], p1 = points[k + 1], h = p1.x - p0.x
            let steps = max(Int((h / step).rounded(.up)), 1)
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let t2 = t * t, t3 = t2 * t
                let y = (2 * t3 - 3 * t2 + 1) * p0.y + (t3 - 2 * t2 + t) * h * m[k]
                    + (-2 * t3 + 3 * t2) * p1.y + (t3 - t2) * h * m[k + 1]
                out.append(CGPoint(x: p0.x + h * t, y: y))
            }
        }
        return out
    }

    /// Height of the drawn `curve` at `x`.
    static func height(of curve: [CGPoint], at x: CGFloat) -> CGFloat {
        guard let next = curve.firstIndex(where: { $0.x >= x }) else { return curve.last?.y ?? 0 }
        let b = curve[next]
        guard next > 0, b.x - curve[next - 1].x > 0.001 else { return b.y }
        let a = curve[next - 1]
        return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
    }

    /// The line on its way `from` one range `to` the next. Every point goes from the old line's height to its own, and is
    /// never outside the two. A single day has no line, only its dot: there the other line grows out of the dot, up from
    /// zero, or goes back into it.
    static func between(_ from: [CGPoint], _ to: [CGPoint], at: Double, fromZero: CGFloat, toZero: CGFloat) -> [CGPoint] {
        // The line with more points keeps its shape best.
        let fromLeads = from.count > to.count
        let base = fromLeads ? from : to
        guard at < 1, let first = base.first, let last = base.last, !from.isEmpty, !to.isEmpty else { return to }
        let ends = ChartDrawing.point(0, at: at * 0.6)  // the ends glide over the whole time, so the points keep their order
        func on(_ line: [CGPoint], _ zero: CGFloat, _ u: CGFloat) -> CGPoint {
            guard line.count > 1 else { return CGPoint(x: line[0].x, y: zero + (line[0].y - zero) * u * u) }
            let x = line[0].x + (line[line.count - 1].x - line[0].x) * u
            return CGPoint(x: x, y: height(of: line, at: x))
        }
        return base.map { p in
            let u = last.x > first.x ? (p.x - first.x) / (last.x - first.x) : 1
            let a = fromLeads ? p : on(from, fromZero, u), b = fromLeads ? on(to, toZero, u) : p
            return CGPoint(x: a.x + (b.x - a.x) * ends, y: a.y + (b.y - a.y) * ChartDrawing.point(u, at: at))
        }
    }

    /// Where the readout goes while a finger moves: x from the scrub line, y in the plot. It keeps its `place` right
    /// beside the line until something is in the way. Then it looks for a spot close by, then on the other side, and
    /// only then further away.
    static func follow(
        _ place: CGPoint?, size: CGSize, plot: CGSize, scrub: CGPoint, curve: [CGPoint], gap: CGFloat = 12, minClearance: CGFloat = 8
    ) -> CGPoint {
        let sides = (place?.x ?? 1) > 0 ? [true, false] : [false, true]
        if let place, place.x == gap || place.x == -gap - size.width {
            let rect = CGRect(origin: CGPoint(x: scrub.x + place.x, y: place.y), size: size)
            if rect.minX >= 0, rect.maxX <= plot.width, clearance(of: rect, from: curve + [scrub]) >= minClearance { return place }
        }
        func from(_ rect: CGRect) -> CGPoint {
            let x = rect.minX - scrub.x
            return CGPoint(x: [gap, -gap - size.width].first { abs($0 - x) < 0.01 } ?? x, y: rect.minY)
        }
        for onRight in sides {
            if let spot = search(size: size, plot: plot, scrub: scrub, curve: curve, gap: gap, minClearance: minClearance, sides: [onRight], reach: 32),
               spot.clearance >= minClearance { return from(spot.rect) }
        }
        return from(readoutRect(size: size, plot: plot, scrub: scrub, curve: curve, gap: gap, minClearance: minClearance))
    }

    /// Distance from `rect` to the nearest of `samples` (0 when one is inside).
    static func clearance(of rect: CGRect, from samples: [CGPoint]) -> CGFloat {
        samples.reduce(CGFloat.greatestFiniteMagnitude) { best, p in
            let dx = max(rect.minX - p.x, 0, p.x - rect.maxX)
            let dy = max(rect.minY - p.y, 0, p.y - rect.maxY)
            return min(best, (dx * dx + dy * dy).squareRoot())
        }
    }

    /// Where to put a `size` box near the vertical scrub line at `scrub`, inside `plot`, away from the curve.
    /// Tries every spot on both sides of the line (at least `gap` from it), at every height and distance. Of the
    /// spots at least `minClearance` from the curve and the active dot, takes the one nearest the dot, so a box
    /// next to a steep slope slides to the open side instead of sitting on it. If the curve leaves no such spot,
    /// takes the roomiest one.
    static func readoutRect(
        size: CGSize, plot: CGSize, scrub: CGPoint, curve: [CGPoint], gap: CGFloat = 12, minClearance: CGFloat = 8
    ) -> CGRect {
        search(size: size, plot: plot, scrub: scrub, curve: curve, gap: gap, minClearance: minClearance, sides: [true, false], reach: plot.width)?.rect
            ?? CGRect(origin: .zero, size: size)
    }

    /// The best spot on these sides of the scrub line, at most `reach` away from the nearest place to it.
    private static func search(
        size: CGSize, plot: CGSize, scrub: CGPoint, curve: [CGPoint], gap: CGFloat, minClearance: CGFloat, sides: [Bool], reach: CGFloat
    ) -> (rect: CGRect, clearance: CGFloat)? {
        let obstacles = curve + [scrub]
        var best: (rect: CGRect, clearance: CGFloat, distance: CGFloat)?
        let step: CGFloat = 4
        for onRight in sides {
            let first = onRight ? scrub.x + gap : scrub.x - gap - size.width
            let direction: CGFloat = onRight ? step : -step
            var x = first
            while x >= 0, x + size.width <= plot.width, abs(x - first) <= reach {
                var y: CGFloat = 0
                while y + size.height <= plot.height {
                    let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
                    let clear = clearance(of: rect, from: obstacles)
                    let distance = hypot(rect.midX - scrub.x, rect.midY - scrub.y)
                    let better: Bool
                    if let current = best {
                        if clear >= minClearance, current.clearance >= minClearance { better = distance < current.distance }
                        else if clear >= minClearance { better = true }
                        else if current.clearance >= minClearance { better = false }
                        else { better = clear > current.clearance }
                    } else { better = true }
                    if better { best = (rect, clear, distance) }
                    y += step
                }
                x += direction
            }
        }
        return best.map { ($0.rect, $0.clearance) }
    }
}

/// A line that follows a finger evenly, although the touches tremble and arrive at uneven moments. The line follows a
/// point that follows the finger. So it starts and stops softly, never goes past where the finger has been, and its place
/// depends only on the time, not on how often the screen is drawn.
struct TrendFollow {
    /// How far each of the two is behind at a steady speed, in seconds.
    static let lag = 0.012
    /// Seconds after the last touch until the line is exactly there.
    static let duration = 0.2
    private(set) var target: Double
    private(set) var start: TimeInterval = 0
    /// How far the point and the line were from the target at `start`.
    private var point = 0.0, line = 0.0

    init(at target: Double) { self.target = target }

    mutating func move(to next: Double, at time: TimeInterval) {
        let left = distances(at: time)
        (point, line) = (left.point + target - next, left.line + target - next)
        (target, start) = (next, time)
    }

    func position(at time: TimeInterval) -> Double { target + distances(at: time).line }

    private func distances(at time: TimeInterval) -> (point: Double, line: Double) {
        let passed = max(0, time - start)
        guard passed < Self.duration else { return (0, 0) }
        let fade = exp(-passed / Self.lag)
        return (point * fade, (line + point * passed / Self.lag) * fade)
    }
}
