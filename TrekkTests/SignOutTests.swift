import Foundation
import Testing
@testable import Trekk

/// Signing out closes Trekk without losing anything, and everyone on a phone only sees their own. All data is synthetic.
@MainActor @Suite("Sign out") struct SignOutTests {
    let server = FakeServer()
    let clock = Clock()

    private func spend(_ phone: Phone, _ sen: Int) throws {
        let account = try phone.repo.accounts().first { $0.name == "Synthetic" } ?? phone.repo.createAccount(name: "Synthetic", provider: .ryt)
        try phone.repo.addTransaction(TransactionDraft(type: .expense, amountSen: sen, occurredAt: clock.time, accountID: account.id))
    }

    /// Trekk closed and opened again.
    private func reopened(_ phone: Phone) -> SyncEngine { SyncEngine(spaces: phone.engine.spaces, server: server) }

    @Test func whatIsWaitingGoesUpFirst() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        try spend(a, 100)
        #expect(a.engine.unsavedChanges > 0)
        await a.engine.signOut()
        #expect(a.engine.signedOut && !a.engine.isLoggedIn && a.engine.unsavedChanges == 0)
        #expect(server.live(.transactions).count == 1)
        #expect(try a.confirmed().count == 1)  // still on the phone, behind the login page
    }

    @Test func offlineNothingIsLost() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        server.offline = true
        try spend(a, 100)
        let waiting = a.engine.unsavedChanges
        #expect(waiting > 0)
        await a.engine.signOut()  // no question: it waits here for the same person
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

    /// Offline changes, settings and drafts of one person, while another uses the phone.
    @Test func twoPeopleOnOnePhone() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        let first = a.repo
        first.defaults.set(Data(), forKey: LoanFormDraft.key(editing: nil))
        first.defaults.set(12_300, forKey: Repository.moneySettings[0])
        LoggedSeen.of(first).mark([UUID()], first)
        server.offline = true
        try spend(a, 100)
        await a.engine.signOut()
        let waiting = a.engine.unsavedChanges, theirs = server.tables
        #expect(waiting > 0)

        server.offline = false
        server.tables = [:]  // user B's own, empty cloud
        try await a.logIn("user-b", email: "")  // a username account
        let second = a.repo
        #expect(a.engine.isLoggedIn && second !== first && second.linkedUserID == "user-b" && second.linkedEmail == "")
        #expect(try second.accounts().isEmpty && second.transactions().isEmpty && second.categories().count == Repository.defaultCategoryNames.count)
        #expect(second.defaults.data(forKey: LoanFormDraft.key(editing: nil)) == nil && second.defaults.object(forKey: Repository.moneySettings[0]) == nil)
        #expect(second.deviceID == first.deviceID)
        #expect(LoggedSeen.of(second) !== LoggedSeen.of(first))
        try spend(a, 7)
        await a.engine.sync()
        #expect(server.live(.transactions).count == 1 && server.live(.transactions).first?["amount_sen"] == .int(7))
        #expect(!a.engine.hasGuestData)

        // Closed and opened again: still the second person.
        #expect(reopened(a).repository === second)
        await a.engine.signOut()
        server.tables = theirs
        try await a.logIn()
        #expect(a.repo === first && a.engine.unsavedChanges == 0 && first.defaults.integer(forKey: Repository.moneySettings[0]) == 12_300)
        #expect(try a.confirmed().compactMap(\.amountSen) == [100])
        #expect(server.live(.transactions).compactMap { $0["amount_sen"] } == [.int(100)])
    }

    /// Someone signs in while the previous person's sync still waits for the server.
    @Test func aSyncThatIsStillRunningTouchesNobodyElse() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        try spend(a, 100)
        await a.engine.sync()
        let first = a.repo
        try spend(a, 200)
        let waiting = a.engine.unsavedChanges
        var next: Task<Void, Error>?
        server.afterFetch = { [server] in
            next = Task { @MainActor in
                await a.engine.logOut()
                server.tables = [:]
                try await a.logIn("user-b", email: "b@example.com")
            }
        }
        server.waits = true
        await a.engine.sync()
        server.waits = false
        try await #require(next).value
        #expect(a.engine.isLoggedIn && a.repo.linkedUserID == "user-b" && a.engine.status == .idle)
        #expect(try a.repo.transactions().isEmpty && server.live(.transactions).isEmpty)
        #expect(try first.queuedChanges().count == waiting && first.transactions().count == 2)
    }

    /// An address can belong to someone else by now, so only the id opens what a signed-out person left here.
    @Test func theSameAddressIsNotTheSamePerson() async throws {
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        try spend(a, 100)
        await a.engine.signOut()
        let first = a.repo
        server.tables = [:]
        try await a.logIn("user-b", email: "a@example.com")
        #expect(a.repo !== first && a.repo.linkedUserID == "user-b" && first.linkedUserID == "user-a")
        #expect(try a.repo.transactions().isEmpty && server.live(.transactions).isEmpty)
    }

    @Test func aGuestKeepsTheirDataApart() async throws {
        let a = try Phone(server, clock: clock)
        try spend(a, 5)  // up to build 97 this was possible
        #expect(a.engine.person == .nobody)  // now it needs a login first
        let guest = a.repo
        try await a.logIn(apart: true)
        #expect(a.repo !== guest && a.engine.offersGuestData && a.engine.guestQuestion.contains("1 payment before"))
        #expect(try a.repo.transactions().isEmpty && server.live(.transactions).isEmpty)
        a.engine.offersGuestData = false  // Keep Separate
        await a.engine.sync()
        #expect(server.live(.transactions).isEmpty && a.engine.hasGuestData)

        await a.engine.signOut()
        #expect(a.engine.person == .nobody && !a.engine.hasGuestData)
        try await a.logIn()
        #expect(a.engine.isLoggedIn && a.engine.hasGuestData && !a.engine.offersGuestData)  // asked once
        #expect(try guest.transactions().compactMap(\.amountSen) == [5])
    }

    @Test func guestDataIsCopiedOnce() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await b.logIn()
        try spend(b, 1)  // the account already has the same bank
        await b.engine.sync()
        try spend(a, 5)
        try a.repo.setBudget(categoryID: nil, limitSen: 900)
        a.repo.defaults.set(77, forKey: Repository.moneySettings[0])
        let guest = a.repo, id = try #require(try guest.transactions().first?.id)
        try await a.logIn(apart: true)
        #expect(a.engine.addGuestData() == nil)
        await a.engine.sync()
        #expect(try a.repo.accounts().count == 1 && a.confirmed().compactMap(\.amountSen).sorted() == [1, 5])
        #expect(try a.repo.transactions().contains { $0.id == id } && a.repo.budgets().map(\.limitSen) == [900])
        #expect(a.repo.defaults.integer(forKey: Repository.moneySettings[0]) == 77)
        #expect(!a.engine.hasGuestData && !guest.hasRecords)
        #expect(try guest.categories().count == Repository.defaultCategoryNames.count)
        await b.engine.sync()
        #expect(try b.confirmed().compactMap(\.amountSen).sorted() == [1, 5] && b.repo.accounts().count == 1 && b.repo.categories().count == Repository.defaultCategoryNames.count)
        #expect(a.engine.addGuestData() == nil)
        #expect(try a.confirmed().count == 2)
    }

    /// Copied while offline, before the account's own data ever arrived.
    @Test func guestDataSurvivesTheFirstDownload() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await b.logIn()
        try spend(b, 1)
        await b.engine.sync()
        let food = try #require(try a.repo.categories().first { $0.name == "Food" })
        let account = try a.repo.createAccount(name: "Other bank", provider: .gxbank)
        try a.repo.addTransaction(TransactionDraft(type: .expense, amountSen: 5, occurredAt: clock.time, accountID: account.id, categoryID: food.id))
        server.offline = true
        try await a.logIn(apart: true)
        #expect(a.engine.addGuestData() == nil)
        server.offline = false
        await a.engine.sync()
        let copied = try #require(try a.confirmed().first { $0.amountSen == 5 })
        #expect(try a.repo.categories().first { $0.id == copied.categoryID }?.name == "Food")
        #expect(try a.confirmed().count == 2 && a.repo.categories().count == Repository.defaultCategoryNames.count)
    }

    /// "Continue, sync later": what is made before the account's own data arrives stays, and points at something.
    @Test func whatIsMadeBeforeTheFirstDownloadStays() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await b.logIn()
        try b.repo.setUsername("From the account")
        try b.repo.deleteCategory(id: try #require(try b.repo.categories().first { $0.name == "Shopping" }).id)
        await b.engine.sync()

        try a.repo.setUsername("Typed before")
        server.offline = true
        try await a.logIn()
        let own = try a.repo.createCategory(name: "Zz own")
        let food = try #require(try a.repo.categories().first { $0.name == "Food" })
        let account = try a.repo.createAccount(name: "Synthetic", provider: .ryt)
        for category in [own.id, food.id] {
            try a.repo.addTransaction(TransactionDraft(type: .expense, amountSen: 5, occurredAt: clock.time, accountID: account.id, categoryID: category))
        }
        server.offline = false
        await a.engine.sync()
        await b.engine.sync()
        for phone in [a, b] {
            let names = try Dictionary(uniqueKeysWithValues: phone.repo.categories().map { ($0.id, $0.name) })
            #expect(try Set(phone.confirmed().map { names[$0.categoryID ?? UUID()] }) == ["Zz own", "Food"])
            #expect(!names.values.contains("Shopping") && names.values.count { $0 == "Food" } == 1)
            #expect(phone.repo.username == "From the account")
        }
    }

    /// The first login on a phone where nothing was recorded uses the store that is open.
    @Test func anEmptyPhoneIsNotAGuest() async throws {
        let a = try Phone(server, clock: clock)
        let empty = a.repo
        try await a.logIn()
        #expect(a.repo === empty && !a.engine.offersGuestData && !a.engine.hasGuestData && a.engine.isLoggedIn)
        #expect(try a.repo.categories().count == Repository.defaultCategoryNames.count)
    }

    /// Real files: what each person has is there after Trekk was closed, and the first store is the one Trekk always used.
    @Test func spacesSurviveARestart() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let device = UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!
        func start() -> Spaces { Spaces(device: device) { try! Store.container(url: folder.appending(path: "\($0.isEmpty ? "default" : $0).store")) } }
        var spaces = start()
        try spaces.current.createAccount(name: "First", provider: .ryt)
        #expect(spaces.openID == "" && FileManager.default.fileExists(atPath: folder.appending(path: "default.store").path()))
        let second = spaces.open(spaces.create())
        try second.createAccount(name: "Second", provider: .ryt)
        second.defaults.set("user-b", forKey: Repository.userKey)
        spaces = start()
        #expect(try spaces.current.accounts().map(\.name) == ["Second"] && spaces.current.linkedUserID == "user-b")
        #expect(try spaces.guestWithData?.accounts().map(\.name) == ["First"])
        #expect(try spaces.repository("").accounts().map(\.name) == ["First"] && spaces.repository("").linkedUserID == nil)
    }

    /// The words of a bank alert stay on the phone once the payment is sorted.
    @Test func alertTextLeavesThePhoneOnlyForReview() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn()
        try await b.logIn()
        try spend(a, 1)
        let account = try a.account("Synthetic")
        let review = try a.repo.addReviewItem(accountID: account.id, source: .notification, reason: "Unrecognised", rawText: "waiting synthetic")
        await a.engine.sync()
        #expect(Set(server.live(.transactions).compactMap { $0["raw_notification_text"] }) == [.null, "waiting synthetic".json])
        await b.engine.sync()
        #expect(try b.repo.transactions().first { $0.id == review.id }?.rawNotificationText == "waiting synthetic")

        // Sorted on the other phone: the cloud forgets the words, this phone doesn't.
        try b.repo.updateTransaction(id: review.id, TransactionDraft(type: .expense, amountSen: 400, occurredAt: clock.time, accountID: account.id))
        await b.engine.sync()
        await a.engine.sync()
        #expect(server.live(.transactions).allSatisfy { $0["raw_notification_text"] == .null })
        #expect(try a.repo.transactions().first { $0.id == review.id }?.rawNotificationText == "waiting synthetic")
        #expect(try a.repo.transactions().first { $0.id == review.id }?.status == .confirmed)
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
        await a.engine.signOut()
        let b = try Phone(server, clock: clock)
        try await b.logIn()
        #expect(try b.repo.transactions().map(\.id).sorted { $0.uuidString < $1.uuidString } == a.repo.transactions().map(\.id).sorted { $0.uuidString < $1.uuidString })
        #expect(try b.repo.accounts().map(\.id) == a.repo.accounts().map(\.id) && b.repo.budgets().map(\.limitSen) == [100])
        // And on the same phone after someone else used it.
        let theirs = server.tables
        server.tables = [:]
        try await a.logIn("user-b", email: "b@example.com")
        await a.engine.signOut()
        server.tables = theirs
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
        await a.engine.signOut()
        try spend(a, 100)
        BudgetAlerts.check(a.repo) { _, _, _ in said += 1 }
        #expect(said == 0)
        try await a.logIn()
        BudgetAlerts.check(a.repo) { _, _, _ in said += 1 }
        #expect(said == 1)
    }
}
