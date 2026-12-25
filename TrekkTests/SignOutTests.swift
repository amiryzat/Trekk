import Foundation
import Testing
@testable import Trekk

/// Signing out closes Trekk without losing anything. All data is synthetic.
@MainActor @Suite("Sign out") struct SignOutTests {
    let server = FakeServer()
    let clock = Clock()

    private func spend(_ phone: Phone, _ sen: Int) throws {
        let account = try phone.repo.accounts().first { $0.name == "Synthetic" } ?? phone.repo.createAccount(name: "Synthetic", provider: .ryt)
        try phone.repo.addTransaction(TransactionDraft(type: .expense, amountSen: sen, occurredAt: clock.time, accountID: account.id))
    }

    /// Trekk closed and opened again.
    private func reopened(_ phone: Phone) -> SyncEngine { SyncEngine(repository: phone.repo, server: server) }

    @Test func whatIsWaitingGoesUpFirst() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        try spend(a, 100)
        #expect(a.engine.unsavedChanges > 0)
        #expect(await a.engine.signOut() == 0)
        #expect(a.engine.signedOut && !a.engine.isLoggedIn && a.engine.unsavedChanges == 0)
        #expect(server.live(.transactions).count == 1)
        #expect(try a.confirmed().count == 1)  // still on the phone, behind the login page
    }

    @Test func offlineNothingIsLost() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        server.offline = true
        try spend(a, 100)
        // Not backed up, so nobody is signed out unless they insist.
        let waiting = a.engine.unsavedChanges
        #expect(waiting > 0)
        #expect(await a.engine.signOut() == waiting)
        #expect(!a.engine.signedOut && a.engine.isLoggedIn)
        #expect(await a.engine.signOut(anyway: true) == 0)
        #expect(a.engine.signedOut && !a.engine.isLoggedIn && server.live(.transactions).isEmpty && a.engine.unsavedChanges == waiting)

        // Closing Trekk doesn't open it. A payment logged meanwhile waits as well, and nothing is sent.
        server.offline = false
        let again = reopened(a)
        #expect(again.signedOut && !again.isLoggedIn)
        try spend(a, 200)
        await again.sync()
        #expect(server.live(.transactions).isEmpty)

        try await again.accept(CloudSession(accessToken: "", refreshToken: "", expiresAt: .distantFuture, userID: "user-a", email: "a@example.com"))
        #expect(!again.signedOut && again.isLoggedIn && again.unsavedChanges == 0)
        #expect(server.live(.transactions).count == 2)
        #expect(try a.confirmed().compactMap(\.amountSen).sorted() == [100, 200])
        #expect(!reopened(a).signedOut)
    }

    @Test func someoneElseIsAskedAndNeverSeesIt() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        a.repo.defaults.set(Data(), forKey: LoanFormDraft.key(editing: nil))
        server.offline = true
        try spend(a, 100)
        _ = await a.engine.signOut(anyway: true)
        server.offline = false
        try await a.logIn("user-b", email: "")  // a username account
        let other = try #require(a.engine.switching)
        let waiting = a.engine.unsavedChanges
        #expect(a.engine.switchMessage(other).contains("another username") && a.engine.switchMessage(other).contains("\(waiting) changes on this phone haven't been uploaded"))
        #expect(a.engine.signedOut && !a.engine.isLoggedIn)

        a.engine.switching = nil  // Cancel
        #expect(a.engine.signedOut && a.engine.unsavedChanges == waiting)
        #expect(try a.confirmed().count == 1 && server.live(.transactions).isEmpty)

        server.tables = [:]  // user B's own, empty cloud
        await a.engine.confirmSwitch(to: other)
        #expect(!a.engine.signedOut && a.engine.isLoggedIn && a.repo.linkedUserID == "user-b")
        #expect(try a.repo.accounts().isEmpty && a.repo.transactions().isEmpty)
        #expect(a.repo.defaults.data(forKey: LoanFormDraft.key(editing: nil)) == nil)
        #expect(server.live(.transactions).isEmpty)
    }

    /// With everything backed up, another account just opens, and the first one comes back whole.
    @Test func switchingAfterABackupAsksNothing() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        for sen in 1...20 { try spend(a, sen) }
        a.repo.defaults.set(Data(), forKey: LoanFormDraft.key(editing: nil))
        #expect(await a.engine.signOut() == 0)
        let first = server.tables
        server.tables = [:]  // user B's own, empty cloud
        try await a.logIn("user-b", email: "b@example.com")
        #expect(a.engine.switching == nil && a.engine.isLoggedIn && !a.engine.signedOut && a.repo.linkedUserID == "user-b")
        #expect(try a.repo.accounts().isEmpty && a.repo.transactions().isEmpty && a.repo.categories().count == Repository.defaultCategoryNames.count)
        #expect(a.repo.defaults.data(forKey: LoanFormDraft.key(editing: nil)) == nil)
        #expect(server.live(.transactions).isEmpty && server.live(.accounts).isEmpty)

        #expect(await a.engine.signOut() == 0)
        server.tables = first
        try await a.logIn()
        #expect(a.engine.switching == nil && a.engine.isLoggedIn)
        #expect(try a.confirmed().compactMap(\.amountSen).sorted() == Array(1...20))
    }

    @Test func goingOnWithoutAnAccountStartsEmpty() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        try spend(a, 100)
        #expect(await a.engine.signOut() == 0)
        #expect(a.engine.startWithoutAccount())
        #expect(!a.engine.signedOut && !a.engine.isLoggedIn && a.repo.linkedUserID == nil && a.engine.lastSynced == nil)
        #expect(try a.repo.transactions().isEmpty && a.repo.categories().count == Repository.defaultCategoryNames.count)
        #expect(server.live(.transactions).count == 1)  // the account keeps its copy
        try await a.logIn()
        #expect(try a.confirmed().count == 1)
    }

    @Test func anExpiredLoginKeepsTrekkOpen() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        server.expired = true
        await a.engine.sync()
        #expect(!a.engine.isLoggedIn && !a.engine.signedOut && !reopened(a).signedOut)
    }

    /// What one phone signs out with, another phone gets.
    @Test func everythingIsInTheAccount() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        for sen in 1...30 { try spend(a, sen) }
        try a.repo.setBudget(categoryID: nil, limitSen: 100)
        #expect(await a.engine.signOut() == 0)
        let b = try Phone(server, clock: clock)
        try await b.logIn()
        #expect(try b.repo.transactions().map(\.id).sorted { $0.uuidString < $1.uuidString } == a.repo.transactions().map(\.id).sorted { $0.uuidString < $1.uuidString })
        #expect(try b.repo.accounts().map(\.id) == a.repo.accounts().map(\.id) && b.repo.budgets().map(\.limitSen) == [100])
        // And on the same phone after someone else used it.
        #expect(a.engine.startWithoutAccount())
        try await a.logIn()
        #expect(try a.confirmed().compactMap(\.amountSen).reduce(0, +) == 465)
    }

    @Test func budgetWarningsStayQuiet() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        try spend(a, 10)
        try a.repo.setBudget(categoryID: nil, limitSen: 100)
        var said = 0
        BudgetAlerts.check(a.repo) { _, _, _ in said += 1 }
        #expect(await a.engine.signOut() == 0)
        try spend(a, 100)
        BudgetAlerts.check(a.repo) { _, _, _ in said += 1 }
        #expect(said == 0)
        try await a.logIn()
        BudgetAlerts.check(a.repo) { _, _, _ in said += 1 }
        #expect(said == 1)
    }
}
