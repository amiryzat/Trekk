import Foundation
import Testing
import UIKit
@testable import Trekk

/// Synthetic data. The same rules are tested in Android's CardStyleTest.
@MainActor @Suite("Card style") struct CardStyleTests {
    @Test func followsTheProviderUntilTheUserChooses() {
        let automatic = CardStyle(provider: .ryt, extra: AccountExtra())
        #expect(automatic.logo?.id == "ryt" && automatic.design.glow == automatic.logo?.glow && automatic.kind == "Bank")
        #expect(CardStyle(provider: .tng, extra: AccountExtra()).kind == "E-Wallet")
        let cash = CardStyle(provider: .cash, extra: AccountExtra())
        #expect(cash.logo == nil && cash.icon.id == "cash" && cash.design.id == "obsidian" && cash.kind == "Cash")
        let chosen = CardStyle(provider: .other, extra: AccountExtra(logo: "cimb", design: "glacier", icon: "work"))
        #expect(chosen.logo?.id == "cimb" && chosen.design.isLight && chosen.icon.id == "work" && chosen.kind == "Bank")
        #expect(CardStyle(provider: .ryt, extra: AccountExtra(logo: AccountExtra.noLogo)).logo == nil)
        // From a newer version.
        #expect(CardStyle(provider: .ryt, extra: AccountExtra(logo: "future", design: "future", icon: "future")) == automatic)
    }

    @Test func everyLogoHasAPicture() {
        #expect(Set(BankLogo.all.map(\.id)).count == BankLogo.all.count)
        for logo in BankLogo.all { #expect(UIImage(named: logo.imageName) != nil, "\(logo.id)") }
        for method in PaymentMethod.allCases { #expect(UIImage(systemName: method.symbol) != nil, "\(method)") }
        #expect(Set(PaymentMethod.allCases.map(\.symbol)).count == PaymentMethod.allCases.count)
        for icon in CardIcon.all { #expect(UIImage(systemName: icon.symbolName) != nil, "\(icon.id)") }
        for provider in Provider.allCases { #expect(provider.logoID == nil || BankLogo.find(provider.logoID)?.provider == provider) }
    }

    @Test func aLookAndAnOpeningTransferReachTheOtherPhone() async throws {
        let server = FakeServer(), clock = Clock()
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn()
        let main = try a.repo.createAccount(name: "Synthetic Main", provider: .ryt, startingBalanceSen: 10_000)
        let extra = AccountExtra(logo: "cimb", design: "gold", icon: "work")
        let new = try a.repo.createAccount(name: "Synthetic New", provider: .other, startingBalanceSen: 2_500, extra: extra, movedFrom: main.id)
        await a.engine.sync(); await b.engine.sync()
        #expect(try b.account("Synthetic New").extra == extra)
        #expect(try b.repo.balanceSen(for: main.id) == 7_500)
        #expect(try b.repo.balanceSen(for: new.id) == 2_500)
        // A transfer that isn't possible adds no account either.
        #expect(throws: (any Error).self) { try a.repo.createAccount(name: "Synthetic Bad", provider: .cash, startingBalanceSen: -100, movedFrom: main.id) }
        #expect(try a.repo.accounts().count == 2)
    }
}
