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
}
