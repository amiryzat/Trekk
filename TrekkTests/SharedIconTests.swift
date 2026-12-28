import Testing
import UIKit
@testable import Trekk

struct SharedIconTests {
    @Test func savedChoicesAndPaymentMethodsHaveBundledVectors() {
        let saved = CategoryRules.detailSymbols + PaymentMethod.allCases.map(\.symbol) + CardIcon.all.map(\.symbolName)
        for id in Set(saved) {
            let asset = SharedIcon.names[id]
            #expect(asset != nil, "Missing registry entry for \(id)")
            if let asset { #expect(UIImage(named: asset) != nil, "Missing vector for \(id)") }
        }
    }
}
