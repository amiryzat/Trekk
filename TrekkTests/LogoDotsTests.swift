import Foundation
import Testing
@testable import Trekk

@Suite("Logo dots") struct LogoDotsTests {
    let dots = LogoDots.shared

    @Test func dashesGatherIntoTheLogoAndLeaveAgain() {
        #expect((300...450).contains(dots.count))
        func inLogo(_ dash: LogoDots.Dash) -> Bool {
            LogoDots.isLogo((dash.x / LogoDots.logoSize + 1) / 2, (dash.y / LogoDots.logoSize + 1) / 2)
        }
        #expect(dots.still.allSatisfy(inLogo))
        for (a, b) in zip(dots.dashes(at: 3.6), dots.still) { #expect(abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9) }
        #expect(dots.dashes(at: 0).filter(inLogo).count < dots.count / 2)
        // The end of a round is the start of the next one.
        let end = dots.dashes(at: LogoDots.round - 0.001), next = dots.dashes(at: LogoDots.round + 0.001)
        for (a, b) in zip(end, next) { #expect(abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01 && abs(a.angle - b.angle) < 0.01) }
    }

    @Test func nothingLeavesThePageOrJumps() {
        var last = dots.dashes(at: 0)
        for frame in 1...Int(LogoDots.round * 60) {
            let now = dots.dashes(at: Double(frame) / 60)
            for (a, b) in zip(last, now) {
                #expect(abs(b.x) < 1.1 && abs(b.y) < 1.1 && (0...1).contains(b.alpha))
                #expect(abs(a.x - b.x) < 0.12 && abs(a.y - b.y) < 0.12 && abs(a.angle - b.angle) < 0.6)
            }
            last = now
        }
    }

    @Test func theShapeIsTheLogo() {
        #expect(LogoDots.isLogo(0.5, 0.02) && LogoDots.isLogo(0.02, 0.5) && LogoDots.isLogo(0.38, 0.39) && LogoDots.isLogo(0.62, 0.61))
        #expect(!LogoDots.isLogo(0.1, 0.1) && !LogoDots.isLogo(0.9, 0.9) && !LogoDots.isLogo(0.62, 0.39) && !LogoDots.isLogo(0.38, 0.61))
    }
}
