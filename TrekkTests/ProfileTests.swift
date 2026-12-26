import Foundation
import SwiftData
import Testing
import UIKit
@testable import Trekk

/// Answers Trekk's requests without a network. Used by one test at a time.
final class StubServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var replies: [String: (Int, String)] = [:]  // "GET auth/v1/user"
    nonisolated(unsafe) static var seen: [(request: URLRequest, body: String)] = []

    static var config: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubServer.self]
        return config
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(contentsOf: buffer[..<count]) }
            stream.close()
        }
        Self.seen.append((request, String(decoding: body, as: UTF8.self)))
        let (status, text) = Self.replies["\(request.httpMethod!) \(request.url!.path().dropFirst())"] ?? (404, "{}")
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// All data is synthetic.
@MainActor @Suite("Profile", .serialized) struct ProfileTests {
    let server = FakeServer()
    let clock = Clock()

    private func profile(_ phone: Phone) throws -> ProfileModel? {
        let all = try phone.repo.context.fetch(FetchDescriptor<ProfileModel>())
        #expect(all.count <= 1)
        return all.first
    }

    @Test func nameAndPictureTravelAndTheNewestEditWins() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try a.repo.setUsername("  Synthetic 😀  ")  // before any login
        try a.repo.setProfilePicture(Data([1, 2, 3]))
        #expect(try a.repo.queuedChanges().isEmpty)
        try b.repo.setUsername("Typed as a guest")  // newer, but the account's own profile is never replaced silently
        try await a.logIn()
        #expect(server.live(.profiles).count == 1)
        try await b.logIn()
        await a.engine.sync()
        for phone in [a, b] {
            #expect(try profile(phone)?.username?.hasPrefix("Synthetic") == true)
            #expect(try profile(phone)?.picture == Data([1, 2, 3]))
        }
        try b.repo.setUsername("Newer")
        try b.repo.setProfilePicture(nil)
        await b.engine.sync(); await a.engine.sync()
        for phone in [a, b] {
            #expect(try profile(phone)?.username == "Newer")
            #expect(try profile(phone)?.picture == nil)
        }

        try a.repo.setProfilePicture(Data([4, 5]))
        await a.engine.sync(); await b.engine.sync()
        #expect(try profile(b)?.picture == Data([4, 5]))
        #expect(try profile(b)?.username == "Newer")

        try b.repo.setUsername(" ")
        try b.repo.setProfilePicture(nil)
        await b.engine.sync(); await a.engine.sync()
        #expect(try profile(a)?.username == nil && profile(a)?.picture == nil)
        #expect(a.engine.status == .idle && b.engine.status == .idle)
        #expect(server.live(.profiles).count == 1)
    }

    @Test func anotherLoginDoesNotKeepTheProfile() async throws {
        let a = try Phone(server, clock: clock)
        try a.repo.setUsername("First person")
        try await a.logIn()
        await a.engine.logOut()
        #expect(try profile(a)?.username == "First person")
        server.tables = [:]  // the other person's own, empty cloud
        try await a.logIn("user-b", email: "b@example.com")
        #expect(a.engine.isLoggedIn && a.repo.linkedUserID == "user-b")
        #expect(try profile(a) == nil)
        #expect(server.live(.profiles).isEmpty)
    }

    @Test func aNameIsOptionalAndShortEnoughForTheServer() throws {
        let phone = try Phone(server, clock: clock)
        try phone.repo.setUsername(String(repeating: "a", count: 60))
        #expect(throws: RepositoryError.invalidName(.tooLong)) { try phone.repo.setUsername(String(repeating: "a", count: 61)) }
        // One family emoji is seven characters to the server.
        #expect(throws: RepositoryError.invalidName(.tooLong)) { try phone.repo.setUsername(String(repeating: "👨‍👩‍👧‍👦", count: 9)) }
        #expect(try profile(phone)?.username?.count == 60)
    }

    @Test func picturesBecomeSmallSquaresWithoutLocation() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 400), format: format).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 400))
            UIColor.blue.setFill(); context.fill(CGRect(x: 400, y: 0, width: 400, height: 400))
        }
        let original = NSMutableData()
        let file = try #require(CGImageDestinationCreateWithData(original, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(file, wide.cgImage!, [kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 3.1, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 101.7, kCGImagePropertyGPSLongitudeRef: "E"]] as CFDictionary)
        #expect(CGImageDestinationFinalize(file))
        func properties(_ data: Data) throws -> [CFString: Any] {
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        }
        #expect(try properties(original as Data)[kCGImagePropertyGPSDictionary] != nil)

        let result = try #require(CropPicture(original as Data)?.data(for: .profile))
        let info = try properties(result)
        #expect(info[kCGImagePropertyPixelWidth] as? Int == 320 && info[kCGImagePropertyPixelHeight] as? Int == 320)
        #expect(info[kCGImagePropertyGPSDictionary] == nil)
        #expect(result.base64EncodedString().count <= 400_000)
        // Only the blue middle is left.
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(UIImage(data: result)!.cgImage!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(pixel[2] > 200 && pixel[0] < 60)
        #expect(CropPicture(Data("not a picture".utf8)) == nil)
    }

    @Test func passwordRequestsAndErrors() async throws {
        let container = try Store.container(inMemory: true)
        defer { StubServer.replies = [:]; StubServer.seen = []; withExtendedLifetime(container) {} }
        let repo = Repository(context: container.mainContext, defaults: UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!)
        let engine = SyncEngine(repository: repo, server: server, config: StubServer.config)

        StubServer.replies["GET auth/v1/settings"] = (200, #"{"external":{"google":true,"email":false}}"#)
        await engine.checkLoginOptions()
        #expect(engine.passwordLoginIsOn == false)
        StubServer.replies["GET auth/v1/settings"] = (200, #"{"external":{"google":true,"email":true}}"#)
        await engine.checkLoginOptions()
        #expect(engine.passwordLoginIsOn == true)

        StubServer.replies["POST functions/v1/username"] = (400, #"{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}"#)
        await engine.logIn(name: "a@example.com", password: "synthetic-1")
        #expect(engine.status == .failed(PasswordProblem.wrong.message))
        #expect(!engine.isLoggedIn && repo.linkedUserID == nil)

        StubServer.replies["POST functions/v1/username"] = (200, #"{"access_token":"tok","refresh_token":"ref","expires_in":3600,"user":{"id":"USER-A","email":"a@example.com","user_metadata":{"typed_email":"zz@example.com"}}}"#)
        await engine.logIn(name: " a@example.com ", password: "synthetic-1")
        #expect(engine.isLoggedIn && engine.status == .idle && repo.linkedUserID == "user-a")
        let login = try #require(StubServer.seen.last)
        #expect(engine.email == "a@example.com" && engine.typedEmail == nil)  // a proven one is the only one
        #expect(try JSONDecoder().decode([String: String].self, from: Data(login.body.utf8)) == ["action": "login", "username": "a@example.com", "password": "synthetic-1"])

        StubServer.replies["GET auth/v1/user"] = (200, #"{"id":"user-a","identities":[{"provider":"google"}]}"#)
        #expect(try await !engine.loginInfo().hasPassword)
        // Someone who signed in with a code has an email identity and no password anyone knows.
        StubServer.replies["GET auth/v1/user"] = (200, #"{"id":"user-a","identities":[{"provider":"google"},{"provider":"email"}]}"#)
        #expect(try await !engine.loginInfo().hasPassword)
        StubServer.replies["GET auth/v1/user"] = (200, #"{"id":"user-a","identities":[{"provider":"google"}],"user_metadata":{"name":"Synthetic","has_password":true}}"#)
        #expect(try await engine.loginInfo().hasPassword)

        StubServer.replies["PUT auth/v1/user"] = (200, "{}")
        try await engine.setPassword("synthetic-2")
        let change = try #require(StubServer.seen.last)
        #expect(change.request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(try JSONDecoder().decode(SyncRow.self, from: Data(change.body.utf8))
                == ["password": "synthetic-2".json, "data": .object(["has_password": .bool(true)])])

        for (status, code, problem) in [(422, "weak_password", PasswordProblem.weak), (422, "same_password", .same),
                                        (400, "reauthentication_needed", .loginTooOld), (422, "email_provider_disabled", .switchedOff)] {
            StubServer.replies["PUT auth/v1/user"] = (status, #"{"error_code":"\#(code)"}"#)
            await #expect(throws: CloudError.password(problem)) { try await engine.setPassword("synthetic-2") }
        }
        StubServer.replies["PUT auth/v1/user"] = (422, "not json")
        await #expect(throws: CloudError.rejected(422)) { try await engine.setPassword("synthetic-2") }
        StubServer.replies["PUT auth/v1/user"] = (503, #"{"error_code":"weak_password"}"#)
        await #expect(throws: CloudError.offline) { try await engine.setPassword("synthetic-2") }
        #expect(engine.isLoggedIn)
    }
}

extension ProfileTests {
    @Test func usernameRequestsAndErrors() async throws {
        let container = try Store.container(inMemory: true)
        defer { StubServer.replies = [:]; StubServer.seen = []; withExtendedLifetime(container) {} }
        let repo = Repository(context: container.mainContext, defaults: UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!)
        let engine = SyncEngine(repository: repo, server: server, config: StubServer.config)

        for (code, problem) in [("username_taken", PasswordProblem.nameTaken), ("email_exists", .emailTaken), ("username_invalid", .nameInvalid), ("too_many_tries", .tooManyTries)] {
            StubServer.replies["POST functions/v1/username"] = (400, #"{"error_code":"\#(code)"}"#)
            await engine.signUp(username: "synthetic", password: "synthetic-1", email: " zz@example.com ")
            #expect(engine.status == .failed(problem.message) && !engine.isLoggedIn && repo.linkedUserID == nil)
        }
        #expect(try JSONDecoder().decode([String: String].self, from: Data(#require(StubServer.seen.last).body.utf8))
                == ["action": "signup", "username": "synthetic", "password": "synthetic-1", "email": "zz@example.com"])
        StubServer.replies["POST functions/v1/username"] = (200, #"{"free":true}"#)
        try await engine.checkIsFree(email: "zz@example.com")
        StubServer.replies["POST functions/v1/username"] = (200, #"{"free":false}"#)
        await #expect(throws: CloudError.password(.emailTaken)) { try await engine.checkIsFree(email: "zz@example.com") }
        StubServer.replies["POST functions/v1/username"] = (503, "{}")
        await engine.logIn(name: "synthetic", password: "synthetic-1")
        #expect(engine.status == .failed(CloudError.offline.message))

        StubServer.replies["POST functions/v1/username"] = (200, #"{"access_token":"tok","refresh_token":"ref","expires_in":3600,"user":{"id":"USER-A","email":"0000@username.trekk.invalid","user_metadata":{"typed_email":"zz@example.com"}}}"#)
        await engine.logIn(name: " synthetic ", password: "synthetic-1")
        // The made-up address never shows, and an empty one still means logged in. The typed one shows, but isn't proven.
        #expect(engine.isLoggedIn && engine.email == "" && engine.typedEmail == "zz@example.com" && engine.account == "zz@example.com" && repo.linkedUserID == "user-a")
        let login = try #require(StubServer.seen.last)
        #expect(try JSONDecoder().decode([String: String].self, from: Data(login.body.utf8)) == ["action": "login", "username": "synthetic", "password": "synthetic-1"])

        let client = CloudClient(session: CloudSession(accessToken: "tok", refreshToken: "ref", expiresAt: .distantFuture, userID: "user-a", email: ""), config: StubServer.config) { _ in }
        StubServer.replies["GET rest/v1/usernames"] = (200, "[]")
        #expect(try await client.username() == nil)
        StubServer.replies["GET rest/v1/usernames"] = (200, #"[{"username":"Synthetic"}]"#)
        #expect(try await client.username() == "Synthetic")
        StubServer.replies["POST rest/v1/usernames"] = (201, "")
        try await client.claim("synthetic.2")
        let claim = try #require(StubServer.seen.last)
        #expect(claim.request.url?.query() == "on_conflict=user_id")
        #expect(claim.request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(claim.request.value(forHTTPHeaderField: "Prefer")?.contains("merge-duplicates") == true)
        #expect(claim.body == #"{"username":"synthetic.2"}"#)
        StubServer.replies["POST rest/v1/usernames"] = (409, #"{"code":"23505"}"#)
        await #expect(throws: CloudError.password(.nameTaken)) { try await client.claim("synthetic.2") }
    }
}

extension ProfileTests {
    /// The account goes, the data on the phone doesn't: the sign-in page comes, and the next account is asked about it.
    @Test func deletingTheAccountClosesTrekkAndKeepsTheData() async throws {
        let container = try Store.container(inMemory: true)
        defer { StubServer.replies = [:]; StubServer.seen = []; withExtendedLifetime(container) {} }
        let repo = Repository(context: container.mainContext, defaults: UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!)
        let engine = SyncEngine(repository: repo, server: server, config: StubServer.config)
        func session(_ user: String) -> CloudSession { CloudSession(accessToken: "tok", refreshToken: "ref", expiresAt: .distantFuture, userID: user, email: "\(user)@example.com") }
        try await engine.accept(session("user-a"))
        try repo.createAccount(name: "Synthetic", provider: .cash)

        StubServer.replies["POST rest/v1/rpc/delete_my_account"] = (503, "{}")
        await engine.deleteAccount()
        #expect(engine.isLoggedIn && engine.person != .nobody)
        StubServer.replies["POST rest/v1/rpc/delete_my_account"] = (204, "")
        await engine.deleteAccount()
        #expect(!engine.isLoggedIn && engine.person == .nobody && engine.repository === repo)
        #expect(try repo.accounts().map(\.name) == ["Synthetic"])

        try await engine.accept(session("user-b"))
        #expect(engine.isLoggedIn && engine.offersGuestData && engine.repository !== repo)
        #expect(engine.addGuestData() == nil)
        #expect(try engine.repository.accounts().map(\.name) == ["Synthetic"])
    }
}

/// One username per login. Two people with their own data, and one list of names between them. All data is synthetic.
@MainActor @Suite("Username") struct UsernameTests {
    let clock = Clock()
    let names = FakeNames()

    private func person(_ user: String) -> FakeServer { FakeServer(names: names, user: user) }

    @Test func theRuleIsTheServersRule() {
        for good in ["abc", "Amir_99", "a.b", "...", "twenty_characters_ok"] { #expect(Username.problem(good) == nil, "\(good)") }
        for bad in ["", "ab", "has space", "a@b", "ámir", "zzz😀", "twenty_one_characters", "line\nbreak", "one-two"] {
            #expect(Username.problem(bad) != nil, "\(bad)")
        }
        #expect(Username.suggestion(email: "synthetic.name+shop@example.com") == "synthetic.name")
        #expect(Username.suggestion(email: "a-very-long-synthetic-address@example.com") == "averylongsyntheticad")
        #expect(Username.suggestion(email: "ab@example.com") == "" && Username.suggestion(email: "") == "" && Username.suggestion(email: nil) == "")
    }

    @Test func homeUsesTheUsernameFirst() {
        #expect(DisplayName.of(username: "synthetic_1", account: "Synthetic", email: "s@example.com") == "synthetic_1")
        #expect(DisplayName.of(username: " ", account: "Synthetic", email: "s@example.com") == "Synthetic")
        #expect(DisplayName.of(username: nil, account: nil, email: "synthetic.name99+x@example.com") == "Synthetic Name")
        #expect(DisplayName.of(username: nil, account: "", email: "") == nil)
    }

    @Test func nobodyGetsATakenName() async throws {
        let a = try Phone(person("user-a"), clock: clock), b = try Phone(person("user-b"), clock: clock)
        try await a.logIn(); try await b.logIn("user-b", email: "b@example.com")
        #expect(await a.engine.saveUsername(" Synthetic ") == nil)
        #expect(a.repo.username == "Synthetic")
        #expect(await b.engine.saveUsername("sYNTHETIC") == PasswordProblem.nameTaken.message)
        #expect(b.repo.username == nil)
        #expect(await b.engine.saveUsername("no way") != nil)
        #expect(await b.engine.saveUsername("other") == nil)
        #expect(await a.engine.saveUsername("synthetic.2") == nil)  // the old one is free again
        #expect(await b.engine.saveUsername("synthetic") == nil)
        #expect(a.repo.username == "synthetic.2" && b.repo.username == "synthetic")
    }

    @Test func aNameTypedBeforeLoggingInIsReservedOrAskedAgain() async throws {
        let a = try Phone(person("user-a"), clock: clock), b = try Phone(person("user-b"), clock: clock)
        #expect(await a.engine.saveUsername("synthetic") == nil)
        #expect(await b.engine.saveUsername("Synthetic") == nil)  // two phones without a login know nothing of each other
        try await a.logIn()
        #expect(names.taken["synthetic"] == "user-a" && !a.engine.needsUsername)
        try await b.logIn("user-b", email: "b@example.com")
        #expect(b.engine.needsUsername && b.engine.takenUsername == "Synthetic" && b.engine.person == .withoutUsername)
        #expect(b.repo.username == nil && names.taken["synthetic"] == "user-a")
        #expect(await b.engine.saveUsername("synthetic2") == nil)
        #expect(!b.engine.needsUsername && b.engine.takenUsername == nil && b.engine.person == .signedIn)
    }

    @Test func theReservedNameWinsAndReachesEveryPhone() async throws {
        let server = person("user-a")
        names.taken["chosen"] = "user-a"; names.shown["user-a"] = "Chosen"  // signed up with it
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        #expect(await a.engine.saveUsername("typed_before") == nil)
        try await a.logIn("user-a", email: "")
        #expect(a.repo.username == "Chosen" && !a.engine.needsUsername && a.engine.isLoggedIn)
        #expect(a.engine.account == "Signed in with your username")
        try await b.logIn("user-a", email: "")
        #expect(await b.engine.saveUsername("renamed") == nil)
        await b.engine.sync(); await a.engine.sync()
        #expect(a.repo.username == "renamed" && names.taken == ["renamed": "user-a"])
    }

    @Test func asksOnceAfterALoginWithoutAName() async throws {
        let a = try Phone(person("user-a"), clock: clock)
        try a.repo.setUsername("Older free name")  // from before the rule: stays until another one is chosen
        try await a.logIn()
        #expect(a.engine.needsUsername && a.engine.takenUsername == nil && a.repo.username == "Older free name")
        #expect(SyncEngine(repository: a.repo, server: person("user-a")).person == .withoutUsername)  // closing Trekk doesn't skip it
        a.engine.skipUsername()
        let again = SyncEngine(repository: a.repo, server: person("user-a"))  // Trekk opened again
        await again.sync()
        #expect(again.person == .signedIn)
    }

    @Test func offlineNothingChanges() async throws {
        let server = person("user-a")
        let a = try Phone(server, clock: clock)
        try await a.logIn()
        #expect(await a.engine.saveUsername("synthetic") == nil)
        server.offline = true
        #expect(await a.engine.saveUsername("another") != nil)
        #expect(a.repo.username == "synthetic" && names.shown["user-a"] == "synthetic")
    }
}
