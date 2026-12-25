//  LiveBackendTests.swift — the real sign-in code against a stand-in server: a bad connection must
//  never replace the account, and the home must follow the user into their Apple account.

import XCTest
@testable import Virtuve

final class LiveBackendTests: XCTestCase {
    private let anna = "11111111-1111-4111-8111-111111111111"
    private let apple = "22222222-2222-4222-8222-222222222222"
    private let stranger = "33333333-3333-4333-8333-333333333333"
    private let mergeKey = "virtuve.pendingMerge"

    override func setUp() { StandIn.reset(); UserDefaults.standard.removeObject(forKey: mergeKey) }
    override func tearDown() { StandIn.reset(); UserDefaults.standard.removeObject(forKey: mergeKey) }

    private func backend() -> LiveBackend {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [StandIn.self]
        return LiveBackend(testing: URLSession(configuration: c))
    }

    private func session(_ user: String, anonymous: Bool = true, expired: Bool = false) -> StandIn.Answer {
        let now = Date().timeIntervalSince1970
        return .json(200, """
        {"access_token":"a-\(user)","token_type":"bearer","expires_in":3600,"expires_at":\(Int(expired ? now - 600 : now + 3600)),
         "refresh_token":"r-\(user)","user":{"id":"\(user)","aud":"authenticated","role":"authenticated","app_metadata":{},"user_metadata":{},
         "created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z","is_anonymous":\(anonymous)}}
        """)
    }

    /// A phone whose stored sign-in ran out overnight.
    private func phoneWithExpiredSignIn() async throws -> LiveBackend {
        let b = backend()
        StandIn.answers["/auth/v1/signup"] = session(anna, expired: true)
        let first = try await b.bootstrapSession()
        XCTAssertEqual(first.userID, anna)
        StandIn.answers["/auth/v1/signup"] = session(stranger)   // what a replaced account would become
        return b
    }

    func testBadConnectionAtStartKeepsTheAccount() async throws {
        let troubles: [(String, StandIn.Answer)] = [
            ("no internet", .fail(.notConnectedToInternet)), ("timeout", .fail(.timedOut)),
            ("server down", .json(503, #"{"message":"upstream"}"#)), ("too many requests", .json(429, #"{"message":"slow down"}"#)),
            ("hotel Wi-Fi page", .json(403, "<html>Log in to Wi-Fi</html>")), ("Wi-Fi page as 200", .json(200, "<html>Welcome</html>")),
            ("gateway", .json(401, #"{"message":"Invalid API key"}"#)),
        ]
        for (name, trouble) in troubles {
            let b = try await phoneWithExpiredSignIn()
            StandIn.answers["/auth/v1/token"] = trouble
            do {
                let s = try await b.bootstrapSession()
                XCTFail("\(name): started as \(s.userID)")
            } catch BackendError.offline {} catch { XCTFail("\(name): \(error)") }
            StandIn.answers["/auth/v1/token"] = session(anna)
            let later = try await b.bootstrapSession()
            XCTAssertEqual(later.userID, anna, name)
        }
    }

    func testRefusedSignInStartsFresh() async throws {
        let b = try await phoneWithExpiredSignIn()
        StandIn.answers["/auth/v1/token"] = .json(400, #"{"code":"refresh_token_not_found","message":"Invalid Refresh Token: Refresh Token Not Found"}"#)
        let s = try await b.bootstrapSession()
        XCTAssertEqual(s.userID, stranger)
    }

    func testHomeFollowsIntoTheAppleAccount() async throws {
        let b = backend()
        StandIn.answers["/auth/v1/signup"] = session(anna)
        _ = try await b.bootstrapSession()

        // The connection drops right after Apple answered.
        StandIn.answers["/auth/v1/token"] = session(apple, anonymous: false)
        StandIn.answers["/rest/v1/rpc/claim_merge"] = .fail(.networkConnectionLost)
        StandIn.answers["/rest/v1/rpc/get_my_households"] = .json(200, "[]")
        let s = try await b.signInWithApple(idToken: "x.y.z", nonce: nil)
        XCTAssertEqual(s.userID, apple)
        do {
            _ = try await b.getMyHouseholds()
            XCTFail("an empty list here makes the app offer a new home")
        } catch BackendError.offline {}

        // Back online: the next look at the homes moves the old one over first.
        StandIn.answers["/rest/v1/rpc/claim_merge"] = .json(204, "")
        StandIn.answers["/rest/v1/rpc/get_my_households"] = .json(200, #"[{"id":"h1","name":"Bērziņi","invite_code":"ABC234","members":[]}]"#)
        let homes = try await b.getMyHouseholds()
        XCTAssertEqual(homes.map(\.id), ["h1"])
        XCTAssertTrue(StandIn.bodies["/rest/v1/rpc/claim_merge"]?.contains(anna) == true)
        XCTAssertNil(UserDefaults.standard.string(forKey: mergeKey))
        // Done once, not on every later look.
        StandIn.bodies = [:]
        _ = try await b.getMyHouseholds()
        XCTAssertNil(StandIn.bodies["/rest/v1/rpc/claim_merge"])
    }
}

/// Answers every request itself; nothing reaches the network.
private final class StandIn: URLProtocol {
    enum Answer { case json(Int, String), fail(URLError.Code) }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _answers: [String: Answer] = [:]
    nonisolated(unsafe) private static var _bodies: [String: String] = [:]
    static var answers: [String: Answer] {
        get { lock.withLock { _answers } }
        set { lock.withLock { _answers = newValue } }
    }
    static var bodies: [String: String] {
        get { lock.withLock { _bodies } }
        set { lock.withLock { _bodies = newValue } }
    }
    static func reset() { answers = [:]; bodies = [:] }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let path = request.url!.path
        var body = request.httpBody ?? Data()
        if let s = request.httpBodyStream {
            s.open()
            var buf = [UInt8](repeating: 0, count: 4096)
            while case let n = s.read(&buf, maxLength: buf.count), n > 0 { body.append(buf, count: n) }
            s.close()
        }
        Self.bodies[path] = String(decoding: body, as: UTF8.self)
        switch Self.answers[path] ?? .json(404, #"{"message":"no stand-in for \#(path)"}"#) {
        case .fail(let code): client?.urlProtocol(self, didFailWithError: URLError(code))
        case .json(let status, let text):
            let r = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                    headerFields: ["Content-Type": "application/json", "X-Supabase-Api-Version": "2024-01-01"])!
            client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(text.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
