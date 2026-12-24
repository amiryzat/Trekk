import Foundation
import Testing
@testable import Trekk

/// Synthetic data.
@MainActor @Suite("Account cards") struct AccountCardTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func wallet(_ count: Int) -> (WalletMotion, [UUID]) {
        let ids = (0..<count).map { _ in UUID() }
        var motion = WalletMotion(ids: ids)
        motion.top = -100
        motion.pile = 500
        return (motion, ids)
    }

    private func places(_ motion: WalletMotion, _ ids: [UUID], _ date: Date) -> [CGFloat] {
        (ids.map { motion.place(of: $0, at: date) } + [motion.openness(at: date) * 300]).map { $0.rounded() }
    }

    /// Whatever happens in the middle of a movement, every card goes on from where it is on screen.
    @Test func nothingJumps() {
        var (motion, ids) = wallet(6)
        var now = start
        func step(_ name: String, after seconds: Double, _ change: (inout WalletMotion, Date) -> Void) {
            now += seconds
            let before = places(motion, ids, now)
            change(&motion, now)
            #expect(places(motion, ids, now) == before, "\(name)")
        }
        step("open", after: 0) { $0.open(ids[2], at: $1, animated: true) }
        step("close while opening", after: 0.12) { $0.close(at: $1, animated: true) }
        step("catch while closing", after: 0.1) { $0.pull(by: 0, at: $1) }
        motion.pull(by: 40, at: now)
        step("let go", after: 0.05) { $0.release(speed: 300, at: $1, animated: true) }
        step("open another", after: 0.15) { $0.open(ids[4], at: $1, animated: true) }
        step("rearranged elsewhere", after: 0.1) { $0.show(ids.reversed(), at: $1, animated: true) }
        step("rest", after: 2) { motion, _ in motion.settle() }
        #expect(motion.isOpen && motion.front == ids[4] && motion.place(of: ids[4], at: now) == -100)
        step("close", after: 0) { $0.close(at: $1, animated: true) }
        step("lift", after: 2) { motion, now in motion.settle(); motion.lift(ids[0], at: now) }
        step("drop", after: 0.1) { $0.drop(at: $1, animated: true) }
        #expect(motion.front == nil)
    }

    @Test func fanningOutTakesHalfASecond() {
        for count in [1, 2, 5, 12] {
            var (motion, ids) = wallet(count)
            motion.fanOut(at: start)
            #expect(ids.allSatisfy { motion.place(of: $0, at: start) == 0 })
            for (index, id) in ids.enumerated() {
                #expect(abs(motion.place(of: id, at: start + 0.5) - CGFloat(index) * WalletMotion.step) < 6, "\(index) of \(count)")
            }
        }
    }

    @Test func aHeldCardTakesThePlaceItIsDraggedTo() {
        var (motion, ids) = wallet(4)
        motion.lift(ids[3], at: start)
        motion.drag(by: -2 * WalletMotion.step, at: start, animated: true)
        #expect(motion.ids == [ids[0], ids[3], ids[1], ids[2]])
        // Far beyond the ends it stays the first or last.
        motion.drag(by: -5000, at: start, animated: true)
        #expect(motion.ids.first == ids[3])
        motion.drag(by: 5000, at: start, animated: true)
        #expect(motion.ids == ids)
        motion.drop(at: start, animated: false)
        #expect(motion.lifted == nil && motion.place(of: ids[3], at: start) == 3 * WalletMotion.step)
    }

    @Test func pullingAnOpenCardDown() {
        func result(of distance: CGFloat, speed: CGFloat) -> Bool {
            var (motion, ids) = wallet(3)
            motion.open(ids[1], at: start, animated: false)
            motion.pull(by: 0, at: start)
            motion.pull(by: distance, at: start)
            motion.release(speed: speed, at: start, animated: true)
            return motion.isOpen
        }
        #expect(result(of: 40, speed: 0))
        #expect(!result(of: 160, speed: 0))
        #expect(!result(of: 30, speed: 900))
        #expect(result(of: 160, speed: -900))
        #expect(result(of: -80, speed: -900))
    }

    @Test func deletingTheOpenCardGoesBackToTheOthers() {
        var (motion, ids) = wallet(3)
        motion.open(ids[1], at: start, animated: false)
        motion.show([ids[0], ids[2]], at: start, animated: false)
        #expect(!motion.isOpen && motion.front == nil && motion.place(of: ids[2], at: start) == WalletMotion.step)
        #expect(WalletMotion(ids: ids, opened: UUID()).isOpen == false)
    }

    @Test func availableFundsLeaveOutDebtsAndWhatIsNotCounted() {
        let kinds: [(Provider, Int, Bool?)] = [(.ryt, 10_000, nil), (.cash, -250, nil), (.creditCard, -5_000, nil), (.paylater, -700, nil), (.other, 9_999, true)]
        let accounts = kinds.map { Account(id: UUID(), name: "Test", provider: $0.0, startingBalanceSen: $0.1, createdAt: start, updatedAt: start, extra: AccountExtra(leftOutOfNetWorth: $0.2)) }
        let figures = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, AccountFigures(balanceSen: $0.startingBalanceSen)) })
        #expect(AccountFigures.availableSen(accounts, figures) == 9_750)
    }
}
