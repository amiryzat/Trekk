import AuthenticationServices
import OSLog
import Foundation
import Observation
import SwiftData
import UIKit

/// Keeps this phone and the cloud copy in step: fetch, apply, tidy, upload. The phone's own store stays the one the
/// app reads, so every failure here only means "later".
@MainActor @Observable final class SyncEngine {
    static let shared = SyncEngine(spaces: .shared)

    enum Status: Equatable { case idle, syncing, failed(String) }

    private(set) var status: Status = .idle
    private(set) var lastSynced: Date?
    private(set) var email: String? { didSet { name = email == nil ? nil : client.session?.name; typedEmail = email == nil ? nil : client.session?.typedEmail } }
    /// See `CloudSession.typedEmail`.
    private(set) var typedEmail: String?
    /// The name on the Google account.
    private(set) var name: String?
    /// Records the server refused. They stay on the phone and are tried again next launch.
    private(set) var refused = 0
    /// The name on this phone turned out to be someone else's.
    private(set) var takenUsername: String?
    /// Mirrors `Repository.needsUsername`, for the screens.
    private(set) var needsUsername = false
    /// What to call the login on screen.
    var account: String? { email.map { $0.isEmpty ? typedEmail ?? "Signed in with your username" : $0 } }
    /// The login page covers everything. See `Repository.isSignedOut`.
    private(set) var signedOut: Bool
    /// Someone signed in on a phone that holds data recorded without an account. Waits for their choice.
    var offersGuestData = false

    var isLoggedIn: Bool { email != nil }

    /// Who is using Trekk. Decides between the sign-in pages and Home; nothing else does.
    enum Person { case nobody, withoutUsername, signedIn, expired }
    var person: Person {
        if isLoggedIn { return needsUsername ? .withoutUsername : .signedIn }
        #if targetEnvironment(simulator)  // Lets UI tests open Home without a login. The phones' app doesn't contain this.
        if repository.device.bool(forKey: "trekk.tests.home") { return .expired }
        #endif
        return signedOut || repository.linkedUserID == nil ? .nobody : .expired
    }
    /// From the login until the first sync and the username check are through.
    private(set) var isSigningIn = false

    /// The data of whoever uses Trekk now. Work that waits for something keeps the one it started with.
    private(set) var repository: Repository
    let spaces: Spaces
    private let client: CloudClient
    private let server: any SyncServer
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var stuck = Set<String>()
    /// The login whose username was compared with this phone's since Trekk started.
    @ObservationIgnored private var usernameChecked: String?

    convenience init(repository: Repository, server: (any SyncServer)? = nil, config: URLSessionConfiguration = .ephemeral) {
        self.init(spaces: Spaces(repository), server: server, config: config)
    }

    init(spaces: Spaces, server: (any SyncServer)? = nil, config: URLSessionConfiguration = .ephemeral) {
        self.spaces = spaces
        let repository = spaces.current
        self.repository = repository
        // The Keychain outlives a deleted app. Without the link the login is a leftover, so don't use it.
        let session = server == nil ? SessionKeychain.load() : nil
        signedOut = repository.isSignedOut
        let keep = !repository.isSignedOut && repository.linkedUserID != nil && session?.userID == repository.linkedUserID
        let isReal = server == nil  // tests must not touch the Keychain
        client = CloudClient(session: keep ? session : nil, config: config) {
            if isReal { SessionKeychain.save($0) }
            // The address can change on another phone. `accept` compares it, so it must never be an old one that
            // someone else can register.
            let open = spaces.current
            if let session = $0, session.userID == open.linkedUserID { open.linkedEmail = session.email }
        }
        if session != nil, !keep { SessionKeychain.save(nil) }
        self.server = server ?? client
        email = server == nil ? client.session?.email : repository.isSignedOut ? nil : repository.linkedEmail
        name = client.session?.name
        typedEmail = client.session?.typedEmail
        lastSynced = repository.defaults.object(forKey: "trekk.sync.last") as? Date
        needsUsername = repository.needsUsername
        options = Self.storedOptions(repository.device)
        if server == nil { Repository.onQueuedChange = { [weak self] in self?.schedule() } }
    }

    // MARK: Account

    /// `browser` opens the login page and returns the address it came back with.
    func logIn(with provider: String = "google", browser: (URL) async throws -> URL) async {
        status = .syncing
        do {
            guard try await client.isOn(provider) else { throw CloudError.notSetUp }
            let login = CloudClient.startLogin(provider)
            let callback = try await answer(from: browser, at: login.url)
            try await accept(try await client.finish(login, callback: callback))
        } catch CloudError.cancelled { status = .idle } catch { fail(error) }
    }

    /// With a username or an email.
    func logIn(name: String, password: String) async {
        status = .syncing
        do {
            try await accept(try await client.usernameSession("login", name.trimmingCharacters(in: .whitespacesAndNewlines), password))
        } catch { fail(error) }
    }

    /// A new account without Google, while no codes can be sent. The caller has checked everything. The email signs in from
    /// now on, but isn't proven: only a code makes it the login's own address (`addEmail`).
    func signUp(username: String, password: String, email: String) async {
        status = .syncing
        do { try await accept(try await client.usernameSession("signup", username, password, email: EmailAddress.clean(email))) } catch { fail(error) }
    }

    func checkIsFree(email: String) async throws { try await client.checkIsFree(email: EmailAddress.clean(email)) }

    /// Nil when it was saved, otherwise what to tell the user. Logged in, the name is reserved before this phone shows it.
    func saveUsername(_ name: String) async -> String? {
        let repository = repository
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if isLoggedIn || !name.isEmpty, let problem = Username.problem(name) { return problem }
        let user = repository.linkedUserID
        do {
            if isLoggedIn {
                try await server.claim(name)
                guard isOpen(repository, for: user) else { return CloudError.signedOut.message }
            }
            try repository.setUsername(name)
            setNeedsUsername(false)
            return nil
        } catch CloudError.offline { return "Can't reach the server, so your username didn't change. Try again."
        } catch { return (error as? CloudError)?.message ?? userMessage(for: error) }
    }

    /// Once per start and login: the reserved name is the one this phone shows. A name typed before logging in is
    /// reserved now, if it's still free. Without any, Trekk asks once.
    private func checkUsername() async {
        let repository = repository
        guard isLoggedIn, let user = repository.linkedUserID, usernameChecked != user else { return }
        usernameChecked = user
        let shown = repository.username
        do {
            let reserved = try await server.username()
            guard isOpen(repository, for: user) else { return }
            if let reserved {
                if repository.username != reserved { try repository.setUsername(reserved) }
                setNeedsUsername(false)  // chosen on another phone meanwhile
            } else if let shown, Username.problem(shown) == nil {
                try await server.claim(shown)
            } else if repository.defaults.string(forKey: "trekk.username.asked") != user {
                setNeedsUsername(true)
            }
        } catch CloudError.password(.nameTaken) {
            guard isOpen(repository, for: user) else { return }
            try? repository.setUsername("")
            takenUsername = shown
            setNeedsUsername(true)
        } catch { if isOpen(repository, for: user) { usernameChecked = nil } }  // tried again after the next sync
    }

    private func setNeedsUsername(_ needs: Bool) {
        repository.needsUsername = needs
        needsUsername = needs
        if !needs { takenUsername = nil }
    }

    /// "Not now", after the name couldn't be saved. It can be chosen later in Profile.
    func skipUsername() {
        repository.defaults.set(repository.linkedUserID, forKey: "trekk.username.asked")
        setNeedsUsername(false)
    }

    /// Someone whose login expired asked for the sign-in page, from Profile or Backup & Sync. AppView shows it.
    var wantsLogin = false
    /// The link in a password reset email, just opened.
    var resetLink: URL?

    /// Nil until the server has answered.
    private(set) var passwordLoginIsOn: Bool?
    /// The last answer, also while offline.
    private(set) var options = LoginOptions()

    private static func storedOptions(_ defaults: UserDefaults) -> LoginOptions {
        LoginOptions(emailCodes: defaults.bool(forKey: "trekk.login.emailCodes"), linking: defaults.bool(forKey: "trekk.login.linking"),
                     apple: defaults.bool(forKey: "trekk.login.apple"))
    }

    func checkLoginOptions() async {
        if let providers = try? await client.providers() {
            passwordLoginIsOn = providers["email"] == true
            repository.device.set(providers["apple"] == true, forKey: "trekk.login.apple")
        }
        if let new = try? await client.options() {
            repository.device.set(new.emailCodes, forKey: "trekk.login.emailCodes")
            repository.device.set(new.linking, forKey: "trekk.login.linking")
        }
        options = Self.storedOptions(repository.device)
    }

    // MARK: Codes by email

    func sendCode(to email: String) async throws { try await client.sendCode(to: EmailAddress.key(email)) }

    /// The code for a new account. Supabase's code would also open an account that exists, so that is asked first.
    func startSignUp(email: String) async throws {
        try await checkIsFree(email: email)
        try await sendCode(to: email)
    }

    /// Returns what the link in the email needs to work on this phone.
    func sendReset(to email: String) async throws -> String { try await client.sendReset(to: EmailAddress.key(email)) }

    /// The link in a reset email was opened. The login it gives is only good for `resetPassword`.
    func openReset(_ link: URL, verifier: String) async throws -> CloudSession {
        try await client.finish(CloudClient.Login(url: link, verifier: verifier), callback: link)
    }

    /// Nobody is signed in by it: whoever is signed in on this phone stays, and the new password is asked for next.
    func resetPassword(_ login: CloudSession, to password: String) async throws {
        try await client.setPassword(password, for: login)
        await client.end(login)
    }

    /// A login that is kept nowhere yet: someone new, who still chooses a password and a username, or someone who forgot
    /// their password (`resetPassword`). `finish` keeps it. Signing up never opens an account that exists: the address was
    /// checked before the code went out, but the account can have been made meanwhile.
    func verify(_ code: String, for email: String, recovering: Bool = false) async throws -> CloudSession {
        let session = try await client.verify(code, for: EmailAddress.key(email), recovering: recovering)
        if recovering { return session }
        // Someone who left sign-up after the code is still new. The server's `trekk_email_taken` asks the same.
        let isNamed = try await client.username(of: session) != nil
        let info = try await client.info(of: session)
        guard !isNamed, !info.hasPassword, info.identities.allSatisfy({ $0.provider == "email" }) else {
            await client.end(session)
            throw CloudError.password(info.has("google") && !info.hasPassword ? .emailIsGoogles : .emailTaken)
        }
        return session
    }

    func isFree(_ username: String, for login: CloudSession? = nil) async -> Bool? { await client.isFree(username, for: login) }

    func finish(_ login: CloudSession, username: String? = nil, password: String? = nil) async throws {
        if let username { try await client.claim(username, for: login) }
        if let password {
            // A second try after something else failed sends the same password again.
            do { try await client.setPassword(password, for: login) } catch CloudError.password(.same) {}
        }
        try await accept(login)
    }

    // MARK: Profile: the login

    func loginInfo() async throws -> LoginInfo { try await client.info() }

    /// This phone still has the login, so it may do things in the background for this data.
    private func isOpen(_ repository: Repository, for user: String?) -> Bool {
        isLoggedIn && self.repository === repository && repository.linkedUserID == user
    }

    func setPassword(_ password: String) async throws { try await client.setPassword(password) }

    /// Codes go to the old and the new address. Without an old one, the new address signs in by itself for a moment, and
    /// that proves whose it is.
    func changeEmail(to new: String) async throws {
        if email?.isEmpty == true { try await sendCode(to: new) } else { try await client.changeEmail(to: EmailAddress.key(new)) }
    }

    func addEmail(_ new: String, code: String) async throws {
        let proof = try await client.verify(code, for: EmailAddress.key(new))
        try await client.account("adopt_email", proof: proof)
        try await renew()
    }

    private static let verifyKey = "trekk.verify.sent"

    /// When the address typed at sign-up got its code, while that still works. Never the code. Kept with the login it was for:
    /// after Delete Account the next one can get the same settings.
    var verifyCodeSentAt: Date? {
        let sent = repository.defaults.dictionary(forKey: Self.verifyKey) as? [String: Date]
        return repository.linkedUserID.flatMap { sent?[$0] }.flatMap { WaitingCode.stillWorks($0) ? $0 : nil }
    }

    /// Coming back from the mail app only opens the page again: the code that was sent still works.
    func startVerifying() async throws { if verifyCodeSentAt == nil { try await sendVerifyCode() } }

    func sendVerifyCode() async throws {
        guard let typedEmail, let user = repository.linkedUserID else { return }
        let space = repository
        // Asked now, so it works as soon as the owner has set up the mail service. Without it, a mail wouldn't have a code.
        guard try await client.options().emailCodes else { throw CloudError.password(.emailNotAllowed) }
        try await sendCode(to: typedEmail)
        space.defaults.set([user: Date.now], forKey: Self.verifyKey)
    }

    func verifyEmail(_ code: String) async throws {
        guard let typedEmail else { return }
        let space = repository
        try await addEmail(typedEmail, code: code)
        space.defaults.removeObject(forKey: Self.verifyKey)
    }

    /// False while the other of the two codes is still missing.
    func confirmEmailChange(_ code: String, for address: String) async throws -> Bool {
        guard let session = try await client.verifyChange(code, for: EmailAddress.key(address)) else { return false }
        guard session.userID == repository.linkedUserID else { throw CloudError.signedOut }
        use(session)
        return true
    }

    func connect(_ provider: String, browser: (URL) async throws -> URL) async throws {
        let login = try await client.startConnecting(provider)
        let callback = try await answer(from: browser, at: login.url)
        let session = try await client.finish(login, callback: callback)
        guard session.userID == repository.linkedUserID else { throw CloudError.browserFailed }
        use(session)
        guard provider == "google" else { return }
        // Refuses, and disconnects again, a Google account whose address is someone else's Trekk account.
        try await client.account("adopt_google")
        if session.email.isEmpty { try await renew() }
    }

    /// How long iOS may refuse to open the login page.
    var patience = Duration.seconds(15)

    /// Opens the login page. Right after Face ID, and longer with iPhone Mirroring, iOS refuses because Trekk isn't quite in
    /// front yet, so this asks again until it may. Only closing the page is silent: anything else has to be said.
    private func answer(from browser: (URL) async throws -> URL, at page: URL) async throws -> URL {
        let end = ContinuousClock.now + patience
        while true {
            do { return try await browser(page) } catch let error as ASWebAuthenticationSessionError {
                guard error.code != .canceledLogin else { throw CloudError.cancelled }
                Self.log.notice("Login page refused: \(error.code.rawValue), scenes \(UIApplication.shared.connectedScenes.map(\.activationState.rawValue), privacy: .public)")
                guard ContinuousClock.now < end else { throw CloudError.pageRefused }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { throw CloudError.cancelled }
            } catch is CancellationError { throw CloudError.cancelled } catch { throw CloudError.browserFailed }
        }
    }
    private static let log = Logger(subsystem: "com.amiryzat.trekk", category: "login")

    func disconnect(_ provider: String, from info: LoginInfo) async throws {
        guard info.canDisconnect(provider, emailCodes: options.emailCodes),
              let identity = info.identities.first(where: { $0.provider == provider }) else { throw CloudError.password(.onlyWay) }
        if !info.has("email"), info.hasPassword { try await client.account("keep_password") }
        try await client.disconnect(identity)
        try await renew()
    }

    private func renew() async throws {
        try await client.renew()
        showRenewedLogin()
    }

    /// A refreshed login can bring another name or address.
    private func showRenewedLogin() {
        guard isLoggedIn, let session = client.session else { return }
        if email != session.email || typedEmail != session.typedEmail { email = session.email } else if name != session.name { name = session.name }
    }

    /// Opens the data of whoever signed in: theirs from before, or empty. What anyone else has here stays as it is.
    func accept(_ session: CloudSession) async throws {
        isSigningIn = true
        defer { isSigningIn = false }
        let before = repository
        let isGuest = before.linkedUserID == nil
        let own = spaces.space(of: session)
        let next = own ?? (isGuest && !before.hasRecords ? before : spaces.create())
        if next.linkedUserID != session.userID { try next.link(userID: session.userID, email: session.email) }
        open(next)
        use(session)
        await sync()
        guard repository === next, isLoggedIn else { return }
        offersGuestData = isGuest && before !== next && before.hasRecords
        // Otherwise Home does it, once it is known whether the guest's own categories come along.
        if own == nil, !offersGuestData { try next.restoreStarterCategories() }
    }

    private func open(_ next: Repository) {
        waiting?.cancel()
        repository = spaces.open(next)
        lastSynced = next.defaults.object(forKey: "trekk.sync.last") as? Date
        usernameChecked = nil
        takenUsername = nil
        needsUsername = next.needsUsername
        offersGuestData = false
    }

    // MARK: Data recorded without an account

    var hasGuestData: Bool { isLoggedIn && spaces.guestWithData != nil }

    var guestQuestion: String {
        let count = (try? spaces.guestWithData?.transactions().count { $0.status == .confirmed }) ?? 0
        return (count == 0 ? "You used Trekk on this phone before signing in. That data" : "You recorded \(count) payment\(count == 1 ? "" : "s") before signing in. \(count == 1 ? "It" : "They")")
            + " can be copied to your account and backed up online, or stay on this phone, separate from your account."
    }

    /// Nil when it worked, otherwise what to tell the user.
    func addGuestData() -> String? {
        offersGuestData = false
        guard isLoggedIn, let guest = spaces.guestWithData, guest !== repository else { return nil }
        do { try repository.takeOver(guest) } catch { return "That didn't work. Your data is still on this phone." }
        schedule()
        return nil
    }

    var unsavedChanges: Int { (try? repository.queuedChanges().count) ?? 0 }

    /// What can't be uploaded now stays with this account's data on the phone and goes up at its next login.
    func signOut() async {
        for _ in 0..<50 where running { try? await Task.sleep(for: .milliseconds(100)) }
        if unsavedChanges > 0 { await sync() }
        await logOut()
    }

    func logOut() async {
        // First, so Trekk stays closed even if it is stopped right here.
        repository.isSignedOut = true
        signedOut = true
        waiting?.cancel()
        email = nil
        usernameChecked = nil
        status = .idle
        PlannedAlerts.clear()  // before the server is asked, which can take a while
        await client.logOut()
    }

    /// The data on this phone stays, and is offered to whoever signs in next.
    func deleteAccount() async {
        waiting?.cancel()
        status = .syncing
        let repository = repository
        do {
            try await client.deleteAccount()
            email = nil
            lastSynced = nil
            repository.defaults.removeObject(forKey: "trekk.sync.last")
            try repository.unlink()  // before the rest: a signed-out store with an owner opens only for that owner
            repository.isSignedOut = true
            signedOut = true
            PlannedAlerts.clear()
            status = .idle
        } catch { fail(error) }
    }

    private func use(_ session: CloudSession) {
        client.use(session)
        email = session.email
        repository.isSignedOut = false
        signedOut = false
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
        await syncRecords()
        if status == .idle { await checkUsername() }
    }

    private func syncRecords() async {
        guard isLoggedIn else { return }
        if running {
            again = true
            while running {  // whoever just signed in waits for their data
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
            }
            return
        }
        running = true
        status = .syncing
        let started = repository
        do {
            repeat {
                again = false
                try await pass()
            } while again
            lastSynced = .now
            showRenewedLogin()
            started.defaults.set(lastSynced, forKey: "trekk.sync.last")
            status = .idle
            running = false
        } catch {
            running = false
            // Someone else signed in meanwhile. What stopped wasn't theirs, and their own sync has waited for it.
            guard repository === started else {
                again = false
                return await syncRecords()
            }
            fail(error)
        }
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
        let repository = repository, user = repository.linkedUserID
        // After every wait: never mix one login's rows with another's data.
        func check() throws { guard isOpen(repository, for: user) else { throw CloudError.signedOut } }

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
                let rows = try await server.rows(in: table, since: cursors[table.rawValue], photoSeen: table == .items ? cursors[QRBackground.kind] : nil)
                try check()
                remote[table] = rows
                if case .string(let time)? = rows.last?["updated_at"] { cursors[table.rawValue] = time }
                if case .string(let time)? = rows.last(where: { $0["kind"] == .string(QRBackground.kind) })?["updated_at"] { cursors[QRBackground.kind] = time }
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
                try await upload(part, from: repository)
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
    private func upload(_ batch: Repository.Outgoing, from repository: Repository) async throws {
        do {
            if !batch.rows.isEmpty { try await server.save(batch.rows, in: batch.table) }
            if !batch.deletions.isEmpty { try await server.markDeleted(batch.deletions, in: batch.table) }
            try repository.markUploaded(batch.sent)
        } catch CloudError.rejected {
            let parts = batch.split(1)
            guard parts.count > 1 else {
                guard self.repository === repository else { throw CloudError.signedOut }
                stuck.formUnion(batch.sent.keys)
                refused = stuck.count
                return
            }
            for part in parts {
                guard self.repository === repository, isLoggedIn else { throw CloudError.signedOut }
                try await upload(part, from: repository)
            }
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
