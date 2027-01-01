import AuthenticationServices
import Foundation
import SwiftData
import Testing
@testable import Trekk

/// All data is synthetic. Android has the same cases.
@Suite("Login rules") struct LoginRuleTests {
    @Test func addresses() {
        for good in ["a@b.co", " zz.synthetic+shop@example.com ", "ZZ@Example.COM", "o'zz@mail.example.my", "a@b@example.com", "zz@bücher.example"] {
            #expect(EmailAddress.isValid(good), "\(good)")
        }
        for bad in ["", "zz", "@example.com", "zz@", "zz@example", "zz@.com", "zz@example..com", "zz@example.com.", "z z@example.com",
                    "zz@exa mple.com", "zz@example.c", "zz@example.c0m", "zz\u{0}@example.com", String(repeating: "z", count: 65) + "@example.com",
                    "zz@" + String(repeating: "example.", count: 32) + "com"] {
            #expect(!EmailAddress.isValid(bad), "\(bad)")
        }
        #expect(EmailAddress.clean(" ZZ@Example.com\n") == "ZZ@Example.com" && EmailAddress.key(" ZZ@Example.com\n") == "zz@example.com")
    }

    @Test func newPasswords() {
        func problem(_ text: String, _ again: String? = nil) -> String? {
            PasswordRules.problem(text, repeated: again ?? text, username: "zz_synthetic_long", email: "zz.synthetic.person@example.com")
        }
        #expect(problem("seven77")?.contains("8") == true && problem("eight-88") == nil && problem("") != nil)
        #expect(problem("purple kettle under rain") == nil && problem(" purple kettle ünder räin ") == nil && problem("👩‍🚀 purple kettle") == nil)
        #expect(problem("purple kettle under rain", "purple kettle under rains") == "The passwords aren't the same.")
        #expect(problem("purple kettle " + String(repeating: "under rain ", count: 5)) == nil)
        #expect(problem("purple kettle " + String(repeating: "under rain ", count: 6))?.contains("72") == true)
        for easy in ["aaaaaaaaaaaaaaaa", "passwordpassword", "PasswordPassword", "abc123abc123abc1", "123456789012345", "098765432109876",
                     "abcdefghijklmno", "qwertyuiopasdfg", "1q2w3e4r5t6y7u8i", "password", "Password1", "12345678", "87654321", "qwertyui", "abcabcab", "aaaaaaaa", "zz_synthetic_long", "zz.synthetic.person", "ZZ.synthetic.person@example.com"] {
            #expect(problem(easy)?.contains("easy") == true, "\(easy)")
        }
    }

    @Test func theLastWayInStays() {
        func info(_ providers: [String], password: Bool = false) -> LoginInfo {
            LoginInfo(identities: providers.map { .init(id: $0, provider: $0) }, hasPassword: password)
        }
        #expect(!info(["google"]).canDisconnect("google", emailCodes: true))
        #expect(info(["google"], password: true).canDisconnect("google", emailCodes: false))
        #expect(!info(["google", "email"]).canDisconnect("google", emailCodes: false))  // codes can't be sent
        #expect(info(["google", "email"]).canDisconnect("google", emailCodes: true))
        #expect(info(["google", "apple"]).canDisconnect("google", emailCodes: false))
        #expect(!info(["email"], password: true).canDisconnect("google", emailCodes: true))
    }
}

extension ProfileTests {  // one after the other with the rest: they share the pretend server
/// Codes, recovery, connecting accounts and changing the address, against pretend replies.
@MainActor @Suite("Login") struct LoginTests {
    let server = FakeServer()
    let clock = Clock()

    private func session(_ user: String, _ email: String, token: String = "tok") -> String {
        #"{"access_token":"\#(token)","refresh_token":"ref-\#(token)","expires_in":3600,"user":{"id":"\#(user)","email":"\#(email)"}}"#
    }

    private func bodies(_ path: String) throws -> [SyncRow] {
        try StubServer.seen.filter { $0.request.url!.path().dropFirst() == path[...] }.map { try JSONDecoder().decode(SyncRow.self, from: Data($0.body.utf8)) }
    }

    private func withEngine(_ test: (SyncEngine, Repository) async throws -> Void) async throws {
        let container = try Store.container(inMemory: true)
        StubServer.replies = [:]; StubServer.seen = []
        defer { StubServer.replies = [:]; StubServer.seen = []; withExtendedLifetime(container) {} }
        let repo = Repository(context: container.mainContext, defaults: UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!)
        try await test(SyncEngine(repository: repo, server: server, config: StubServer.config), repo)
    }

    @Test func optionsAreRememberedAndOffByDefault() async throws {
        try await withEngine { engine, repo in
            #expect(engine.options == LoginOptions())
            StubServer.replies["GET auth/v1/settings"] = (200, #"{"external":{"google":true,"email":true,"apple":true}}"#)
            StubServer.replies["GET rest/v1/login_options"] = (200, #"[{"email_codes":true,"linking":true}]"#)
            await engine.checkLoginOptions()
            #expect(engine.options == LoginOptions(emailCodes: true, linking: true, apple: true))
            StubServer.replies = ["GET auth/v1/settings": (503, ""), "GET rest/v1/login_options": (503, "")]
            await engine.checkLoginOptions()
            #expect(engine.options.emailCodes)
            #expect(SyncEngine(repository: repo, server: server).options.emailCodes)
            StubServer.replies["GET rest/v1/login_options"] = (200, #"[{"email_codes":false,"linking":false}]"#)
            await engine.checkLoginOptions()
            #expect(!engine.options.emailCodes && !engine.options.linking)
        }
    }

    @Test func aNewAddressIsKeptOnlyAfterTheLastStep() async throws {
        try await withEngine { engine, repo in
            StubServer.replies["POST auth/v1/otp"] = (200, "{}")
            try await engine.sendCode(to: " ZZ@Example.com ")
            #expect(try bodies("auth/v1/otp") == [["email": "zz@example.com".json, "create_user": .bool(true)]])

            StubServer.replies["POST auth/v1/verify"] = (403, #"{"error_code":"otp_expired"}"#)
            await #expect(throws: CloudError.password(.codeWrong)) { try await engine.verify("000000", for: "zz@example.com") }
            StubServer.replies["POST auth/v1/verify"] = (200, session("USER-A", "zz@example.com"))
            StubServer.replies["GET rest/v1/usernames"] = (200, "[]")
            StubServer.replies["GET auth/v1/user"] = (200, #"{"identities":[{"provider":"email"}]}"#)
            let login = try await engine.verify("123456", for: "zz@example.com")
            #expect(!engine.isLoggedIn && repo.linkedUserID == nil && repo.linkedEmail == nil)

            StubServer.replies["POST rest/v1/usernames"] = (409, "{}")
            await #expect(throws: CloudError.password(.nameTaken)) { try await engine.finish(login, username: "zz_taken", password: "purple kettle under rain") }
            #expect(!engine.isLoggedIn && !StubServer.seen.contains { $0.request.httpMethod == "PUT" })
            StubServer.replies["POST rest/v1/usernames"] = (201, "")
            StubServer.replies["PUT auth/v1/user"] = (422, #"{"error_code":"weak_password"}"#)
            await #expect(throws: CloudError.password(.weak)) { try await engine.finish(login, username: "zz_free", password: "purple kettle under rain") }
            #expect(!engine.isLoggedIn)
            // The answer to the first try got lost on the way.
            StubServer.replies["PUT auth/v1/user"] = (422, #"{"error_code":"same_password"}"#)
            try await engine.finish(login, username: "zz_free", password: "purple kettle under rain")
            #expect(engine.isLoggedIn && engine.email == "zz@example.com" && repo.linkedUserID == "user-a")
            #expect(StubServer.seen.last { $0.request.httpMethod == "PUT" }?.request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        }
    }

    /// Signing up with an address that has an account sends no code, and says how that account signs in.
    @Test func signUpStopsAtAnAddressThatHasAnAccount() async throws {
        try await withEngine { engine, _ in
            StubServer.replies["POST auth/v1/otp"] = (200, "{}")
            for (answer, problem) in [(#"{"free":false}"#, PasswordProblem.emailTaken), (#"{"free":false,"google":true}"#, .emailIsGoogles)] {
                StubServer.replies["POST functions/v1/username"] = (200, answer)
                await #expect(throws: CloudError.password(problem)) { try await engine.startSignUp(email: "zz@example.com") }
            }
            #expect(!StubServer.seen.contains { $0.request.url!.path().contains("otp") })
            StubServer.replies["POST functions/v1/username"] = (200, #"{"free":true}"#)
            try await engine.startSignUp(email: "zz@example.com")
            #expect(StubServer.seen.contains { $0.request.url!.path().contains("otp") })
            StubServer.replies["POST functions/v1/username"] = (400, #"{"error_code":"invalid_credentials","google":true}"#)
            await engine.logIn(name: "zz@example.com", password: "purple kettle under rain")
            #expect(engine.status == .failed(PasswordProblem.noPassword.message) && !engine.isLoggedIn)
        }
    }

    /// The account was made after the code went out. The code must not open it.
    @Test func aSignUpCodeNeverOpensAnAccount() async throws {
        try await withEngine { engine, repo in
            StubServer.replies["POST auth/v1/verify"] = (200, session("USER-A", "zz@example.com"))
            StubServer.replies["POST auth/v1/logout"] = (204, "")
            for (name, user, problem) in [(#"[{"username":"zz"}]"#, #"{"identities":[{"provider":"email"}]}"#, PasswordProblem.emailTaken),
                                          ("[]", #"{"identities":[{"provider":"google"},{"provider":"email"}]}"#, .emailIsGoogles),
                                          ("[]", #"{"identities":[{"provider":"google"}],"user_metadata":{"has_password":true}}"#, .emailTaken)] {
                StubServer.replies["GET rest/v1/usernames"] = (200, name)
                StubServer.replies["GET auth/v1/user"] = (200, user)
                await #expect(throws: CloudError.password(problem)) { try await engine.verify("123456", for: "zz@example.com") }
                #expect(!engine.isLoggedIn && repo.linkedUserID == nil && StubServer.seen.last?.request.url?.query() == "scope=local")
            }
        }
    }

    @Test func aForgottenPassword() async throws {
        try await withEngine { engine, repo in
            StubServer.replies["POST auth/v1/recover"] = (200, "{}")
            // Supabase would answer 200 and send nothing, so the reason comes first and nobody waits for a code.
            StubServer.replies["POST functions/v1/username"] = (400, #"{"error_code":"reset_unverified"}"#)
            await #expect(throws: CloudError.password(.emailUnverified)) { try await engine.sendReset(to: "zz@example.com") }
            StubServer.replies["POST functions/v1/username"] = (400, #"{"error_code":"reset_unknown"}"#)
            await #expect(throws: CloudError.password(.emailUnknown)) { try await engine.sendReset(to: "zz@example.com") }
            #expect(!StubServer.seen.contains { $0.request.url!.path().contains("recover") })
            StubServer.replies["POST functions/v1/username"] = (200, "{}")
            let verifier = try await engine.sendReset(to: " ZZ@example.com")
            #expect(try bodies("auth/v1/recover") == [["email": "zz@example.com".json, "code_challenge": CloudClient.challenge(verifier).json, "code_challenge_method": "s256".json]])
            #expect(StubServer.seen.last?.request.url?.query(percentEncoded: false)?.contains("redirect_to=com.amiryzat.trekk://auth/callback") == true)

            // The link in the email, and the code from it, give the same login. Nobody is signed in by either.
            StubServer.replies["POST auth/v1/token"] = (200, session("USER-A", "zz@example.com"))
            let login = try await engine.openReset(URL(string: CloudConfig.redirect + "?code=zz")!, verifier: verifier)
            #expect(try bodies("auth/v1/token") == [["auth_code": "zz".json, "code_verifier": verifier.json]])
            StubServer.replies["POST auth/v1/verify"] = (200, session("USER-A", "zz@example.com"))
            let same = try await engine.verify("123456", for: "zz@example.com", recovering: true)
            #expect(same.userID == login.userID)

            StubServer.replies["PUT auth/v1/user"] = (422, #"{"error_code":"same_password"}"#)
            await #expect(throws: CloudError.password(.same)) { try await engine.resetPassword(login, to: "purple kettle under rain") }
            StubServer.replies["PUT auth/v1/user"] = (200, "{}")
            StubServer.replies["POST auth/v1/logout"] = (204, "")
            try await engine.resetPassword(login, to: "purple kettle under rain")
            #expect(!engine.isLoggedIn && repo.linkedUserID == nil && engine.person == .nobody)
            #expect(StubServer.seen.last?.request.url?.query() == "scope=local" && StubServer.seen.last?.request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")

            await #expect(throws: CloudError.password(.codeWrong)) {
                try await engine.openReset(URL(string: CloudConfig.redirect + "?error=access_denied&error_code=otp_expired#error_code=otp_expired")!, verifier: verifier)
            }
        }
    }

    /// A request that started for one person must not go out with the next one's login.
    @Test func anExpiredLoginIsNeverSwappedForSomeoneElses() async throws {
        func login(_ user: String, _ token: String, _ left: TimeInterval) -> CloudSession {
            CloudSession(accessToken: token, refreshToken: "ref-\(token)", expiresAt: Date(timeIntervalSinceNow: left), userID: user, email: "")
        }
        StubServer.replies = ["POST auth/v1/token": (200, session("USER-A", "zz@example.com", token: "tok2")), "POST rest/v1/transactions": (201, "")]
        StubServer.seen = []
        defer { StubServer.replies = [:]; StubServer.seen = [] }
        let client = CloudClient(session: login("user-a", "tok", 0), config: StubServer.config) { _ in }
        let upload = Task { try await client.save([["id": "zz".json]], in: .transactions) }
        await Task.yield()
        client.use(login("user-b", "tok-b", 3600))
        await #expect(throws: CloudError.signedOut) { try await upload.value }
        #expect(!StubServer.seen.contains { $0.request.url!.path().hasSuffix("transactions") })
        #expect(client.session?.userID == "user-b")
    }

    @Test func problemsSayWhatTheyAre() async throws {
        try await withEngine { engine, _ in
            for (status, code, problem) in [(429, "over_email_send_rate_limit", PasswordProblem.codeTooSoon), (429, "over_request_rate_limit", .tooFast),
                                            (400, "email_address_invalid", .emailInvalid), (400, "email_address_not_authorized", .emailNotAllowed)] {
                StubServer.replies["POST auth/v1/otp"] = (status, #"{"error_code":"\#(code)"}"#)
                await #expect(throws: CloudError.password(problem)) { try await engine.sendCode(to: "zz@example.com") }
            }
            for reply in [(429, "{}"), (503, #"{"error_code":"over_request_rate_limit"}"#)] {
                StubServer.replies["POST auth/v1/otp"] = reply
                await #expect(throws: CloudError.offline) { try await engine.sendCode(to: "zz@example.com") }
            }
        }
    }

    @Test func whatTheBrowserComesBackWith() async throws {
        let client = CloudClient(session: nil, config: StubServer.config) { _ in }
        for (query, error) in [("", CloudError.cancelled), ("?error=access_denied", .cancelled), ("?error=access_denied&error_code=identity_already_exists", .password(.connectedElsewhere)),
                               ("#error=server_error&error_code=unexpected_failure", .browserFailed), ("?error=server_error", .browserFailed)] {
            await #expect(throws: error) { try await client.finish(CloudClient.startLogin(), callback: URL(string: CloudConfig.redirect + query)!) }
        }
        #expect(CloudClient.startLogin("apple").url.query()?.contains("provider=apple") == true && CloudClient.startLogin("apple").url.query()?.contains("prompt") == false)
    }

    /// The address on this phone follows the login. Otherwise whoever registers the old one would count as the same
    /// person, and this phone's payments would go to them.
    @Test func anOldAddressIsNobodysKey() async throws {
        try await withEngine { engine, repo in
            StubServer.replies["POST functions/v1/username"] = (200, session("USER-A", "zz-old@example.com"))
            await engine.logIn(name: "zz-old@example.com", password: "synthetic-1")
            _ = try repo.createAccount(name: "Synthetic", provider: .ryt)
            await engine.sync()
            #expect(repo.linkedEmail == "zz-old@example.com")

            StubServer.replies["PUT auth/v1/user"] = (200, "{}")
            try await engine.changeEmail(to: "zz-new@example.com")
            StubServer.replies["POST auth/v1/verify"] = (200, #"{"msg":"Confirmation link accepted. Please proceed to confirm link sent to the other email","code":200}"#)
            #expect(try await !engine.confirmEmailChange("111111", for: "zz-new@example.com"))
            #expect(repo.linkedEmail == "zz-old@example.com")
            StubServer.replies["POST auth/v1/verify"] = (200, session("USER-A", "zz-new@example.com", token: "tok2"))
            #expect(try await engine.confirmEmailChange("222222", for: "zz-old@example.com"))
            #expect(engine.email == "zz-new@example.com" && repo.linkedEmail == "zz-new@example.com" && repo.linkedUserID == "user-a")

            await engine.logOut()
            server.tables = [:]
            StubServer.replies["POST functions/v1/username"] = (200, session("USER-B", "zz-old@example.com"))
            await engine.logIn(name: "zz-old@example.com", password: "synthetic-1")
            #expect(engine.repository !== repo && engine.repository.linkedUserID == "user-b" && server.live(.accounts).isEmpty)
            #expect(try engine.repository.accounts().isEmpty)
        }
    }

    /// Changed on another phone: this one learns it when it renews its login.
    @Test func theAddressFollowsARenewal() async throws {
        try await withEngine { engine, repo in
            StubServer.replies["POST functions/v1/username"] = (200, session("USER-A", "zz-old@example.com").replacingOccurrences(of: "3600", with: "1"))
            await engine.logIn(name: "zz-old@example.com", password: "synthetic-1")
            StubServer.replies["POST auth/v1/token"] = (200, session("USER-A", "zz-new@example.com", token: "tok2"))
            StubServer.replies["GET auth/v1/user"] = (200, "{}")
            _ = try await engine.loginInfo()
            #expect(repo.linkedEmail == "zz-new@example.com")
            await engine.sync()
            #expect(engine.email == "zz-new@example.com")
        }
    }

    @Test func anAccountWithoutAnAddressGetsOne() async throws {
        try await withEngine { engine, repo in
            StubServer.replies["POST functions/v1/username"] = (200, session("USER-A", "0000@username.trekk.invalid"))
            await engine.logIn(name: "zz", password: "synthetic-1")
            #expect(engine.email == "" && repo.linkedEmail == "")
            StubServer.replies["POST auth/v1/otp"] = (200, "{}")
            try await engine.changeEmail(to: "zz@example.com")
            StubServer.replies["POST auth/v1/verify"] = (200, session("USER-TEMP", "zz@example.com", token: "proof"))
            StubServer.replies["POST functions/v1/account"] = (400, #"{"error_code":"email_exists"}"#)
            await #expect(throws: CloudError.password(.emailTaken)) { try await engine.addEmail("zz@example.com", code: "123456") }
            #expect(engine.email == "" && repo.linkedUserID == "user-a")
            StubServer.replies["POST functions/v1/account"] = (200, #"{"email":"zz@example.com"}"#)
            StubServer.replies["POST auth/v1/token"] = (200, session("USER-A", "zz@example.com", token: "tok2"))
            try await engine.addEmail("zz@example.com", code: "123456")
            #expect(engine.email == "zz@example.com" && repo.linkedUserID == "user-a")
            let call = try #require(StubServer.seen.last { $0.request.url!.path().hasSuffix("account") })
            #expect(call.request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
            #expect(try bodies("functions/v1/account").last == ["action": "adopt_email".json, "proof": "proof".json])
        }
    }

    /// Verify in Account & Security, for the address typed at sign-up.
    @Test func theTypedAddressIsVerified() async throws {
        try await withEngine { engine, repo in
            let unproven = #"{"access_token":"tok","refresh_token":"ref","expires_in":3600,"user":{"id":"USER-A","email":"0000@username.trekk.invalid","user_metadata":{"typed_email":"ZZ@example.com"}}}"#
            StubServer.replies["POST functions/v1/username"] = (200, unproven)
            await engine.logIn(name: "zz", password: "synthetic-1")
            #expect(engine.email == "" && engine.typedEmail == "ZZ@example.com")
            func mails() -> Int { StubServer.seen.count { $0.request.url!.path().hasSuffix("otp") } }

            // While no codes can be sent, nothing is, whatever this phone remembers.
            StubServer.replies["POST auth/v1/otp"] = (200, "{}")
            StubServer.replies["GET rest/v1/login_options"] = (200, #"[{"email_codes":false,"linking":false}]"#)
            await #expect(throws: CloudError.password(.emailNotAllowed)) { try await engine.startVerifying() }
            StubServer.replies["GET rest/v1/login_options"] = (503, "")
            await #expect(throws: CloudError.offline) { try await engine.startVerifying() }
            #expect(mails() == 0 && engine.verifyCodeSentAt == nil)

            StubServer.replies["GET rest/v1/login_options"] = (200, #"[{"email_codes":true,"linking":true}]"#)
            StubServer.replies["POST auth/v1/otp"] = (429, #"{"error_code":"over_email_send_rate_limit"}"#)
            await #expect(throws: CloudError.password(.codeTooSoon)) { try await engine.startVerifying() }
            #expect(engine.verifyCodeSentAt == nil)
            StubServer.replies["POST auth/v1/otp"] = (200, "{}")
            try await engine.startVerifying()
            #expect(try bodies("auth/v1/otp").last == ["email": "zz@example.com".json, "create_user": .bool(true)])
            // Opened again after reading the mail: no second one. An old one doesn't count.
            let sent = mails()
            try await engine.startVerifying()
            #expect(mails() == sent && engine.verifyCodeSentAt != nil)
            repo.defaults.set(["user-a": Date(timeIntervalSinceNow: -601)], forKey: "trekk.verify.sent")
            try await engine.startVerifying()
            #expect(mails() == sent + 1)
            // Nor does one that went to whoever used these settings before.
            repo.defaults.set(["user-b": Date.now], forKey: "trekk.verify.sent")
            try await engine.startVerifying()
            #expect(mails() == sent + 2)

            StubServer.replies["POST auth/v1/verify"] = (403, #"{"error_code":"otp_expired"}"#)
            await #expect(throws: CloudError.password(.codeWrong)) { try await engine.verifyEmail("000000") }
            StubServer.replies["POST auth/v1/verify"] = (200, session("USER-TEMP", "zz@example.com", token: "proof"))
            StubServer.replies["POST functions/v1/account"] = (400, #"{"error_code":"email_exists"}"#)
            await #expect(throws: CloudError.password(.emailTaken)) { try await engine.verifyEmail("123456") }
            #expect(engine.email == "" && engine.typedEmail == "ZZ@example.com" && repo.linkedUserID == "user-a")
            StubServer.replies["POST functions/v1/account"] = (200, #"{"email":"zz@example.com"}"#)
            StubServer.replies["POST auth/v1/token"] = (200, session("USER-A", "zz@example.com", token: "tok2"))
            try await engine.verifyEmail("123456")
            #expect(engine.email == "zz@example.com" && engine.typedEmail == nil && repo.linkedUserID == "user-a" && engine.verifyCodeSentAt == nil)
        }
    }

    @Test func connectingAndDisconnectingGoogle() async throws {
        try await withEngine { engine, repo in
            StubServer.replies["POST functions/v1/username"] = (200, session("USER-A", "0000@username.trekk.invalid"))
            await engine.logIn(name: "zz", password: "synthetic-1")
            StubServer.replies["GET auth/v1/user/identities/authorize"] = (404, #"{"error_code":"manual_linking_disabled"}"#)
            await #expect(throws: CloudError.password(.linkingOff)) { try await engine.connect("google") { $0 } }

            StubServer.replies["GET auth/v1/user/identities/authorize"] = (200, #"{"url":"https://example.com/login"}"#)
            await #expect(throws: CloudError.cancelled) { try await engine.connect("google") { _ in throw CancellationError() } }
            // iOS refuses to open the page while Face ID is still closing. Trekk asks again, and says so when that never ends.
            var asked = 0
            await #expect(throws: CloudError.cancelled) { try await engine.connect("google") { _ in
                asked += 1
                throw ASWebAuthenticationSessionError(asked < 4 ? .presentationContextInvalid : .canceledLogin)
            } }
            #expect(asked == 4)
            await #expect(throws: CloudError.browserFailed) { try await engine.connect("google") { _ in throw URLError(.badURL) } }
            engine.patience = .zero
            await #expect(throws: CloudError.pageRefused) { try await engine.connect("google") { _ in throw ASWebAuthenticationSessionError(.presentationContextInvalid) } }
            await #expect(throws: CloudError.cancelled) { try await engine.connect("google") { _ in throw ASWebAuthenticationSessionError(.canceledLogin) } }
            // Someone else's login must never replace this one.
            StubServer.replies["POST auth/v1/token"] = (200, session("USER-B", "zz@example.com"))
            await #expect(throws: CloudError.browserFailed) { try await engine.connect("google") { _ in URL(string: CloudConfig.redirect + "?code=zz")! } }
            #expect(repo.linkedUserID == "user-a" && engine.email == "")

            StubServer.replies["POST auth/v1/token"] = (200, session("USER-A", "zz@example.com", token: "tok2"))
            StubServer.replies["POST functions/v1/account"] = (200, "{}")
            try await engine.connect("google") { _ in URL(string: CloudConfig.redirect + "?code=zz")! }
            #expect(engine.email == "zz@example.com" && repo.linkedUserID == "user-a")
            #expect(try bodies("functions/v1/account").last == ["action": "adopt_google".json])
            // Also asked by someone with an address of their own: the Google account can belong to another Trekk account.
            StubServer.replies["POST functions/v1/account"] = (400, #"{"error_code":"identity_already_exists"}"#)
            await #expect(throws: CloudError.password(.connectedElsewhere)) { try await engine.connect("google") { _ in URL(string: CloudConfig.redirect + "?code=zz")! } }
            #expect(engine.isLoggedIn && engine.email == "zz@example.com")
            StubServer.replies["POST functions/v1/account"] = (200, "{}")

            let google = LoginInfo.Identity(id: "id-g", provider: "google")
            await #expect(throws: CloudError.password(.onlyWay)) { try await engine.disconnect("google", from: LoginInfo(identities: [google])) }
            StubServer.replies["DELETE auth/v1/user/identities/id-g"] = (200, "{}")
            StubServer.seen = []
            try await engine.disconnect("google", from: LoginInfo(identities: [google], hasPassword: true))
            // The password gets its own way in before Google goes.
            #expect(StubServer.seen.prefix(2).map { "\($0.request.httpMethod!) \($0.request.url!.lastPathComponent)" } == ["POST account", "DELETE id-g"])
        }
    }

    @Test func whetherAUsernameIsFree() async throws {
        try await withEngine { engine, _ in
            StubServer.replies["POST functions/v1/username"] = (200, session("USER-A", "0000@username.trekk.invalid"))
            await engine.logIn(name: "zz", password: "synthetic-1")
            for (reply, answer) in [("true", true as Bool?), ("false", false), ("null", nil)] {
                StubServer.replies["POST rest/v1/rpc/username_is_free"] = (200, reply)
                #expect(await engine.isFree("zz_2") == answer)
            }
            StubServer.replies["POST rest/v1/rpc/username_is_free"] = (503, "")
            #expect(await engine.isFree("zz_2") == nil)
        }
    }
}
}
