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
}
