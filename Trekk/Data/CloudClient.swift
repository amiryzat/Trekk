import CryptoKit
import Foundation
import Security

/// Trekk's Supabase project. Both values are public by design: row level security decides what each login can reach.
/// Never put a service_role key or the Google client secret in the app.
enum CloudConfig {
    #if DEBUG  // A pretend server for the simulator. The phones get Release builds, which don't contain this.
    static let url = URL(string: ProcessInfo.processInfo.environment["TREKK_SERVER"] ?? "https://rnfbwkezotwdwdqletms.supabase.co")!
    #else
    static let url = URL(string: "https://rnfbwkezotwdwdqletms.supabase.co")!
    #endif
    static let key = "sb_publishable_z2OGiR42T0kwqVLYQFukHg_MI4GZovu"
    static let scheme = "com.amiryzat.trekk"
    static let redirect = "com.amiryzat.trekk://auth/callback"
}

enum CloudError: Error, Equatable {
    case offline, signedOut, notSetUp, cancelled, browserFailed, pageRefused
    case rejected(Int)
    case password(PasswordProblem)

    var message: String {
        switch self {
        case .offline: "Can't reach the server. Trekk keeps working and syncs when you're back online."
        case .signedOut: "Your login expired. Sign in again to keep syncing."
        case .notSetUp: "Google login isn't switched on for Trekk yet."
        case .cancelled: "Login cancelled."
        case .browserFailed: "Google couldn't sign you in. Try again."
        case .pageRefused: "The iPhone didn't open the sign-in page. Close Trekk, open it and try again."
        case .rejected: "The server couldn't save that. Trekk will try again."
        case .password(let problem): problem.message
        }
    }

    init(status: Int, body: Data) {
        struct Reply: Decodable { var error_code: String?; var google: Bool? }
        // 5xx and an unexplained 429 are the server's trouble (or a paused project), not this data's.
        if status >= 500 || status == 408 || status == 0 { self = .offline }
        else if let reply = try? JSONDecoder().decode(Reply.self, from: body), let code = reply.error_code,
                let problem = PasswordProblem(rawValue: code) { self = .password(problem == .wrong && reply.google == true ? .noPassword : problem) }
        else if status == 429 { self = .offline }
        else { self = .rejected(status) }
    }
}

/// What the login server says about a password, a username, a code or an address. Raw value = its `error_code`.
enum PasswordProblem: String {
    case weak = "weak_password", same = "same_password", loginTooOld = "reauthentication_needed"
    case wrong = "invalid_credentials", switchedOff = "email_provider_disabled"
    case nameTaken = "username_taken", nameInvalid = "username_invalid", tooManyTries = "too_many_tries"
    case codeWrong = "otp_expired", codeTooSoon = "over_email_send_rate_limit", tooFast = "over_request_rate_limit"
    case emailInvalid = "email_address_invalid", emailNotAllowed = "email_address_not_authorized", emailTaken = "email_exists"
    case emailUnverified = "reset_unverified", emailUnknown = "reset_unknown"
    /// The account signs in with Google and has no password yet. The server says "google" beside another answer.
    case emailIsGoogles = "google_email", noPassword = "google_no_password"
    case connectedElsewhere = "identity_already_exists", onlyWay = "single_identity_not_deletable", linkingOff = "manual_linking_disabled"

    var message: String {
        switch self {
        case .weak: "That password is too easy to guess. Choose another one."
        case .same: "That's already your password. Choose a different one."
        case .loginTooOld: "Sign out, sign in again, then set the password."
        case .wrong: "Wrong username, email or password."
        case .switchedOff: "Password login isn't switched on for Trekk yet."
        case .nameTaken: "That username is taken. Choose another one."
        case .nameInvalid: "Use 3 to 20 letters, numbers, dots or underscores."
        case .tooManyTries: "Too many tries. Wait 15 minutes, or sign in with Google."
        case .codeWrong: "That code is wrong or has expired."
        case .codeTooSoon: "Too many emails for now. Try again in a while."
        case .tooFast: "Too many tries. Wait a few minutes."
        case .emailInvalid: "That email address doesn't work. Check it."
        case .emailNotAllowed: "Trekk can't send emails yet."
        case .emailTaken: "This email already has an account. Sign in instead."
        case .emailIsGoogles: "This email already has an account that signs in with Google. Continue with Google instead."
        case .noPassword: "This account signs in with Google and has no password yet. Continue with Google, or create one with Forgot password."
        case .emailUnverified: "This email isn't verified, so it can't reset the password."
        case .emailUnknown: "No Trekk account has this email."
        case .connectedElsewhere: "That account is already connected to another Trekk account. Sign in with it instead."
        case .onlyWay: "That's your only way to sign in."
        case .linkingOff: "Connecting accounts isn't switched on yet."
        }
    }
}

struct CloudSession: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userID: String
    /// Empty for an account made with a username.
    var email: String
    /// The name on the Google account. Nil in a login kept by build 91 or older, until its next refresh.
    var name: String?
    /// The address typed at sign-up, while nobody has proven whose it is. It signs in and is shown, nothing more.
    var typedEmail: String?
    /// As it was at this login. Only for someone who forgot their password, to say whether they create one or change it.
    var hasPassword: Bool?
}

/// What the server lets people sign in with. Kept on the phone, so the pages look the same while offline.
struct LoginOptions: Equatable {
    /// Both come from the table `login_options` and stay false until Supabase is set up for them.
    var emailCodes = false, linking = false
    var apple = false
}

/// The login as the server knows it.
struct LoginInfo: Equatable {
    struct Identity: Equatable { var id: String; var provider: String; var email: String? }
    var identities: [Identity] = []
    /// The server doesn't say when a Google login also has a password, so `setPassword` leaves a note with the user.
    var hasPassword = false

    func has(_ provider: String) -> Bool { identities.contains { $0.provider == provider } }

    /// Never the last way in. Codes only count while they can be sent.
    func canDisconnect(_ provider: String, emailCodes: Bool) -> Bool {
        has(provider) && (hasPassword || (emailCodes && has("email")) || identities.contains { ![provider, "email"].contains($0.provider) })
    }
}

/// What the sync engine asks of the server. Tests use an in-memory one.
@MainActor protocol SyncServer {
    /// Every row changed at or after `since`, oldest first.
    func rows(in table: SyncTable, since: String?) async throws -> [SyncRow]
    /// The same, without the QR's photo unless it changed after `photoSeen`: it is large, and the look back would fetch it every minute.
    func rows(in table: SyncTable, since: String?, photoSeen: String?) async throws -> [SyncRow]
    func save(_ rows: [SyncRow], in table: SyncTable) async throws
    func markDeleted(_ rows: [SyncRow], in table: SyncTable) async throws
    /// The login's reserved username.
    func username() async throws -> String?
    /// Reserves it, in place of the one before. Throws `nameTaken` when it's someone else's.
    func claim(_ username: String) async throws
}

extension SyncServer {
    func rows(in table: SyncTable, since: String?, photoSeen: String?) async throws -> [SyncRow] { try await rows(in: table, since: since) }
}

/// Google login (browser, PKCE) and table access over HTTPS. No third-party packages.
@MainActor final class CloudClient: SyncServer {
    private(set) var session: CloudSession?
    private let store: (CloudSession?) -> Void
    private let http: URLSession
    private var refreshing: Task<CloudSession, Error>?

    init(session: CloudSession?, config: URLSessionConfiguration = .ephemeral, store: @escaping (CloudSession?) -> Void) {
        self.session = session
        self.store = store
        // Ephemeral: nothing financial is cached on disk.
        config.timeoutIntervalForRequest = 20
        http = URLSession(configuration: config)
    }

    func use(_ session: CloudSession?) {
        self.session = session
        store(session)
    }

    // MARK: Login

    /// The providers switched on in Supabase: "google", "apple", and "email" for passwords and codes.
    func providers() async throws -> [String: Bool] {
        struct Settings: Decodable { var external: [String: Bool] }
        return (try? JSONDecoder().decode(Settings.self, from: try await send(request("auth/v1/settings"))))?.external ?? [:]
    }

    func isOn(_ provider: String) async throws -> Bool { try await providers()[provider] == true }

    /// What the owner switched on in `login_options`. Readable without a login.
    func options() async throws -> LoginOptions {
        struct Row: Decodable { var email_codes: Bool; var linking: Bool }
        let data = try await send(request("rest/v1/login_options", query: [.init(name: "select", value: "email_codes,linking")]))
        let row = try JSONDecoder().decode([Row].self, from: data).first
        return LoginOptions(emailCodes: row?.email_codes == true, linking: row?.linking == true)
    }

    func info(of login: CloudSession? = nil) async throws -> LoginInfo {
        struct User: Decodable {
            struct Identity: Decodable { var identity_id: String?; var provider: String; var identity_data: SyncRow? }
            var identities: [Identity]?
            var user_metadata: SyncRow?
        }
        let user = try JSONDecoder().decode(User.self, from: try await sendAuthorized(request("auth/v1/user"), login))
        return LoginInfo(identities: (user.identities ?? []).map { one in
            var email: String?
            if case .string(let text)? = one.identity_data?["email"] { email = text }
            return .init(id: one.identity_id ?? "", provider: one.provider, email: email)
        }, hasPassword: user.user_metadata?["has_password"] == .bool(true))
    }

    /// The server also ends the logins on the user's other phones. `login` is one that isn't in use yet.
    func setPassword(_ password: String, for login: CloudSession? = nil) async throws {
        _ = try await sendAuthorized(try request("auth/v1/user", "PUT", ["password": password.json, "data": .object(["has_password": .bool(true)])]), login)
    }

    // MARK: Codes by email

    /// The server answers the same whether or not the address has an account.
    func sendCode(to email: String) async throws {
        _ = try await send(try request("auth/v1/otp", "POST", ["email": email.json, "create_user": .bool(true)]))
    }

    /// Supabase says nothing when no email goes out, so Trekk's own function is asked first. Throws the reason.
    /// Never makes an account. The link in the email only works together with the returned verifier, so only on this phone.
    func sendReset(to email: String) async throws -> String {
        _ = try await send(try request("functions/v1/username", "POST", ["action": "reset".json, "email": email.json]))
        let verifier = Self.newVerifier()
        var request = request("auth/v1/recover", query: [.init(name: "redirect_to", value: CloudConfig.redirect)])
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(["email": email, "code_challenge": Self.challenge(verifier), "code_challenge_method": "s256"])
        _ = try await send(request)
        return verifier
    }

    /// Ends a login that was never in use, such as the one a password reset gives.
    func end(_ login: CloudSession) async {
        var request = request("auth/v1/logout", query: [.init(name: "scope", value: "local")])
        request.httpMethod = "POST"
        _ = try? await send(authorized(request, login))
    }

    func verify(_ code: String, for email: String, recovering: Bool = false) async throws -> CloudSession {
        try await session(from: request("auth/v1/verify"), ["type": recovering ? "recovery" : "email", "email": email, "token": code])
    }

    /// Sends one code to the old address and one to the new one.
    func changeEmail(to email: String) async throws { _ = try await sendAuthorized(try request("auth/v1/user", "PUT", ["email": email.json])) }

    /// Nil after the first of the two codes.
    func verifyChange(_ code: String, for email: String) async throws -> CloudSession? {
        let data = try await send(try request("auth/v1/verify", "POST", ["type": "email_change".json, "email": email.json, "token": code.json]))
        return try? session(data)
    }

    /// Supabase's function `account`, for what its own calls can't do. See supabase/functions/account.
    func account(_ action: String, proof: CloudSession? = nil) async throws {
        var body: SyncRow = ["action": action.json]
        if let proof { body["proof"] = proof.accessToken.json }
        _ = try await sendAuthorized(try request("functions/v1/account", "POST", body))
    }

    /// Fetches the login again, for example after its address changed.
    func renew() async throws { if let session { _ = try await refresh(session) } }

    // MARK: Google and Apple

    struct Login {
        let url: URL
        let verifier: String
    }

    private static func newVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess)
        return base64URL(Data(bytes))
    }

    private static func proof(_ provider: String) -> (verifier: String, query: [URLQueryItem]) {
        let verifier = newVerifier()
        var query: [URLQueryItem] = [
            .init(name: "provider", value: provider), .init(name: "redirect_to", value: CloudConfig.redirect),
            .init(name: "code_challenge", value: challenge(verifier)), .init(name: "code_challenge_method", value: "s256"),
        ]
        if provider == "google" { query.append(.init(name: "prompt", value: "select_account")) }
        return (verifier, query)
    }

    static func startLogin(_ provider: String = "google") -> Login {
        let (verifier, query) = proof(provider)
        var parts = URLComponents(url: CloudConfig.url.appending(path: "auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        parts.queryItems = query
        return Login(url: parts.url!, verifier: verifier)
    }

    /// Adds a Google or Apple account to the login in use.
    func startConnecting(_ provider: String) async throws -> Login {
        struct Reply: Decodable { var url: URL }
        let (verifier, query) = Self.proof(provider)
        let data = try await sendAuthorized(request("auth/v1/user/identities/authorize", query: query + [.init(name: "skip_http_redirect", value: "true")]))
        return Login(url: try JSONDecoder().decode(Reply.self, from: data).url, verifier: verifier)
    }

    func disconnect(_ identity: LoginInfo.Identity) async throws {
        var request = request("auth/v1/user/identities/\(identity.id)")
        request.httpMethod = "DELETE"
        _ = try await sendAuthorized(request)
    }

    /// Turns the address the browser came back with into a session. The caller decides whether to keep it.
    func finish(_ login: Login, callback: URL) async throws -> CloudSession {
        let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false)
        var inFragment = URLComponents()
        inFragment.percentEncodedQuery = parts?.percentEncodedFragment
        let items = (parts?.queryItems ?? []) + (inFragment.queryItems ?? [])
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let code = value("code") { return try await token("pkce", ["auth_code": code, "code_verifier": login.verifier]) }
        guard let reason = value("error_code") ?? value("error"), reason != "access_denied" else { throw CloudError.cancelled }
        throw PasswordProblem(rawValue: reason).map(CloudError.password) ?? .browserFailed
    }

    static func challenge(_ verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// "login", with a username or an email, or "signup". Supabase only knows proven emails, so its function `username`
    /// does this. Answers like `token`.
    func usernameSession(_ action: String, _ username: String, _ password: String, email: String? = nil) async throws -> CloudSession {
        var body = ["action": action, "username": username, "password": password]
        body["email"] = email
        return try await session(from: request("functions/v1/username"), body)
    }

    /// Throws when this address already has an account, and says how that one signs in.
    func checkIsFree(email: String) async throws {
        struct Reply: Decodable { var free: Bool; var google: Bool? }
        let data = try await send(try request("functions/v1/username", "POST", ["action": "email".json, "email": email.json]))
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        if !reply.free { throw CloudError.password(reply.google == true ? .emailIsGoogles : .emailTaken) }
    }

    func token(_ grant: String, _ body: [String: String]) async throws -> CloudSession {
        try await session(from: request("auth/v1/token", query: [.init(name: "grant_type", value: grant)]), body)
    }

    private func session(from request: URLRequest, _ body: [String: String]) async throws -> CloudSession {
        var request = request
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        return try session(try await send(request))
    }

    private func session(_ data: Data) throws -> CloudSession {
        struct Reply: Decodable {
            struct User: Decodable { var id: String; var email: String?; var user_metadata: SyncRow? }
            var access_token: String; var refresh_token: String; var expires_in: Double; var user: User
        }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        var name: String?
        if case .string(let text)? = reply.user.user_metadata?["full_name"] ?? reply.user.user_metadata?["name"] { name = text }
        let email = reply.user.email ?? "", isProven = !email.hasSuffix(Username.noEmail)
        var typed: String?
        if !isProven, case .string(let text)? = reply.user.user_metadata?["typed_email"] { typed = text }
        return CloudSession(accessToken: reply.access_token, refreshToken: reply.refresh_token,
                            expiresAt: Date(timeIntervalSinceNow: reply.expires_in), userID: reply.user.id.lowercased(),
                            email: isProven ? email : "", name: name, typedEmail: typed,
                            hasPassword: reply.user.user_metadata?["has_password"] == .bool(true))
    }

    /// Ends this phone's session. Works offline too; the server copy then expires by itself.
    func logOut() async {
        let old = session
        use(nil)
        if let old, !old.accessToken.isEmpty { await end(old) }
    }

    func deleteAccount() async throws {
        var request = request("rest/v1/rpc/delete_my_account")
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        _ = try await sendAuthorized(request)
        use(nil)
    }

    // MARK: Tables

    func rows(in table: SyncTable, since: String?) async throws -> [SyncRow] { try await rows(in: table, since: since, photoSeen: nil) }

    func rows(in table: SyncTable, since: String?, photoSeen: String?) async throws -> [SyncRow] {
        let user = session?.userID
        var result: [SyncRow] = []
        // A row saved by a slower request can get an earlier time than one already seen, so look back a minute.
        var filter = since.flatMap(SyncTime.date).map { "(updated_at.gte.\"\(SyncTime.string($0 - 60))\")" }
        while true {
            var query: [URLQueryItem] = [.init(name: "select", value: "*"), .init(name: "order", value: "updated_at.asc,id.asc"),
                                         .init(name: "limit", value: "500")]
            if let filter { query.append(.init(name: "or", value: filter)) }
            if let photoSeen { query.append(.init(name: "and", value: "(or(kind.neq.\(QRBackground.kind),updated_at.gt.\"\(photoSeen)\"))")) }
            let data = try await sendAuthorized(request("rest/v1/\(table.rawValue)", query: query), of: user)
            let page = try JSONDecoder().decode([SyncRow].self, from: data)
            result += page
            guard page.count == 500, case .string(let time)? = page.last?["updated_at"],
                  case .string(let id)? = page.last?["id"] else { return result }
            filter = "(updated_at.gt.\"\(time)\",and(updated_at.eq.\"\(time)\",id.gt.\(id)))"
        }
    }

    func save(_ rows: [SyncRow], in table: SyncTable) async throws {
        let user = session?.userID
        var request = request("rest/v1/\(table.rawValue)", query: [.init(name: "on_conflict", value: "user_id,id")])
        request.httpMethod = "POST"
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(rows)
        _ = try await sendAuthorized(request, of: user)
    }

    func markDeleted(_ rows: [SyncRow], in table: SyncTable) async throws {
        let user = session?.userID
        for row in rows {
            guard case .string(let id)? = row["id"] else { continue }
            var request = request("rest/v1/\(table.rawValue)", query: [.init(name: "id", value: "eq.\(id)")])
            request.httpMethod = "PATCH"
            request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            var body = row
            body["id"] = nil
            body["deleted_at"] = row["edited_at"]
            request.httpBody = try JSONEncoder().encode(body)
            _ = try await sendAuthorized(request, of: user)
        }
    }

    // MARK: Username

    func username() async throws -> String? { try await username(of: nil) }

    func username(of login: CloudSession?) async throws -> String? {
        let data = try await sendAuthorized(request("rest/v1/usernames", query: [.init(name: "select", value: "username")]), login)
        guard case .string(let name)? = try JSONDecoder().decode([SyncRow].self, from: data).first?["username"] else { return nil }
        return name
    }

    /// Nil when the server won't say. Saving the name decides.
    func isFree(_ username: String, for login: CloudSession? = nil) async -> Bool? {
        guard let request = try? request("rest/v1/rpc/username_is_free", "POST", ["name": username.json]),
              let data = try? await sendAuthorized(request, login) else { return nil }
        return try? JSONDecoder().decode(Bool?.self, from: data)
    }

    func claim(_ username: String) async throws { try await claim(username, for: nil) }

    func claim(_ username: String, for login: CloudSession?) async throws {
        var request = request("rest/v1/usernames", query: [.init(name: "on_conflict", value: "user_id")])
        request.httpMethod = "POST"
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(["username": username])
        do { _ = try await sendAuthorized(request, login) } catch CloudError.rejected(409) { throw CloudError.password(.nameTaken) }
    }

    // MARK: Requests

    private func request(_ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var parts = URLComponents(url: CloudConfig.url.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            parts.queryItems = query
            // "+00:00" in a time would otherwise arrive as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var request = URLRequest(url: parts.url!)
        request.setValue(CloudConfig.key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func request(_ path: String, _ method: String, _ body: SyncRow) throws -> URLRequest {
        var request = request(path)
        request.httpMethod = method
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    /// `login` is a fresh one that isn't kept yet, such as before someone new has chosen a username.
    /// `user` is whose data it is about, for work of several requests: someone else may have signed in since the first.
    private func sendAuthorized(_ request: URLRequest, _ login: CloudSession? = nil, of user: String? = nil) async throws -> Data {
        if let login { return try await send(authorized(request, login)) }
        guard let current = session, user == nil || user == current.userID else { throw CloudError.signedOut }
        let active = current.expiresAt.timeIntervalSinceNow < 60 ? try await refresh(current) : current
        do { return try await send(authorized(request, active)) }
        catch CloudError.rejected(401) { return try await send(authorized(request, try await refresh(active))) }
    }

    private func authorized(_ request: URLRequest, _ session: CloudSession) -> URLRequest {
        var request = request
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// A refresh token works once, so callers that need one at the same time share a single request.
    private func refresh(_ old: CloudSession) async throws -> CloudSession {
        guard let session, session.userID == old.userID else { throw CloudError.signedOut }  // someone else's by now
        if session.accessToken != old.accessToken { return session }
        if let refreshing { return try await refreshing.value }
        let task = Task { () throws -> CloudSession in
            do {
                let new = try await token("refresh_token", ["refresh_token": old.refreshToken])
                // Logged out or switched account while waiting: don't bring the old login back.
                guard self.session?.refreshToken == old.refreshToken else { throw CloudError.signedOut }
                use(new)
                return new
            } catch CloudError.password(.tooFast) { throw CloudError.offline  // not the user's doing: sync just tries again
            } catch CloudError.rejected(let status) where (400...403).contains(status) {
                if self.session?.refreshToken == old.refreshToken { use(nil) }
                throw CloudError.signedOut
            }
        }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await http.data(for: request) }
        catch is CancellationError { throw CancellationError() }
        catch { throw CloudError.offline }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudError(status: status, body: data) }
        return data
    }
}

/// The session in the Keychain: readable after the first unlock, so payments logged while locked can sync, and
/// never copied to another device.
enum SessionKeychain {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.amiryzat.trekk.session", kSecAttrAccount: "supabase"]
    }

    static func load() -> CloudSession? {
        var result: CFTypeRef?
        let search = query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { a, _ in a }
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(CloudSession.self, from: data)
    }

    static func save(_ session: CloudSession?) {
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        SecItemAdd(query.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { a, _ in a } as CFDictionary, nil)
    }
}
