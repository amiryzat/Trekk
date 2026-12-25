import Foundation
import Observation
import SwiftData
import UIKit

/// Keeps this phone and the cloud copy in step: fetch, apply, tidy, upload. The phone's own store stays the one the
/// app reads, so every failure here only means "later".
@MainActor @Observable final class SyncEngine {
    static let shared = SyncEngine(repository: Repository(context: Store.shared.mainContext))

    enum Status: Equatable { case idle, syncing, failed(String) }

    private(set) var status: Status = .idle
    private(set) var lastSynced: Date?
    private(set) var email: String? { didSet { name = email == nil ? nil : client.session?.name } }
    /// The name on the Google account.
    private(set) var name: String?
    /// Records the server refused. They stay on the phone and are tried again next launch.
    private(set) var refused = 0
    /// Someone else's login on a phone that holds data. Waits for the user's choice.
    var switching: CloudSession?

    var isLoggedIn: Bool { email != nil }

    private let repository: Repository
    private let client: CloudClient
    private let server: any SyncServer
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var stuck = Set<String>()

    init(repository: Repository, server: (any SyncServer)? = nil, config: URLSessionConfiguration = .ephemeral) {
        self.repository = repository
        // The Keychain outlives a deleted app. Without the link the login is a leftover, so don't use it.
        let session = server == nil ? SessionKeychain.load() : nil
        let keep = repository.linkedUserID != nil && session?.userID == repository.linkedUserID
        let isReal = server == nil  // tests must not touch the Keychain
        client = CloudClient(session: keep ? session : nil, config: config) { if isReal { SessionKeychain.save($0) } }
        if session != nil, !keep { SessionKeychain.save(nil) }
        self.server = server ?? client
        email = server == nil ? client.session?.email : repository.linkedEmail
        name = client.session?.name
        lastSynced = repository.defaults.object(forKey: "trekk.sync.last") as? Date
        if server == nil { Repository.onQueuedChange = { [weak self] in self?.schedule() } }
    }

    // MARK: Account

    /// `browser` opens the login page and returns the address it came back with.
    func logIn(browser: (URL) async throws -> URL) async {
        status = .syncing
        do {
            guard try await client.isOn("google") else { throw CloudError.notSetUp }
            let login = CloudClient.startLogin()
            let callback: URL
            do { callback = try await browser(login.url) } catch { throw CloudError.cancelled }
            try await accept(try await client.finish(login, callback: callback))
        } catch CloudError.cancelled { status = .idle } catch { fail(error) }
    }

    /// For someone who already set a password in Profile. New accounts are made with Google only.
    func logIn(email: String, password: String) async {
        status = .syncing
        do {
            let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
            try await accept(try await client.token("password", ["email": email, "password": password]))
        } catch { fail(error) }
    }

    /// Nil until the server has answered.
    private(set) var passwordLoginIsOn: Bool?

    func checkPasswordLogin() async { if let isOn = try? await client.isOn("email") { passwordLoginIsOn = isOn } }

    func hasPassword() async throws -> Bool { try await client.hasPassword() }

    func setPassword(_ password: String) async throws { try await client.setPassword(password) }

    /// Same person, or a phone never linked: continue. Anyone else has to be confirmed first.
    func accept(_ session: CloudSession) async throws {
        let sameUser = repository.linkedUserID == session.userID
        // The account was deleted and made again by the same person: everything goes up afresh.
        let samePerson = !session.email.isEmpty && repository.linkedEmail?.lowercased() == session.email.lowercased()
        if repository.linkedUserID != nil, !sameUser, !samePerson {
            switching = session
            status = .idle
            return
        }
        if !sameUser { try repository.link(userID: session.userID, email: session.email) }
        use(session)
        await sync()
    }

    var unsavedChanges: Int { (try? repository.queuedChanges().count) ?? 0 }

    /// Replaces the other person's data on this phone with the new login's. They keep their cloud copy.
    func confirmSwitch() async {
        guard let session = switching else { return }
        switching = nil
        do {
            try repository.eraseForAccountSwitch()
            try repository.link(userID: session.userID, email: session.email)
            use(session)
            await sync()
            try repository.restoreStarterCategories()
        } catch { fail(error) }
    }

    func logOut() async {
        waiting?.cancel()
        email = nil
        status = .idle
        await client.logOut()
    }

    func deleteAccount() async {
        waiting?.cancel()
        status = .syncing
        do {
            try await client.deleteAccount()
            email = nil
            lastSynced = nil
            repository.defaults.removeObject(forKey: "trekk.sync.last")
            try repository.unlink()
            status = .idle
        } catch { fail(error) }
    }

    private func use(_ session: CloudSession) {
        client.use(session)
        email = session.email
        stuck = []
        refused = 0
    }

    // MARK: Sync

    /// Shortly after a change, so several saves in a row go up together. Keeps running briefly in the background,
    /// because bank alerts are logged while Trekk isn't open.
    func schedule() {
        guard isLoggedIn else { return }
        waiting?.cancel()
        waiting = Task {
            // The network timeout is shorter than the time iOS allows, so this always ends by itself.
            let background = UIApplication.shared.beginBackgroundTask()
            defer { UIApplication.shared.endBackgroundTask(background) }
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            // Detached from `waiting`: a newer change must not cancel an upload halfway.
            await Task { await sync() }.value
        }
    }

    func sync() async {
        guard isLoggedIn else { return }
        if running { again = true; return }
        running = true
        defer { running = false }
        status = .syncing
        do {
            repeat {
                again = false
                try await pass()
            } while again
            lastSynced = .now
            if name != client.session?.name { name = client.session?.name }  // a refreshed login brings it along
            repository.defaults.set(lastSynced, forKey: "trekk.sync.last")
            status = .idle
        } catch { fail(error) }
    }

    private func fail(_ error: Error) {
        if error as? CloudError == .signedOut {
            // Logged out on purpose while a sync was running: nothing to report.
            guard isLoggedIn else { status = .idle; return }
            email = nil
        }
        status = .failed((error as? CloudError)?.message ?? "Couldn't sync. Trekk will try again.")
    }

    private func pass() async throws {
        let user = repository.linkedUserID
        // After every wait: never mix one login's rows with another's data.
        func check() throws { guard isLoggedIn, repository.linkedUserID == user else { throw CloudError.signedOut } }

        // Versions before `extra` and items existed didn't download them, so everything is fetched once more.
        if !repository.defaults.bool(forKey: "trekk.sync.extras") {
            repository.syncCursors = [:]
            repository.defaults.set(true, forKey: "trekk.sync.extras")
        }

        var keepingUsed = false
        while true {
            var remote: [SyncTable: [SyncRow]] = [:]
            var cursors = repository.syncCursors
            // Children before parents, the reverse of the upload: what a row refers to is never older than the row.
            for table in SyncTable.allCases.reversed() {
                let rows = try await server.rows(in: table, since: cursors[table.rawValue])
                try check()
                remote[table] = rows
                if case .string(let time)? = rows.last?["updated_at"] { cursors[table.rawValue] = time }
            }
            let applied = try repository.applyRemote(remote, keepingUsed: keepingUsed)
            if applied.heldDeletions { keepingUsed = true; continue }
            repository.syncCursors = cursors
            try repository.reconcile(newTransactions: applied.newTransactions)
            break
        }
        // Here and not before: a copy of the goal from before the other phone's change would win over it.
        try? repository.saveDueGoals()

        for batch in try repository.outgoing(skipping: stuck) {
            for part in batch.split() {
                try await upload(part)
                try check()
            }
        }
        let settings = repository.changedSettings()
        if !settings.isEmpty {
            try await server.save(settings, in: .moneySettings)
            try check()
            repository.markUploaded(settings: settings)
        }
    }

    /// One bad record must not hold up the rest, so a refused batch is retried one by one.
    private func upload(_ batch: Repository.Outgoing) async throws {
        do {
            if !batch.rows.isEmpty { try await server.save(batch.rows, in: batch.table) }
            if !batch.deletions.isEmpty { try await server.markDeleted(batch.deletions, in: batch.table) }
            try repository.markUploaded(batch.sent)
        } catch CloudError.rejected {
            let parts = batch.split(1)
            guard parts.count > 1 else {
                stuck.formUnion(batch.sent.keys)
                refused = stuck.count
                return
            }
            for part in parts { try await upload(part) }
        }
    }
}

extension Repository.Outgoing {
    /// Smaller requests. Records with a picture go a few at a time.
    func split(_ size: Int? = nil) -> [Repository.Outgoing] {
        let size = size ?? (rows.contains { $0["logo"] ?? .null != .null } ? 10 : 200)
        func parts(_ all: [SyncRow], _ make: ([SyncRow]) -> Repository.Outgoing) -> [Repository.Outgoing] {
            stride(from: 0, to: all.count, by: size).map { start in
                var part = make(Array(all[start..<min(start + size, all.count)]))
                let ids = (part.rows + part.deletions).compactMap { $0["id"].flatMap(UUID.init(json:)) }
                part.sent = sent.filter { key, _ in ids.contains { SyncChangeModel.key(table, $0) == key } }
                return part
            }
        }
        return parts(rows) { .init(table: table, rows: $0) } + parts(deletions) { .init(table: table, deletions: $0) }
    }
}
