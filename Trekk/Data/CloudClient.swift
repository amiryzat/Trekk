import CryptoKit
import Foundation
import Security

/// Trekk's Supabase project. Both values are public by design: row level security decides what each login can reach.
/// Never put a service_role key or the Google client secret in the app.
enum CloudConfig {
    static let url = URL(string: "https://rnfbwkezotwdwdqletms.supabase.co")!
    static let key = "sb_publishable_z2OGiR42T0kwqVLYQFukHg_MI4GZovu"
    static let scheme = "com.amiryzat.trekk"
    static let redirect = "com.amiryzat.trekk://auth/callback"
}

enum CloudError: Error, Equatable {
    case offline, signedOut, notSetUp, cancelled
    case rejected(Int)
    case password(PasswordProblem)

    var message: String {
        switch self {
        case .offline: "Can't reach the server. Trekk keeps working and syncs when you're back online."
        case .signedOut: "Your login expired. Log in again to keep syncing."
        case .notSetUp: "Google login isn't switched on for Trekk yet."
        case .cancelled: "Login cancelled."
        case .rejected: "The server couldn't save that. Trekk will try again."
        case .password(let problem): problem.message
        }
    }

    init(status: Int, body: Data) {
        struct Reply: Decodable { var error_code: String? }
        // 5xx and 429 are the server's trouble (or a paused project), not this data's.
        if status >= 500 || status == 429 || status == 408 || status == 0 { self = .offline }
        else if let code = (try? JSONDecoder().decode(Reply.self, from: body))?.error_code,
                let problem = PasswordProblem(rawValue: code) { self = .password(problem) }
        else { self = .rejected(status) }
    }
}

/// What the login server says about a password or a username. Raw value = its `error_code`.
enum PasswordProblem: String {
    case weak = "weak_password", same = "same_password", loginTooOld = "reauthentication_needed"
    case wrong = "invalid_credentials", switchedOff = "email_provider_disabled"
    case nameTaken = "username_taken", nameInvalid = "username_invalid", tooManyTries = "too_many_tries"

    var message: String {
        switch self {
        case .weak: "That password is too easy to guess. Choose a longer one."
        case .same: "That's already your password. Choose a different one."
        case .loginTooOld: "Sign out, sign in again, then set the password."
        case .wrong: "Wrong username, email or password. No password yet? Use Google."
        case .switchedOff: "Password login isn't switched on for Trekk yet."
        case .nameTaken: "That username is taken. Choose another one."
        case .nameInvalid: "Use 3 to 20 letters, numbers, dots or underscores."
        case .tooManyTries: "Too many tries. Wait 15 minutes, or continue with Google."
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
}

/// What the sync engine asks of the server. Tests use an in-memory one.
@MainActor protocol SyncServer {
    /// Every row changed at or after `since`, oldest first.
    func rows(in table: SyncTable, since: String?) async throws -> [SyncRow]
    func save(_ rows: [SyncRow], in table: SyncTable) async throws
    func markDeleted(_ rows: [SyncRow], in table: SyncTable) async throws
    /// The login's reserved username.
    func username() async throws -> String?
    /// Reserves it, in place of the one before. Throws `nameTaken` when it's someone else's.
    func claim(_ username: String) async throws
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

    /// False until the provider ("google", or "email" for passwords) is switched on in Supabase.
    func isOn(_ provider: String) async throws -> Bool {
        struct Settings: Decodable { var external: [String: Bool] }
        let data = try await send(request("auth/v1/settings"))
        return (try? JSONDecoder().decode(Settings.self, from: data))?.external[provider] == true
    }

    /// The server doesn't say when a Google login also has a password, so `setPassword` leaves a note with the user.
    func hasPassword() async throws -> Bool {
        struct User: Decodable {
            struct Identity: Decodable { var provider: String }
            var identities: [Identity]?
            var user_metadata: SyncRow?
        }
        let user = try JSONDecoder().decode(User.self, from: try await sendAuthorized(request("auth/v1/user")))
        return user.identities?.contains { $0.provider == "email" } == true || user.user_metadata?["has_password"] == .bool(true)
    }

    /// The server also ends the logins on the user's other phones.
    func setPassword(_ password: String) async throws {
        var request = request("auth/v1/user")
        request.httpMethod = "PUT"
        request.httpBody = try JSONEncoder().encode(["password": password.json, "data": .object(["has_password": .bool(true)])])
        _ = try await sendAuthorized(request)
    }

    struct Login {
        let url: URL
        fileprivate let verifier: String
    }

    static func startLogin() -> Login {
        var bytes = [UInt8](repeating: 0, count: 32)
        precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess)
        let verifier = base64URL(Data(bytes))
        var parts = URLComponents(url: CloudConfig.url.appending(path: "auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [
            .init(name: "provider", value: "google"), .init(name: "redirect_to", value: CloudConfig.redirect),
            .init(name: "code_challenge", value: challenge(verifier)), .init(name: "code_challenge_method", value: "s256"),
            .init(name: "prompt", value: "select_account"),
        ]
        return Login(url: parts.url!, verifier: verifier)
    }

    /// Turns the address the browser came back with into a session. The caller decides whether to keep it.
    func finish(_ login: Login, callback: URL) async throws -> CloudSession {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw CloudError.cancelled }
        return try await token("pkce", ["auth_code": code, "code_verifier": login.verifier])
    }

    static func challenge(_ verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// "login" or "signup". Supabase only knows emails, so its function `username` does this. Answers like `token`.
    func usernameSession(_ action: String, _ username: String, _ password: String) async throws -> CloudSession {
        try await session(from: request("functions/v1/username"), ["action": action, "username": username, "password": password])
    }

    func token(_ grant: String, _ body: [String: String]) async throws -> CloudSession {
        try await session(from: request("auth/v1/token", query: [.init(name: "grant_type", value: grant)]), body)
    }

    private func session(from request: URLRequest, _ body: [String: String]) async throws -> CloudSession {
        struct Reply: Decodable {
            struct User: Decodable { var id: String; var email: String?; var user_metadata: SyncRow? }
            var access_token: String; var refresh_token: String; var expires_in: Double; var user: User
        }
        var request = request
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        let reply = try JSONDecoder().decode(Reply.self, from: try await send(request))
        var name: String?
        if case .string(let text)? = reply.user.user_metadata?["full_name"] ?? reply.user.user_metadata?["name"] { name = text }
        let email = reply.user.email ?? ""
        return CloudSession(accessToken: reply.access_token, refreshToken: reply.refresh_token,
                            expiresAt: Date(timeIntervalSinceNow: reply.expires_in), userID: reply.user.id.lowercased(),
                            email: email.hasSuffix(Username.noEmail) ? "" : email, name: name)
    }

    /// Ends this phone's session. Works offline too; the server copy then expires by itself.
    func logOut() async {
        if let session, !session.accessToken.isEmpty {
            var request = request("auth/v1/logout", query: [.init(name: "scope", value: "local")])
            request.httpMethod = "POST"
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
            use(nil)
            _ = try? await send(request)
        }
        use(nil)
    }

    func deleteAccount() async throws {
        var request = request("rest/v1/rpc/delete_my_account")
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        _ = try await sendAuthorized(request)
        use(nil)
    }

    // MARK: Tables

    func rows(in table: SyncTable, since: String?) async throws -> [SyncRow] {
        var result: [SyncRow] = []
        // A row saved by a slower request can get an earlier time than one already seen, so look back a minute.
        var filter = since.flatMap(SyncTime.date).map { "(updated_at.gte.\"\(SyncTime.string($0 - 60))\")" }
        while true {
            var query: [URLQueryItem] = [.init(name: "select", value: "*"), .init(name: "order", value: "updated_at.asc,id.asc"),
                                         .init(name: "limit", value: "500")]
            if let filter { query.append(.init(name: "or", value: filter)) }
            let data = try await sendAuthorized(request("rest/v1/\(table.rawValue)", query: query))
            let page = try JSONDecoder().decode([SyncRow].self, from: data)
            result += page
            guard page.count == 500, case .string(let time)? = page.last?["updated_at"],
                  case .string(let id)? = page.last?["id"] else { return result }
            filter = "(updated_at.gt.\"\(time)\",and(updated_at.eq.\"\(time)\",id.gt.\(id)))"
        }
    }

    func save(_ rows: [SyncRow], in table: SyncTable) async throws {
        var request = request("rest/v1/\(table.rawValue)", query: [.init(name: "on_conflict", value: "user_id,id")])
        request.httpMethod = "POST"
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(rows)
        _ = try await sendAuthorized(request)
    }

    func markDeleted(_ rows: [SyncRow], in table: SyncTable) async throws {
        for row in rows {
            guard case .string(let id)? = row["id"] else { continue }
            var request = request("rest/v1/\(table.rawValue)", query: [.init(name: "id", value: "eq.\(id)")])
            request.httpMethod = "PATCH"
            request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            var body = row
            body["id"] = nil
            body["deleted_at"] = row["edited_at"]
            request.httpBody = try JSONEncoder().encode(body)
            _ = try await sendAuthorized(request)
        }
    }

    // MARK: Username

    func username() async throws -> String? {
        let data = try await sendAuthorized(request("rest/v1/usernames", query: [.init(name: "select", value: "username")]))
        guard case .string(let name)? = try JSONDecoder().decode([SyncRow].self, from: data).first?["username"] else { return nil }
        return name
    }

    func claim(_ username: String) async throws {
        var request = request("rest/v1/usernames", query: [.init(name: "on_conflict", value: "user_id")])
        request.httpMethod = "POST"
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(["username": username])
        do { _ = try await sendAuthorized(request) } catch CloudError.rejected(409) { throw CloudError.password(.nameTaken) }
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

    private func sendAuthorized(_ request: URLRequest) async throws -> Data {
        guard let current = session else { throw CloudError.signedOut }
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
        if let session, session.accessToken != old.accessToken { return session }
        if let refreshing { return try await refreshing.value }
        let task = Task { () throws -> CloudSession in
            do {
                let new = try await token("refresh_token", ["refresh_token": old.refreshToken])
                // Logged out or switched account while waiting: don't bring the old login back.
                guard session?.refreshToken == old.refreshToken else { throw CloudError.signedOut }
                use(new)
                return new
            } catch CloudError.rejected(let status) where (400...403).contains(status) {
                if session?.refreshToken == old.refreshToken { use(nil) }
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
