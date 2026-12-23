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
        try b.repo.setUsername("Newer")
        try await a.logIn()
        #expect(server.live(.profiles).count == 1)
        try await b.logIn()
        await a.engine.sync()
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
        await a.engine.confirmSwitch()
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
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 300), format: format).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 900, height: 300))
            UIColor.blue.setFill(); context.fill(CGRect(x: 300, y: 0, width: 300, height: 300))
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

        let result = try #require(ProfilePicture.jpeg(original as Data))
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
        #expect(ProfilePicture.jpeg(Data("not a picture".utf8)) == nil)
    }

    @Test func passwordRules() {
        #expect(PasswordRules.problem("abcdefg", repeated: "abcdefg") != nil)
        #expect(PasswordRules.problem("abcdefgh", repeated: "abcdefgh") == nil)
        #expect(PasswordRules.problem("abcdefgh", repeated: "abcdefgH") != nil)
        #expect(PasswordRules.problem(String(repeating: "a", count: 72), repeated: String(repeating: "a", count: 72)) == nil)
        #expect(PasswordRules.problem(String(repeating: "é", count: 37), repeated: String(repeating: "é", count: 37)) != nil)
    }

    @Test func passwordRequestsAndErrors() async throws {
        let container = try Store.container(inMemory: true)
        defer { StubServer.replies = [:]; StubServer.seen = []; withExtendedLifetime(container) {} }
        let repo = Repository(context: container.mainContext, defaults: UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!)
        let engine = SyncEngine(repository: repo, server: server, config: StubServer.config)

        StubServer.replies["GET auth/v1/settings"] = (200, #"{"external":{"google":true,"email":false}}"#)
        await engine.checkPasswordLogin()
        #expect(engine.passwordLoginIsOn == false)
        StubServer.replies["GET auth/v1/settings"] = (200, #"{"external":{"google":true,"email":true}}"#)
        await engine.checkPasswordLogin()
        #expect(engine.passwordLoginIsOn == true)

        StubServer.replies["POST auth/v1/token"] = (400, #"{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}"#)
        await engine.logIn(email: "a@example.com", password: "synthetic-1")
        #expect(engine.status == .failed("Wrong email or password. No password yet? Use Google."))
        #expect(!engine.isLoggedIn && repo.linkedUserID == nil)

        StubServer.replies["POST auth/v1/token"] = (200, #"{"access_token":"tok","refresh_token":"ref","expires_in":3600,"user":{"id":"USER-A","email":"a@example.com"}}"#)
        await engine.logIn(email: " a@example.com ", password: "synthetic-1")
        #expect(engine.isLoggedIn && engine.status == .idle && repo.linkedUserID == "user-a")
        let login = try #require(StubServer.seen.last)
        #expect(login.request.url?.query() == "grant_type=password")
        #expect(try JSONDecoder().decode([String: String].self, from: Data(login.body.utf8)) == ["email": "a@example.com", "password": "synthetic-1"])

        StubServer.replies["GET auth/v1/user"] = (200, #"{"id":"user-a","identities":[{"provider":"google"}]}"#)
        #expect(try await !engine.hasPassword())
        StubServer.replies["GET auth/v1/user"] = (200, #"{"id":"user-a","identities":[{"provider":"google"},{"provider":"email"}]}"#)
        #expect(try await engine.hasPassword())
        StubServer.replies["GET auth/v1/user"] = (200, #"{"id":"user-a","identities":[{"provider":"google"}],"user_metadata":{"name":"Synthetic","has_password":true}}"#)
        #expect(try await engine.hasPassword())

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
