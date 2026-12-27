import CoreGraphics
import Testing
@testable import Trekk

@Suite("Trend geometry")
struct TrendGeometryTests {
    private let plot = CGSize(width: 300, height: 170)
    private let size = CGSize(width: 108, height: 40)

    @Test func readoutStaysClearOfASteepCurve() {
        // A V-shaped dip: the active point sits on the right-hand ascent.
        let points = [CGPoint(x: 20, y: 40), CGPoint(x: 90, y: 160), CGPoint(x: 160, y: 20), CGPoint(x: 230, y: 90)]
        let curve = TrendGeometry.curve(through: points)
        let scrub = points[2]
        let rect = TrendGeometry.readoutRect(size: size, plot: plot, scrub: scrub, curve: curve)
        #expect(CGRect(origin: .zero, size: plot).contains(rect))
        #expect(TrendGeometry.clearance(of: rect, from: curve + [scrub]) >= 8)
    }

    @Test func readoutAvoidsTheSteepRiseBesideAValley() {
        // Mon high-ish, Tue at the bottom (active), Wed at the very top: the right side is a steep climb.
        let points = [CGPoint(x: 40, y: 80), CGPoint(x: 110, y: 160), CGPoint(x: 180, y: 8)]
        let curve = TrendGeometry.curve(through: points)
        let rect = TrendGeometry.readoutRect(size: size, plot: plot, scrub: points[1], curve: curve)
        #expect(TrendGeometry.clearance(of: rect, from: curve + [points[1]]) >= 8)
    }

    @Test func curvePassesThroughItsPoints() {
        let points = [CGPoint(x: 0, y: 10), CGPoint(x: 50, y: 80), CGPoint(x: 100, y: 30)]
        let curve = TrendGeometry.curve(through: points)
        for p in points { #expect(curve.contains { abs($0.x - p.x) < 0.01 && abs($0.y - p.y) < 0.01 }) }
    }

    /// The line follows the finger along the curve, and its text keeps its place beside it until the curve or the edge is in the way.
    /// A new range: the line starts as it was, ends as it will be, and stays inside the chart in between, also from a week with a single day. Android has the same cases.
    @Test func trendMovesPointByPoint() {
        func curve(_ points: [(Double, Double)]) -> [CGPoint] { TrendGeometry.curve(through: points.map { CGPoint(x: $0.0, y: $0.1) }) }
        let empty = curve([(34, 160)]), spent = curve([(34, 14)])
        let month = curve([(22, 14), (33, 160), (60, 80), (200, 160), (320, 150)]), year = curve([(30, 160), (270, 160), (300, 14), (330, 30)])
        for (from, to) in [(empty, month), (month, empty), (spent, year), (year, spent), (month, year), (year, month), (empty, empty)] {
            func line(_ at: Double) -> [CGPoint] { TrendGeometry.between(from, to, at: at, fromZero: 160, toZero: 160) }
            #expect(line(1) == to)
            #expect(line(0).last == from.last && (from.count == 1 || line(0).first == from.first))
            for step in 0...100 {
                let now = line(Double(step) / 100)
                #expect(now.allSatisfy { (13.9...160.1).contains($0.y) && (21.9...330.1).contains($0.x) })
                #expect(zip(now, now.dropFirst()).allSatisfy { $1.x >= $0.x - 0.01 })
            }
        }
        // The left end is there while the right end has hardly begun.
        let half = TrendGeometry.between(curve([(0, 100), (100, 100)]), curve([(0, 0), (100, 0)]), at: 0.45, fromZero: 160, toZero: 160)
        #expect(half[0].y < 5 && half[half.count - 1].y > 75)
    }

    @Test func readoutFollowsTheFinger() {
        let points = [CGPoint(x: 16, y: 90), CGPoint(x: 66, y: 120), CGPoint(x: 116, y: 20), CGPoint(x: 166, y: 70), CGPoint(x: 216, y: 150)]
        let curve = TrendGeometry.curve(through: points), size = CGSize(width: 90, height: 36), plot = CGSize(width: 330, height: 170)
        for p in points { #expect(abs(TrendGeometry.height(of: curve, at: p.x) - p.y) < 0.01) }
        #expect(abs(TrendGeometry.height(of: curve, at: 400) - 150) < 0.01)
        var place: CGPoint?, before = TrendGeometry.height(of: curve, at: 16), jumps = 0
        for x in stride(from: CGFloat(16), through: 216, by: 1) {
            let y = TrendGeometry.height(of: curve, at: x)
            #expect(abs(y - before) < 6)
            before = y
            let next = TrendGeometry.follow(place, size: size, plot: plot, scrub: CGPoint(x: x, y: y), curve: curve)
            #expect(CGRect(origin: .zero, size: plot).contains(CGRect(origin: CGPoint(x: x + next.x, y: next.y), size: size)))
            if let place, hypot(next.x - place.x, next.y - place.y) > 12 { jumps += 1 }  // more than a step of the search
            place = next
        }
        #expect((1...3).contains(jumps))

        // A flat month with one peak: the text stays close to the line up to the peak, also at the edges.
        let flat = TrendGeometry.curve(through: [CGPoint(x: 8, y: 160), CGPoint(x: 230, y: 160), CGPoint(x: 240, y: 8), CGPoint(x: 260, y: 160)])
        for way in [Array(8...215), Array((8...215).reversed())] {
            var at: CGPoint?
            for x in way.map(CGFloat.init) {
                let next = TrendGeometry.follow(at, size: size, plot: plot, scrub: CGPoint(x: x, y: 160), curve: flat)
                #expect(((12...44).contains(next.x) || (-134 ... -102).contains(next.x)) && x + next.x >= 0 && x + next.x + 90 <= 330)
                at = next
            }
        }
    }

    /// Touches that tremble and come at uneven moments still give an even line: close behind the finger, never past it.
    @Test func lineFollowsAnUnsteadyFingerEvenly() {
        // A drag of 60 pt a second, 120 touches a second, each up to 0.6 pt off and up to 4 ms late.
        let speed = 60.0, wobble = [0.5, -0.3, 0.6, -0.6, 0.1, -0.5, 0.4], late = [0.0, 4, 1, 3, 0, 2, 4, 1, 0, 3, 2].map { $0 / 1000 }
        let touches = (0...120).map { (at: Double($0) / 120 + late[$0 % 11], x: speed * Double($0) / 120 + wobble[$0 % 7]) }

        func drawn(_ frames: Int) -> [Double] {
            var follow = TrendFollow(at: 0), next = 0, seen = [0.0]
            return (0...frames).map { frame in
                let now = Double(frame) / Double(frames)
                while next < touches.count, touches[next].at <= now {
                    follow.move(to: touches[next].x, at: touches[next].at)
                    seen.append(touches[next].x)
                    next += 1
                }
                let x = follow.position(at: now)
                #expect(x >= seen.min()! && x <= seen.max()!)
                return x
            }
        }
        let line = drawn(120), raw = touches.map(\.x)
        func unevenness(_ x: [Double]) -> Double { zip(zip(x, x.dropFirst()), x.dropFirst(2)).dropFirst(20).map { abs($1 - 2 * $0.1 + $0.0) }.max()! }
        #expect(unevenness(line) < unevenness(raw) / 4)
        let behind = (30...120).map { speed * Double($0) / 120 - line[$0] }
        #expect(behind.reduce(0, +) / Double(behind.count) / speed < 0.030)

        // The same places, however often the screen is drawn.
        for (frame, x) in drawn(60).enumerated() { #expect(abs(x - line[frame * 2]) < 1e-9) }
    }

    @Test func lineRestsExactlyWhereTheFingerIs() {
        var follow = TrendFollow(at: 40)
        #expect(follow.position(at: 0) == 40 && follow.position(at: 9) == 40)
        for i in 1...10 { follow.move(to: 40 + Double(i) * 12, at: Double(i) / 120) }  // a flick that stops at once
        var before = follow.position(at: 10.0 / 120)
        for ms in stride(from: 0.0, through: 200, by: 1) {
            let x = follow.position(at: 10.0 / 120 + ms / 1000)
            #expect(x >= before && x <= 160)
            before = x
        }
        #expect(follow.position(at: 10.0 / 120 + TrendFollow.duration) == 160)
    }
}
