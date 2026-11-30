import Foundation
import Testing
@testable import Trekk

/// Synthetic scroll geometry only.
@Suite("Transaction scroll date")
struct TransactionScrollDateTests {
    private func frame(_ y: CGFloat, height: CGFloat = 200) -> CGRect {
        CGRect(x: 0, y: y, width: 320, height: height)
    }

    @Test func ignoresGroupsAboveAndBelowTheViewportTop() {
        #expect(!TransactionScrollDate.containsTop(frame(100)))
        #expect(!TransactionScrollDate.containsTop(frame(-201)))
        #expect(!TransactionScrollDate.containsTop(frame(-200)))
        #expect(!TransactionScrollDate.containsTop(frame(0, height: 0)))
    }

    @Test func changesOnlyAtBoundariesInBothDirections() {
        // Scrolling within a group leaves the observed Bool unchanged.
        for offset in [0, -1, -50, -100, -199] {
            #expect(TransactionScrollDate.containsTop(frame(CGFloat(offset))))
        }
        #expect(!TransactionScrollDate.containsTop(frame(-200)))
        #expect(TransactionScrollDate.containsTop(frame(0)))
        #expect(!TransactionScrollDate.containsTop(frame(1)))
        #expect(TransactionScrollDate.containsTop(frame(-199)))
    }
}
