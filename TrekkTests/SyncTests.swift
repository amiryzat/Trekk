import Foundation
import SwiftData
import Testing
@testable import Trekk

/// The usernames of all logins, as the server's table keeps them.
@MainActor final class FakeNames {
    var taken: [String: String] = [:]  // lowercase name to login
    var shown: [String: String] = [:]
}

/// Behaves like the Supabase tables: newest edit wins, deleted transactions lose their details.
@MainActor final class FakeServer: SyncServer {
    var tables: [SyncTable: [String: SyncRow]] = [:]
    var clock = 0
    var offline = false
    var expired = false
    var refuse: (SyncRow) -> Bool = { _ in false }
    /// Runs once, in the middle of the next upload.
    var duringSave: (() -> Void)?
    var afterFetch: (() -> Void)?
    /// Answers late, so other work gets its turn.
    var waits = false
    let names: FakeNames
    let user: String

    init(names: FakeNames = FakeNames(), user: String = "user-a") { self.names = names; self.user = user }

    func username() async throws -> String? {
        if offline { throw CloudError.offline }
        return names.shown[user]
    }

    func claim(_ username: String) async throws {
        if offline { throw CloudError.offline }
        guard Username.problem(username) == nil else { throw CloudError.rejected(400) }
        guard names.taken[username.lowercased(), default: user] == user else { throw CloudError.password(.nameTaken) }
        names.taken = names.taken.filter { $0.value != user }
        names.taken[username.lowercased()] = user
        names.shown[user] = username
    }

    func rows(in table: SyncTable, since: String?) async throws -> [SyncRow] {
        if expired { throw CloudError.signedOut }
        if offline { throw CloudError.offline }
        let all = (tables[table] ?? [:]).values.sorted { text($0["updated_at"]) < text($1["updated_at"]) }
            .filter { text($0["updated_at"]) >= since ?? "" }
        let hook = afterFetch; afterFetch = nil; hook?()
        if waits { for _ in 0..<200 { await Task.yield() } }
        return all
    }

    func save(_ rows: [SyncRow], in table: SyncTable) async throws {
        if offline { throw CloudError.offline }
        if rows.contains(where: refuse) { throw CloudError.rejected(400) }
        #expect(Set(rows.map { Set($0.keys) }).count == 1)  // PostgREST needs the same columns in every row
        for row in rows { put(row, in: table) }
        let hook = duringSave; duringSave = nil; hook?()
    }

    func markDeleted(_ rows: [SyncRow], in table: SyncTable) async throws {
        if offline { throw CloudError.offline }
        for var row in rows where tables[table]?[text(row["id"])] != nil {
            row["deleted_at"] = row["edited_at"]
            if table == .transactions { for name in ["amount_sen", "merchant", "note", "raw_notification_text"] { row[name] = .null } }
            put(row, in: table)
        }
    }

    private func put(_ row: SyncRow, in table: SyncTable) {
        let id = text(row["id"])
        var stored = tables[table]?[id] ?? [:]
        if let old = stored["edited_at"], text(old) >= text(row["edited_at"]) { return }
        let created = stored["created_at"]
        // Through text and back, like the real thing.
        let wire = try! JSONDecoder().decode(SyncRow.self, from: JSONEncoder().encode(row))
        stored.merge(wire) { _, new in new }
        if let created { stored["created_at"] = created }
        clock += 1
        stored["updated_at"] = .string(SyncTime.string(Date(timeIntervalSince1970: Double(clock))))
        tables[table, default: [:]][id] = stored
    }

    func live(_ table: SyncTable) -> [SyncRow] { (tables[table] ?? [:]).values.filter { $0["deleted_at"] ?? .null == .null } }
}

func text(_ json: JSON?) -> String { if case .string(let v)? = json { v } else { "" } }

/// Two phones, one account. All data is synthetic.
@MainActor final class Phone {
    let container: ModelContainer
    let engine: SyncEngine
    /// The data on screen: another one after someone else signs in.
    var repo: Repository { engine.repository }

    init(_ server: any SyncServer, clock: Clock) throws {
        container = try Store.container(inMemory: true)
        let suite = "trekk.tests.\(UUID().uuidString)"
        let repo = Repository(context: container.mainContext, now: { clock.tick() }, defaults: UserDefaults(suiteName: suite)!)
        engine = SyncEngine(repository: repo, server: server)
        try repo.seedDefaultCategoriesIfNeeded()
    }

    /// Data recorded before the login is added to the account, unless the user keeps it `apart`.
    func logIn(_ user: String = "user-a", email: String = "a@example.com", apart: Bool = false) async throws {
        try await engine.accept(CloudSession(accessToken: "", refreshToken: "", expiresAt: .distantFuture, userID: user, email: email))
        guard engine.offersGuestData, !apart else { return }
        #expect(engine.addGuestData() == nil)
        await engine.sync()
    }

    func bankAlert(_ account: Trekk.Account, sen: Int, _ type: TransactionType = .expense, merchant: String?, at date: Date,
                   method: PaymentMethod = .qr) throws -> Trekk.Transaction {
        try repo.addNotificationTransaction(TransactionDraft(type: type, amountSen: sen, occurredAt: date, accountID: account.id,
            merchant: merchant, source: .notification, paymentMethod: method), rawText: "synthetic")
    }

    func account(_ name: String) throws -> Trekk.Account { try #require(try repo.accounts().first { $0.name == name }) }
    func confirmed() throws -> [Trekk.Transaction] { try repo.transactions().filter { $0.status == .confirmed } }
}

@MainActor final class Clock {
    var time = Date(timeIntervalSince1970: 1_800_000_000.123_456)
    func tick() -> Date { time += 1.5; return time }
}

@MainActor @Suite("Sync") struct SyncTests {
    let server = FakeServer()
    let clock = Clock()

    func expense(_ account: Trekk.Account, _ sen: Int, _ merchant: String = "Synthetic Shop") -> TransactionDraft {
        TransactionDraft(type: .expense, amountSen: sen, occurredAt: clock.time, accountID: account.id, merchant: merchant)
    }

    @Test func nothingIsQueuedWithoutAnAccount() async throws {
        let phone = try Phone(server, clock: clock)
        let account = try phone.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        try phone.repo.addTransaction(expense(account, 100))
        await phone.engine.sync()
        #expect(try phone.repo.queuedChanges().isEmpty)
        #expect(server.tables.isEmpty)
    }

    /// Every kind of record and every field, uploaded and restored on an empty phone.
    @Test func restoresEverythingOnANewPhone() async throws {
        let a = try Phone(server, clock: clock)
        let plan = try fillWithEverything(a.repo)
        try await a.logIn()
        #expect(a.engine.status == .idle)
        #expect(try a.repo.queuedChanges().isEmpty)
        let b = try Phone(server, clock: clock)
        try await b.logIn()
        try expectSame(a, b, plan: plan)

        // Nothing changed, so another round uploads nothing.
        let before = server.clock
        await a.engine.sync(); await b.engine.sync(); await a.engine.sync()
        #expect(server.clock == before)
    }

    /// The same against the real project, with a throwaway login from the environment. Skipped otherwise.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TREKK_LIVE_EMAIL"] != nil))
    func restoresEverythingThroughSupabase() async throws {
        let env = ProcessInfo.processInfo.environment
        let login = ["email": env["TREKK_LIVE_EMAIL"] ?? "", "password": env["TREKK_LIVE_PASSWORD"] ?? ""]
        func client() async throws -> CloudClient {
            let client = CloudClient(session: nil, store: { _ in })
            client.use(try await client.token("password", login))
            return client
        }
        clock.time = Date(timeIntervalSinceNow: -3_600)
        let first = try await client()
        let a = try Phone(first, clock: clock)
        let plan = try fillWithEverything(a.repo)
        try await a.engine.accept(try #require(first.session))
        #expect(a.engine.status == .idle)
        #expect(a.engine.refused == 0)
        #expect(try a.repo.queuedChanges().isEmpty)

        let second = try await client()
        var stale = try #require(second.session)
        stale.expiresAt = .distantPast  // forces a token refresh, shared by everything that follows
        second.use(stale)
        let b = try Phone(second, clock: clock)
        try await b.engine.accept(stale)
        #expect(b.engine.status == .idle)
        #expect(second.session?.refreshToken != stale.refreshToken)
        try expectSame(a, b, plan: plan)

        // An edit, a deletion and an older edit that must lose.
        let account = try a.account("Synthetic Bank")
        let x = try a.repo.addTransaction(expense(account, 100)), y = try a.repo.addTransaction(expense(account, 200))
        await a.engine.sync(); await b.engine.sync()
        try a.repo.updateTransaction(id: x.id, expense(account, 111))
        try b.repo.updateTransaction(id: x.id, expense(account, 222))
        try b.repo.deleteTransaction(id: y.id)
        await b.engine.sync(); await a.engine.sync(); await b.engine.sync()
        for phone in [a, b] {
            #expect(try phone.repo.transactions().first { $0.id == x.id }?.amountSen == 222)
            #expect(try phone.repo.transactions().first { $0.id == y.id } == nil)
        }
        try expectSame(a, b, plan: plan)

        let balances = Dictionary(uniqueKeysWithValues: try a.repo.accounts().filter { $0.provider != .paylater }.map {
            ($0.name, try! a.repo.balanceSen(for: $0.id)) })
        print("LIVE_BALANCES \(String(decoding: try JSONEncoder().encode(balances), as: UTF8.self))")
    }

    /// Run after the Android app logged "ANDROID LIVE TEST" (RM6.54) to the same login.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TREKK_LIVE_ANDROID"] != nil))
    func readsWhatAndroidLogged() async throws {
        let env = ProcessInfo.processInfo.environment
        let client = CloudClient(session: nil, store: { _ in })
        client.use(try await client.token("password", ["email": env["TREKK_LIVE_EMAIL"] ?? "", "password": env["TREKK_LIVE_PASSWORD"] ?? ""]))
        clock.time = .now
        let phone = try Phone(client, clock: clock)
        try await phone.engine.accept(try #require(client.session))
        let row = try #require(try phone.confirmed().first { $0.merchant == "ANDROID LIVE TEST" })
        let account = try phone.account("Synthetic Bank")
        #expect(row.amountSen == 654 && row.accountID == account.id && row.source == .notification && row.loggedBy != nil)
        #expect(row.createdAt == row.updatedAt)  // so the background categoriser still looks at it
        #expect(try phone.account("Synthetic Android").provider == .ryt)
        #expect(try phone.repo.balanceSen(for: account.id) == Int(env["TREKK_LIVE_ANDROID"] ?? ""))
    }

    /// The browser login's last step: a code and its secret become a session, once.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TREKK_LIVE_CODE"] != nil))
    func loginCodeBecomesASession() async throws {
        let env = ProcessInfo.processInfo.environment
        let client = CloudClient(session: nil, store: { _ in })
        let body = ["auth_code": env["TREKK_LIVE_CODE"] ?? "", "code_verifier": "wrong-verifier-wrong-verifier-wrong-verifier"]
        await #expect(throws: CloudError.self) { try await client.token("pkce", body) }
        let session = try await client.token("pkce", body.merging(["code_verifier": env["TREKK_LIVE_VERIFIER"] ?? ""]) { _, new in new })
        #expect(session.email == env["TREKK_LIVE_EMAIL"])
        // "Delete Account and Cloud Data" with that login: nothing is left and the login is dead.
        client.use(session)
        #expect(try await !client.rows(in: .transactions, since: nil).isEmpty)
        try await client.deleteAccount()
        await #expect(throws: CloudError.rejected(400)) { try await client.token("refresh_token", ["refresh_token": session.refreshToken]) }
    }

    /// A logged-in phone updates: the file build 69 wrote, with changes waiting to go up, opens with everything in it.
    @Test func aStoreFromBeforeProfilesOpensUnchanged() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trekk-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("store.sqlite")
        let defaults = UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!
        defaults.set("user-a", forKey: Repository.userKey)
        defaults.set("a@example.com", forKey: Repository.emailKey)
        let shipped: [any PersistentModel.Type] = [
            AccountModel.self, CategoryModel.self, TransactionModel.self, BudgetModel.self, SavingsGoalModel.self,
            RecurringTransactionModel.self, SubscriptionModel.self, PayLaterAccountModel.self, PayLaterPurchaseModel.self, SyncChangeModel.self]
        let types = Repository.syncModels.filter { $0.table != .profiles && $0.table != .items }
        #expect(types.count == shipped.count - 1)

        func contents(_ repo: Repository) throws -> ([[String: SyncRow]], [Trekk.Transaction], [Int], [String: UUID]) {
            (try types.map { try rows($0, repo) }, try repo.transactions().sorted { $0.id.uuidString < $1.id.uuidString },
             try repo.accounts().sorted { $0.name < $1.name }.map { try repo.balanceSen(for: $0.id) },
             try repo.queuedChanges().mapValues(\.mutationID))
        }
        let before = try {
            let schema = Schema(shipped)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let repo = Repository(context: container.mainContext, now: { clock.tick() }, defaults: defaults)
            try repo.seedDefaultCategoriesIfNeeded()
            _ = try fillWithEverything(repo, profile: false)
            return try withExtendedLifetime(container) { try contents(repo) }
        }()
        #expect(before.0.allSatisfy { !$0.isEmpty } && !before.3.isEmpty)

        let container = try Store.container(url: url)
        let repo = Repository(context: container.mainContext, now: { clock.tick() }, defaults: defaults)
        #expect(!repo.isFirstTime)
        let after = try contents(repo)
        #expect(after.0 == before.0)
        #expect(after.1 == before.1)
        #expect(after.2 == before.2)
        #expect(after.3 == before.3)

        // It still works: the new record saves, and the waiting changes reach the cloud.
        try repo.setUsername("Synthetic")
        let engine = SyncEngine(repository: repo, server: server)
        await engine.sync()
        #expect(engine.status == .idle)
        #expect(try repo.queuedChanges().isEmpty)
        #expect(server.live(.profiles).count == 1)
        #expect(server.live(.transactions).count == before.1.count)
        withExtendedLifetime(container) {}
    }

    private func fillWithEverything(_ repo: Repository, profile: Bool = true) throws -> PayLaterPurchase {
        let bank = try repo.createAccount(name: "Synthetic Bank", provider: .ryt, startingBalanceSen: 100_000)
        let wallet = try repo.createAccount(name: "Synthetic Wallet", provider: .tng)
        let food = try #require(try repo.categories().first { $0.name == "Food" })
        let pets = try repo.createCategory(name: "Pets", symbolName: "pawprint", colorHex: 0x123456)
        let spent = try repo.addTransaction(TransactionDraft(type: .expense, amountSen: 1_250, occurredAt: clock.time,
            accountID: bank.id, categoryID: food.id, merchant: "Kedai “Ujian” ☕️", note: "note", paymentMethod: .qr))
        try repo.addTransaction(TransactionDraft(type: .refund, amountSen: 250, occurredAt: clock.time, accountID: bank.id,
                                                  linkedTransactionID: spent.id))
        try repo.addTransaction(TransactionDraft(type: .transfer, amountSen: 5_000, occurredAt: clock.time, accountID: bank.id,
                                                  destinationAccountID: wallet.id))
        try repo.addReviewItem(accountID: bank.id, source: .notification, reason: "Unrecognised", rawText: "synthetic RM1.00 alert")
        try repo.adjustBalance(accountID: wallet.id, to: 7_777)
        try repo.setBudget(categoryID: nil, limitSen: 200_000)
        try repo.setBudget(categoryID: pets.id, limitSen: 5_000)
        try repo.saveGoal(name: "Trip", targetSen: 300_000, savedSen: 1_000)
        try repo.createRecurringTransaction(type: .income, amountSen: 400_000, accountID: bank.id, categoryID: nil,
                                              merchant: "Synthetic Employer", note: nil, firstDueDate: clock.time + 86_400 * 10)
        var sub = Subscription(name: "Synthetic Music", amountSen: 1_490, logo: Data([1, 2, 3]), nextBillingDate: clock.time)
        sub.showsInBills = true; sub.payment = .onCheck; sub.accountID = bank.id
        try repo.saveSubscription(sub)
        let bill = try #require(try repo.context.fetch(FetchDescriptor<SubscriptionModel>()).first?.value)
        try repo.tickSubscriptionBill(id: bill.id, billingDate: bill.nextBillingDate)
        let later = try repo.payLaterAccountID(for: .spaylater, firstDue: clock.time + 86_400 * 30)
        let plan = try repo.savePayLaterPurchase(PayLaterPurchase(accountID: later, item: "Synthetic Phone", purchaseDate: clock.time,
            originalPriceSen: 30_000, downPaymentSen: 3_000, downPaymentAccountID: bank.id, schedule: (1...3).map {
                PayLaterInstalment(number: $0, dueDate: clock.time + Double($0) * 86_400 * 30, amountSen: 9_000) }))
        try repo.addPayLaterAdjustment(purchaseID: plan.id, PayLaterAdjustment(kind: .refund, date: clock.time, principalDeltaSen: -500, feeDeltaSen: 0))
        try repo.recordPayLaterPayment(accountID: later, fromAccountID: bank.id, amountSen: 9_000, date: clock.time, note: nil,
                                         purchaseID: plan.id, instalment: 1)
        if profile {
            try repo.setUsername("Synthetic 😀")
            try repo.setProfilePicture(Data([1, 2, 3]))
            // Everything added after profiles: details on each kind of record, and an item.
            let details = Data(#"{"synthetic":[1,"two",true]}"#.utf8)
            for model in try repo.context.fetch(FetchDescriptor<AccountModel>()) { model.extraData = details }
            for model in try repo.context.fetch(FetchDescriptor<CategoryModel>()) { model.extraData = details }
            for model in try repo.context.fetch(FetchDescriptor<BudgetModel>()) { model.extraData = details }
            for model in try repo.context.fetch(FetchDescriptor<SavingsGoalModel>()) { model.extraData = details }
            for model in try repo.context.fetch(FetchDescriptor<RecurringTransactionModel>()) { model.extraData = details }
            for model in try repo.context.fetch(FetchDescriptor<SubscriptionModel>()) { model.extraData = details }
            for model in try repo.context.fetch(FetchDescriptor<TransactionModel>()) { model.extraData = details }
            try repo.save(ItemsTests.Sample(name: "Synthetic", accountID: bank.id))
        }
        repo.defaults.set(50_000, forKey: "trekk.cashBufferSen")
        return plan
    }

    private func expectSame(_ a: Phone, _ b: Phone, plan: PayLaterPurchase) throws {
        // Compared as the rows that go over the wire: all fields of all records.
        for type in Repository.syncModels {
            let left = try rows(type, a), right = try rows(type, b)
            #expect(!left.isEmpty, "\(type.table) wasn't covered")
            #expect(left == right, "\(type.table)")
        }
        for account in try a.repo.accounts() {
            #expect(try b.repo.balanceSen(for: account.id) == a.repo.balanceSen(for: account.id), "\(account.name)")
        }
        #expect(try b.repo.payLaterLedger().remainingSen(for: plan.id) == a.repo.payLaterLedger().remainingSen(for: plan.id))
        #expect(b.repo.defaults.integer(forKey: "trekk.cashBufferSen") == 50_000)
        #expect(try b.repo.categories().count == a.repo.categories().count)
    }

    private func rows(_ type: any SyncModel.Type, _ phone: Phone) throws -> [String: SyncRow] { try rows(type, phone.repo) }

    private func rows(_ type: any SyncModel.Type, _ repo: Repository) throws -> [String: SyncRow] {
        func read<M: SyncModel>(_ type: M.Type) throws -> [String: SyncRow] {
            Dictionary(uniqueKeysWithValues: try repo.context.fetch(FetchDescriptor<M>()).map { model in
                (model.id.uuidString, Dictionary(uniqueKeysWithValues: type.fields.filter { $0.name != "edited_at" }.map { ($0.name, $0.read(model)) }))
            })
        }
        return try read(type)
    }

    func twoPhones() async throws -> (Phone, Phone, Trekk.Account) {
        let a = try Phone(server, clock: clock)
        let account = try a.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        try await a.logIn()
        let b = try Phone(server, clock: clock)
        try await b.logIn()
        return (a, b, account)
    }

    @Test func offlineEditsAndDeletionsTravelLater() async throws {
        let (a, b, account) = try await twoPhones()
        let first = try a.repo.addTransaction(expense(account, 100)), second = try a.repo.addTransaction(expense(account, 200))
        await a.engine.sync(); await b.engine.sync()
        #expect(try b.confirmed().count == 2)

        server.offline = true
        try b.repo.deleteTransaction(id: first.id)
        try b.repo.updateTransaction(id: second.id, expense(account, 250, "Edited"))
        try b.repo.addTransaction(expense(account, 300))
        await b.engine.sync()
        #expect(b.engine.status == .failed(CloudError.offline.message))
        #expect(try b.confirmed().count == 2)
        server.offline = false
        await b.engine.sync(); await a.engine.sync()
        #expect(try Set(a.confirmed().compactMap(\.amountSen)) == [250, 300])
        #expect(try a.repo.balanceSen(for: account.id) == -550)
        #expect(server.tables[.transactions]?[first.id.uuidString.lowercased()]?["merchant"] == .null)
    }

    @Test func theLatestEditWinsWhateverSyncsFirst() async throws {
        let (a, b, account) = try await twoPhones()
        let t = try a.repo.addTransaction(expense(account, 100))
        await a.engine.sync(); await b.engine.sync()
        try a.repo.updateTransaction(id: t.id, expense(account, 111))  // older, uploaded last
        try b.repo.updateTransaction(id: t.id, expense(account, 222))
        await b.engine.sync(); await a.engine.sync(); await b.engine.sync()
        #expect(try a.confirmed().map(\.amountSen) == [222])
        #expect(try b.confirmed().map(\.amountSen) == [222])
    }

    @Test func anEditDuringTheUploadIsNotLost() async throws {
        let (a, b, account) = try await twoPhones()
        let t = try a.repo.addTransaction(expense(account, 100))
        server.duringSave = { try! a.repo.updateTransaction(id: t.id, self.expense(account, 999)) }
        await a.engine.sync()
        #expect(try a.repo.queuedChanges().count == 1)
        await a.engine.sync(); await b.engine.sync()
        #expect(try b.confirmed().map(\.amountSen) == [999])
    }

    /// The created and edited times must survive, or the background categoriser would skip synced rows.
    @Test func syncedRowsStillCountAsUnedited() async throws {
        let (a, b, account) = try await twoPhones()
        _ = try a.bankAlert(account, sen: 500, merchant: "ZZ Synthetic Unknown", at: clock.time)
        await a.engine.sync(); await b.engine.sync(); await a.engine.sync()
        #expect(try a.repo.loggedExpensesNeedingCategory().count == 1)
        #expect(try b.repo.loggedExpensesNeedingCategory().count == 1)
    }

    @Test func firstLoginWithDataOnBothSidesMerges() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        let bankA = try a.repo.createAccount(name: "Ryt Bank", provider: .ryt, startingBalanceSen: 10_000)
        let bankB = try b.repo.createAccount(name: "ryt bank", provider: .ryt, startingBalanceSen: 99)
        _ = try b.repo.createAccount(name: "Cash", provider: .cash)
        _ = try a.repo.createAccount(name: "Cash", provider: .other)  // same name, different kind: both stay
        let foodB = try #require(try b.repo.categories().first { $0.name == "Food" })
        try a.repo.addTransaction(expense(bankA, 100, "From A"))
        var draft = expense(bankB, 200, "From B"); draft.categoryID = foodB.id
        try b.repo.addTransaction(draft)
        try a.repo.setBudget(categoryID: nil, limitSen: 1_000)
        try b.repo.setBudget(categoryID: nil, limitSen: 2_000)
        try b.repo.setBudget(categoryID: foodB.id, limitSen: 3_000)
        try a.repo.setBudget(categoryID: try #require(try a.repo.categories().first { $0.name == "Food" }).id, limitSen: 4_000)
        try a.repo.saveGoal(name: "Trip", targetSen: 10, savedSen: 1)
        try b.repo.saveGoal(name: "trip", targetSen: 20, savedSen: 2)

        try await a.logIn(); try await b.logIn()
        for _ in 0..<2 { await a.engine.sync(); await b.engine.sync() }

        for phone in [a, b] {
            #expect(try phone.repo.categories().count == Repository.defaultCategoryNames.count)
            #expect(try phone.repo.accounts().map(\.name).sorted() == ["Cash", "Cash 2", "Ryt Bank"])
            #expect(try phone.repo.balanceSen(for: phone.account("Ryt Bank").id) == 9_700)
            let food = try #require(try phone.repo.categories().first { $0.name == "Food" })
            #expect(try phone.confirmed().first { $0.merchant == "From B" }?.categoryID == food.id)
            #expect(try phone.repo.budgets().first { $0.categoryID == nil }?.limitSen == 2_000)
            #expect(try phone.repo.budgets().first { $0.categoryID == food.id }?.limitSen == 4_000)
            #expect(try phone.repo.budgets().count == 2)
            #expect(try phone.repo.goals().count == 2)
            #expect(try phone.repo.queuedChanges().isEmpty)
        }
        #expect(try Set(a.repo.accounts().map(\.id)) == Set(b.repo.accounts().map(\.id)))
        #expect(try Set(a.repo.categories().map(\.id)) == Set(b.repo.categories().map(\.id)))
    }

    @Test func aNewPhoneDoesNotBringBackDeletedStarterCategories() async throws {
        let a = try Phone(server, clock: clock)
        try a.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        try a.repo.deleteCategory(id: try #require(try a.repo.categories().first { $0.name == "Health" }).id)
        try await a.logIn()
        let b = try Phone(server, clock: clock)
        try await b.logIn()
        await a.engine.sync()
        #expect(try !b.repo.categories().contains { $0.name == "Health" })
        #expect(try !a.repo.categories().contains { $0.name == "Health" })
    }

    // MARK: One payment, two phones

    @Test func onePaymentLoggedByBothPhonesCountsOnce() async throws {
        let (a, b, account) = try await twoPhones()
        _ = try a.bankAlert(account, sen: 1_234, merchant: "Synthetic Shop", at: clock.time)
        _ = try b.bankAlert(account, sen: 1_234, merchant: "SYNTHETIC SHOP", at: clock.time + 60)
        try await settle(a, b)
        for phone in [a, b] { #expect(try phone.repo.balanceSen(for: account.id) == -1_234) }
        #expect(try a.confirmed().map(\.id) == b.confirmed().map(\.id))
    }

    @Test func twoRealPaymentsLoggedByBothPhonesStayTwo() async throws {
        let (a, b, account) = try await twoPhones()
        for offset in [0.0, 90] {
            _ = try a.bankAlert(account, sen: 500, merchant: "Synthetic Shop", at: clock.time + offset)
            _ = try b.bankAlert(account, sen: 500, merchant: "Synthetic Shop", at: clock.time + offset + 5)
            if offset == 0 { try await settle(a, b) }
        }
        try await settle(a, b)
        for phone in [a, b] { #expect(try phone.repo.balanceSen(for: account.id) == -1_000) }
    }

    /// Phone B saw a second payment that phone A missed, after the first was already matched.
    @Test func aSecondPaymentSeenByOnlyOnePhoneIsKept() async throws {
        let (a, b, account) = try await twoPhones()
        _ = try a.bankAlert(account, sen: 500, merchant: "Synthetic Shop", at: clock.time)
        _ = try b.bankAlert(account, sen: 500, merchant: "Synthetic Shop", at: clock.time + 5)
        try await settle(a, b)
        _ = try b.bankAlert(account, sen: 500, merchant: "Synthetic Shop", at: clock.time + 90)
        try await settle(a, b)
        for phone in [a, b] { #expect(try phone.repo.balanceSen(for: account.id) == -1_000) }
    }

    @Test func differentShopsGoToReviewAndAConfirmedAnswerStays() async throws {
        let (a, b, account) = try await twoPhones()
        _ = try a.bankAlert(account, sen: 700, merchant: "Synthetic One", at: clock.time)
        let other = try b.bankAlert(account, sen: 700, merchant: "Synthetic Two", at: clock.time + 20)
        try await settle(a, b)
        #expect(try a.repo.reviewItems().map(\.id) == [other.id])
        #expect(try b.repo.reviewItems().map(\.id) == [other.id])
        try a.repo.updateTransaction(id: other.id, expense(account, 700, "Synthetic Two"))
        try await settle(a, b)
        let c = try Phone(server, clock: clock)
        try await c.logIn()
        for phone in [a, b, c] {
            #expect(try phone.repo.reviewItems().isEmpty)
            #expect(try phone.repo.balanceSen(for: account.id) == -1_400)
        }
    }

    @Test func eachPhoneSeesOneSideOfATransfer() async throws {
        let (a, b, account) = try await twoPhones()
        let second = try a.repo.createAccount(name: "Synthetic Wallet", provider: .tng)
        try await settle(a, b)
        _ = try a.bankAlert(account, sen: 2_000, .expense, merchant: "SYNTHETIC PERSON", at: clock.time, method: .bankTransfer)
        _ = try b.bankAlert(second, sen: 2_000, .income, merchant: "SYNTHETIC PERSON", at: clock.time + 30, method: .bankTransfer)
        try await settle(a, b)
        for phone in [a, b] {
            let rows = try phone.confirmed()
            #expect(rows.count == 1)
            #expect(rows.first?.type == .transfer)
            #expect(rows.first?.accountID == account.id && rows.first?.destinationAccountID == second.id)
        }
    }

    @Test func unreadableAlertOnBothPhonesIsReviewedOnce() async throws {
        let (a, b, account) = try await twoPhones()
        try a.repo.addReviewItem(accountID: account.id, source: .notification, reason: "Unrecognised", rawText: "synthetic RM5.00")
        try b.repo.addReviewItem(accountID: account.id, source: .notification, reason: "Unrecognised", rawText: "synthetic RM5.00")
        try await settle(a, b)
        for phone in [a, b] { #expect(try phone.repo.reviewItems().count == 1) }
    }

    @Test func manualEntriesAreNeverTreatedAsDuplicates() async throws {
        let (a, b, account) = try await twoPhones()
        try a.repo.addTransaction(expense(account, 500)); try b.repo.addTransaction(expense(account, 500))
        try await settle(a, b)
        #expect(try a.confirmed().count == 2)
    }

    @Test func automaticPaymentsMadeOnTwoPhonesAreOne() async throws {
        let (a, b, account) = try await twoPhones()
        try a.repo.createRecurringTransaction(type: .expense, amountSen: 900, accountID: account.id, categoryID: nil,
                                              merchant: "Synthetic Rent", note: nil, firstDueDate: clock.time + 86_400)
        var sub = Subscription(name: "Synthetic Music", amountSen: 100, nextBillingDate: clock.time + 86_400)
        sub.showsInBills = true; sub.payment = .automatic; sub.accountID = account.id
        try a.repo.saveSubscription(sub)
        try await settle(a, b)
        clock.time += 86_400 * 3
        for phone in [a, b] {  // both open offline on the due date
            try phone.repo.generateDueRecurringTransactions()
            try phone.repo.generateDueSubscriptionPayments()
        }
        try await settle(a, b)
        for phone in [a, b] {
            #expect(try phone.confirmed().count == 2)
            #expect(try phone.repo.balanceSen(for: account.id) == -1_000)
            try phone.repo.generateDueSubscriptionPayments()
            #expect(try phone.confirmed().count == 2)
        }
    }

    // MARK: Safety

    @Test func anAccountDeletedElsewhereButUsedHereComesBack() async throws {
        let (a, b, account) = try await twoPhones()
        server.offline = true
        try b.repo.addTransaction(expense(account, 100))
        server.offline = false
        try a.repo.deleteAccount(id: account.id)
        try await settle(a, b)
        for phone in [a, b] {
            #expect(try phone.repo.accounts().map(\.id) == [account.id])
            #expect(try phone.repo.balanceSen(for: account.id) == -100)
        }
    }

    @Test func anotherPersonsLoginOpensTheirOwnDataAndNeverUploadsThis() async throws {
        let (a, _, account) = try await twoPhones()
        let first = a.repo
        try a.repo.addTransaction(expense(account, 100))
        await a.engine.logOut()
        let theirs = server.tables
        server.tables = [:]  // user B's own, empty cloud
        try await a.logIn("user-b", email: "b@example.com")
        #expect(a.engine.isLoggedIn && a.repo !== first && a.repo.linkedUserID == "user-b")
        #expect(try a.repo.accounts().isEmpty && a.repo.transactions().isEmpty)
        #expect(try a.repo.categories().count == Repository.defaultCategoryNames.count)
        #expect(server.live(.transactions).isEmpty && server.live(.accounts).isEmpty)
        // What the first person hadn't uploaded waits for them.
        #expect(first.linkedUserID == "user-a")
        #expect(try first.queuedChanges().count == 1 && first.transactions().count == 1)
        await a.engine.logOut()
        server.tables = theirs
        try await a.logIn()
        #expect(a.repo === first && a.engine.unsavedChanges == 0 && server.live(.transactions).count == 1)
    }

    @Test func switchingLoginDuringASyncStopsIt() async throws {
        let (a, _, account) = try await twoPhones()
        try a.repo.addTransaction(expense(account, 100))
        let uploads = server.clock
        server.afterFetch = { a.repo.defaults.set("someone-else", forKey: Repository.userKey) }
        await a.engine.sync()
        #expect(server.clock == uploads)
    }

    @Test func loggingOutKeepsDataAndLaterEdits() async throws {
        let (a, b, account) = try await twoPhones()
        await a.engine.logOut()
        try a.repo.addTransaction(expense(account, 100))
        await a.engine.sync()
        #expect(server.live(.transactions).isEmpty)
        try await a.logIn()
        await b.engine.sync()
        #expect(try b.confirmed().count == 1)
    }

    @Test func oneRefusedRecordDoesNotBlockTheRest() async throws {
        let (a, b, account) = try await twoPhones()
        server.refuse = { text($0["merchant"]) == "Bad" }
        try a.repo.addTransaction(expense(account, 1, "Bad"))
        try a.repo.addTransaction(expense(account, 2, "Good"))
        await a.engine.sync(); await b.engine.sync()
        #expect(a.engine.refused == 1)
        #expect(try a.confirmed().count == 2)
        #expect(try b.confirmed().map(\.merchant) == ["Good"])
    }

    /// A field added to a stored record but not to its sync list would silently stay on one phone.
    @Test func everyStoredFieldIsSynced() throws {
        func plain(_ name: String) -> String {
            let name = name.lowercased().replacingOccurrences(of: "_", with: "")
            return name == "editedat" ? "updatedat" : name
        }
        for type in Repository.syncModels {
            func columns<M: SyncModel>(_ type: M.Type) -> Set<String> { Set(type.fields.map { plain($0.name) } + ["id"]) }
            let entity = try #require(Store.schema.entities.first { $0.name == String(describing: type) })
            let stored = Set(entity.attributes.map { attribute in
                var name = attribute.name
                for suffix in ["Raw", "Data"] where name.hasSuffix(suffix) { name.removeLast(suffix.count) }
                return plain(name)
            })
            #expect(stored == columns(type), "\(type.table): \(stored.symmetricDifference(columns(type)))")
        }
    }

    @Test func unknownColumnsAndValuesAreIgnored() async throws {
        let (a, b, account) = try await twoPhones()
        let t = try a.repo.addTransaction(expense(account, 100))
        await a.engine.sync()
        let id = t.id.uuidString.lowercased()
        server.tables[.transactions]![id]!["future_column"] = "x".json
        server.tables[.transactions]![id]!["amount_sen"] = "not a number".json
        await b.engine.sync()
        #expect(b.engine.status == .idle)
        #expect(try b.repo.transactions().count == 1)
    }

    @Test func timesKeepMicrosecondsAndReadPostgresFormat() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000.123_456)
        #expect(SyncTime.string(date) == "2027-01-15T08:00:00.123456Z")
        #expect(SyncTime.string(try #require(SyncTime.date("2027-01-15T08:00:00.12+00:00"))) == "2027-01-15T08:00:00.120000Z")
        #expect(SyncTime.date("2027-01-15T08:00:00+00:00") == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(UUID(stable: "trekk") == UUID(uuidString: "A817EA0F-5C62-843C-95EB-E62DBD36035D"))
        #expect(CloudClient.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")  // RFC 7636
    }

    @Test func welcomePageIsOnlyForFirstTimeUsers() async throws {
        // Kept to the end: a phone that is let go closes its store under the repository.
        let phones = try (0..<5).map { _ in try Phone(server, clock: Clock()) }  // starter categories only
        defer { withExtendedLifetime(phones) {} }
        #expect(phones[0].repo.isFirstTime)

        let answered = phones[1]
        answered.repo.defaults.set(true, forKey: Repository.welcomedKey)
        #expect(!answered.repo.isFirstTime)

        let used = phones[2]
        _ = try used.repo.createAccount(name: "Synthetic", provider: .cash)
        #expect(!used.repo.isFirstTime)

        let planner = phones[3]  // data, but no account or transaction
        planner.container.mainContext.insert(SavingsGoalModel.blank(UUID()))
        #expect(!planner.repo.isFirstTime)

        let linked = phones[4]
        try await linked.logIn()
        #expect(!linked.repo.isFirstTime)
        await linked.engine.logOut()
        #expect(!linked.repo.isFirstTime)
    }

    /// The Android phone gets an alert it can't read, this one logs the other bank: one transfer on both, whichever arrives last.
    @Test(arguments: [true, false]) func anUnreadAlertPairsWithTheOtherPhonesBank(alertFirst: Bool) async throws {
        let a = try Phone(server, clock: clock)
        let ryt = try a.repo.createAccount(name: "Synthetic Ryt", provider: .ryt, startingBalanceSen: 50_000)
        let bank = try a.repo.createAccount(name: "Synthetic Maybank", provider: .maybank)
        try await a.logIn()
        let b = try Phone(server, clock: clock)
        try await b.logIn()
        let at = clock.time
        func pay() async throws {
            _ = try a.bankAlert(ryt, sen: 10_000, merchant: "UJIAN", at: at, method: .bankTransfer)
            await a.engine.sync()
        }
        func alert() async throws {
            try b.repo.addReviewItem(accountID: bank.id, source: .notification, reason: "Unrecognised Maybank notification",
                                     rawText: "RM100.00 has been credited to your account")
            await b.engine.sync()
        }
        if alertFirst { try await alert(); try await pay() } else { try await pay(); try await alert() }
        try await settle(a, b)
        for phone in [a, b] {
            let t = try #require(try phone.confirmed().first)
            #expect(try phone.confirmed().count == 1)
            #expect(t.type == .transfer && t.accountID == ryt.id && t.destinationAccountID == bank.id)
            #expect(Ledger.totals(for: try phone.confirmed(), inMonthOf: at) == MonthTotals(spendingSen: 0, incomeSen: 0))
            #expect(try phone.repo.reviewItems().isEmpty)
            let half = try #require(try phone.repo.transactions().first { $0.rawNotificationText != nil })
            #expect(half.status == .discarded && half.reviewReason == OwnTransfers.halfReason)
            #expect(try phone.repo.balanceSen(for: ryt.id) == 40_000)
            #expect(try phone.repo.balanceSen(for: bank.id) == 10_000)
        }
        #expect(try a.repo.transactions() == b.repo.transactions())
    }

    /// A correction stamped with this phone's own time would look older than the row it corrects, and the cloud would drop it.
    @Test func correctionsCountWhenTheOtherPhonesClockIsAhead() async throws {
        let ahead = Clock()
        ahead.time = clock.time + 120
        let a = try Phone(server, clock: clock)
        let ryt = try a.repo.createAccount(name: "Synthetic Ryt", provider: .ryt)
        let bank = try a.repo.createAccount(name: "Synthetic Maybank", provider: .maybank)
        try await a.logIn()
        let b = try Phone(server, clock: ahead)
        try await b.logIn()
        let at = clock.time

        // An unread alert here, the readable half from the phone that is ahead.
        _ = try b.bankAlert(ryt, sen: 10_000, merchant: "UJIAN", at: at, method: .bankTransfer)
        await b.engine.sync()
        try a.repo.addReviewItem(accountID: bank.id, source: .notification, reason: "Unrecognised Maybank notification",
                                 rawText: "RM100.00 has been credited to your account")
        await a.engine.sync()
        #expect(server.live(.transactions).contains { $0["type"] == "transfer".json })

        // Both phones log one payment: this one drops the copy from the phone that is ahead.
        _ = try b.bankAlert(ryt, sen: 700, merchant: "KEDAI UJIAN", at: at)
        await b.engine.sync()
        _ = try a.bankAlert(ryt, sen: 700, merchant: "KEDAI UJIAN", at: at + 1)
        await a.engine.sync()
        #expect(server.live(.transactions).count { $0["amount_sen"] == 700.json && $0["status"] == "discarded".json } == 1)

        // Two readable halves: this one keeps its own and deletes the other phone's.
        _ = try b.bankAlert(bank, sen: 900, .income, merchant: "UJIAN", at: at, method: .bankTransfer)
        await b.engine.sync()
        _ = try a.bankAlert(ryt, sen: 900, merchant: "UJIAN", at: at + 1, method: .bankTransfer)
        await a.engine.sync()
        #expect(server.live(.transactions).count { $0["amount_sen"] == 900.json } == 1)

        try await settle(a, b)
        #expect(try a.repo.transactions() == b.repo.transactions())
        for phone in [a, b] {
            #expect(try phone.confirmed().compactMap(\.type).sorted { $0.rawValue < $1.rawValue } == [.expense, .transfer, .transfer])
            #expect(try phone.repo.reviewItems().isEmpty)
        }
    }

    /// What the user does last wins, even right after the phone that is ahead changed the same row.
    @Test func ownEditsCountWhenTheOtherPhonesClockIsAhead() async throws {
        let ahead = Clock()
        ahead.time = clock.time + 3_600
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: ahead)
        let bank = try a.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        let row = try a.repo.addTransaction(expense(bank, 100))
        try await a.logIn()
        try await b.logIn()
        try b.repo.updateTransaction(id: row.id, expense(bank, 200))
        try b.repo.updateAccount(id: bank.id, name: "From b", provider: .ryt)
        try await settle(b, a)
        try a.repo.updateTransaction(id: row.id, expense(bank, 300))
        try a.repo.updateAccount(id: bank.id, name: "From a", provider: .ryt)
        // Edited again before the first edit has gone up.
        try a.repo.updateTransaction(id: row.id, expense(bank, 400))
        try await settle(a, b)
        #expect(try a.repo.transactions() == b.repo.transactions())
        for phone in [a, b] {
            #expect(try phone.repo.transactions().map(\.amountSen) == [400])
            #expect(try phone.repo.accounts().map(\.name) == ["From a"])
        }
    }

    /// Moving rows off a duplicate account or category is a correction too.
    @Test func mergingDuplicatesCountsWhenTheOtherPhonesClockIsAhead() async throws {
        let ahead = Clock()
        ahead.time = clock.time + 3_600
        let phones = [try Phone(server, clock: clock), try Phone(server, clock: ahead)]
        for (phone, time) in zip(phones, [clock, ahead]) {
            let bank = try phone.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
            let pets = try phone.repo.createCategory(name: "Pets")
            var draft = expense(bank, 700, "KEDAI UJIAN")
            draft.categoryID = pets.id
            try phone.repo.addTransaction(draft)
            let later = try phone.repo.payLaterAccountID(for: .spaylater, firstDue: time.time)
            var plan = PayLaterPurchase(accountID: later, item: "Synthetic Phone", purchaseDate: time.time)
            plan.originalPriceSen = 30_000
            plan.schedule = PayLaterMath.schedule(total: 30_000, count: 3, firstDue: time.time)
            plan.categoryID = pets.id
            plan.paidFromAccountID = bank.id
            try phone.repo.savePayLaterPurchase(plan)
        }
        let (a, b) = (phones[0], phones[1])
        try await b.logIn()
        try await a.logIn()
        // An empty phone gets what the cloud holds, before the phone that is ahead can put anything right.
        let c = try Phone(server, clock: clock)
        try await c.logIn()
        for phone in [a, c] {
            let bank = try phone.account("Synthetic Bank").id
            let pets = try #require(try phone.repo.categories().first { $0.name == "Pets" }).id
            #expect(try phone.repo.transactions().map(\.accountID) == [bank, bank])
            #expect(try phone.repo.transactions().map(\.categoryID) == [pets, pets])
            #expect(try phone.repo.payLaterPurchases().map(\.paidFromAccountID) == [bank, bank])
            #expect(try phone.repo.payLaterPurchases().map(\.categoryID) == [pets, pets])
        }
        try await settle(a, b)
        #expect(Set(try a.repo.transactions().map(\.accountID)) == Set(try b.repo.transactions().map(\.accountID)))
        #expect(Set(try a.repo.payLaterPurchases().map(\.accountID)) == Set(try b.repo.payLaterPurchases().map(\.accountID)))
    }

    private func settle(_ a: Phone, _ b: Phone) async throws {
        for _ in 0..<3 { await a.engine.sync(); await b.engine.sync() }
        #expect(a.engine.status == .idle && b.engine.status == .idle)
        #expect(try a.repo.queuedChanges().isEmpty && b.repo.queuedChanges().isEmpty)
    }
}
