import Foundation
import Synchronization
import Testing

@testable import CapitalKit

/// Answers requests in-process and records what the client sent.
final class MockProtocol: URLProtocol, @unchecked Sendable {
  struct Reply: Sendable {
    var status: Int
    var headers: [String: String] = [:]
    var body: String = ""
    /// Simulates a request that never reaches the server.
    var offline = false
  }

  static let handler = Mutex<(@Sendable (URLRequest) -> Reply)?>(nil)
  static let requests = Mutex<[URLRequest]>([])

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    var recorded = request
    if let stream = request.httpBodyStream {
      stream.open()
      var data = Data()
      var buffer = [UInt8](repeating: 0, count: 4096)
      while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        data.append(buffer, count: count)
      }
      stream.close()
      recorded.httpBody = data
    }
    MockProtocol.requests.withLock { $0.append(recorded) }
    let reply = MockProtocol.handler.withLock { $0 }?(recorded) ?? Reply(status: 500)
    if reply.offline {
      client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
      return
    }
    let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite(.serialized) struct APIClientTests {
  let origin = URL(string: "https://fin.example.test")!

  func client(cookies: CookieJar = CookieJar(), cache: ResponseCache? = nil, _ handler: @escaping @Sendable (URLRequest) -> MockProtocol.Reply) -> APIClient {
    MockProtocol.handler.withLock { $0 = handler }
    MockProtocol.requests.withLock { $0 = [] }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockProtocol.self]
    return APIClient(origin: origin, cookies: cookies, cache: cache, configuration: configuration)
  }

  var sent: [URLRequest] { MockProtocol.requests.withLock { $0 } }

  func json(_ request: URLRequest) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as! [String: Any]
  }

  @Test func readsAreGETsWithoutTheMutationHeader() async throws {
    let api = client { _ in .init(status: 200, body: #"{"app":"capital-tracker","version":"1.5.0","commit":"abc","label":"DEV"}"#) }
    let meta = try await api.meta()
    #expect(meta.label == "DEV")
    let request = try #require(sent.first)
    #expect(request.httpMethod == "GET")
    #expect(request.url?.absoluteString == "https://fin.example.test/api/meta")
    #expect(request.value(forHTTPHeaderField: "X-Capital-Tracker") == nil)
    #expect(request.value(forHTTPHeaderField: "Origin") == nil)
  }

  @Test func loginSendsOnlyKnownFieldsAndTheMutationHeader() async throws {
    let api = client { _ in
      .init(status: 204, headers: ["Set-Cookie": "capital_tracker_session=abc123; Path=/; Max-Age=15552000; HttpOnly; Secure; SameSite=Strict"])
    }
    try await api.login(LoginRequest(username: "me", password: "secret"))
    let request = try #require(sent.first)
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "X-Capital-Tracker") == "1")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try json(request)
    #expect(Set(body.keys) == ["username", "password", "remember", "trust_device"])
    #expect(body["trust_device"] as? Bool == true)
    #expect(api.cookies.hasSession)
  }

  @Test func refreshedCookiesAreKeptAndSent() async throws {
    let saved = Mutex<[StoredCookie]>([])
    let jar = CookieJar(cookies: [StoredCookie(name: CookieJar.sessionCookie, value: "old", expires: nil)]) { cookies in
      saved.withLock { $0 = cookies }
    }
    let api = client(cookies: jar) { _ in
      .init(status: 200, headers: ["Set-Cookie": "capital_tracker_session=new; Path=/; Max-Age=600"], body: "[]")
    }
    let _: [MonthRecord] = try await api.months()
    #expect(sent.first?.value(forHTTPHeaderField: "Cookie") == "capital_tracker_session=old")
    #expect(jar.header() == "capital_tracker_session=new")
    #expect(saved.withLock { $0.map(\.value) } == ["new"])
  }

  @Test func deletedCookiesAreRemoved() async throws {
    let jar = CookieJar(cookies: [
      StoredCookie(name: CookieJar.sessionCookie, value: "s", expires: nil),
      StoredCookie(name: CookieJar.trustedDeviceCookie, value: "t", expires: nil),
    ])
    let api = client(cookies: jar) { _ in
      .init(status: 204, headers: ["Set-Cookie": "capital_tracker_session=; Path=/; Max-Age=0"])
    }
    try await api.logout()
    #expect(jar.header() == "capital_tracker_trusted_device=t")
  }

  @Test func twoFactorAndRateLimitErrorsAreReported() async throws {
    let api = client { _ in .init(status: 401, body: #"{"error":{"code":"two_factor_required","field":"code"}}"#) }
    await #expect {
      try await api.login(LoginRequest(username: "me", password: "secret"))
    } throws: { error in
      (error as? APIError)?.serverError?.needsTwoFactorCode == true
    }

    let limited = client { _ in .init(status: 429, headers: ["Retry-After": "60"], body: #"{"error":{"code":"login_rate_limited"}}"#) }
    do {
      try await limited.login(LoginRequest(username: "me", password: "secret", code: "123456"))
      Issue.record("expected an error")
    } catch {
      #expect(error.serverError == ServerError(status: 429, code: "login_rate_limited", retryAfter: 60))
    }
    #expect(try json(#require(sent.first))["code"] as? String == "123456")
  }

  @Test func conflictReasonsAndExpiredSessionsAreRecognised() async throws {
    let api = client { request in
      request.url?.path == "/api/accounts"
        ? .init(status: 401, body: #"{"error":{"code":"unauthorized"}}"#)
        : .init(status: 409, body: #"{"error":{"code":"conflict","reason":"rate_locked_by_history"}}"#)
    }
    do {
      _ = try await api.saveMonth(YearMonth("2026-09")!, MonthUpdate(balances: [], rates: [Rate(currency: "USD", rate: "1.1")]))
      Issue.record("expected an error")
    } catch {
      #expect(error.serverError?.reason == "rate_locked_by_history")
    }
    let body = try json(#require(sent.first))
    #expect(Set(body.keys) == ["balances", "rates"])
    do {
      _ = try await api.accounts()
      Issue.record("expected an error")
    } catch {
      #expect(error.serverError?.isUnauthorized == true)
    }
  }

  @Test func nonJSONErrorsAndTransportFailures() async throws {
    let api = client { _ in .init(status: 502, body: "<html>Bad gateway</html>") }
    do {
      _ = try await api.meta()
      Issue.record("expected an error")
    } catch {
      #expect(error == .invalidResponse(status: 502))
    }
  }

  @Test func snapshotReadsAreTaggedAndChangesRefused() async throws {
    let api = client { _ in .init(status: 200, body: "[]") }
    await api.setSnapshot("20260101T000000.000000000Z-manual.db")
    _ = try await api.months()
    #expect(sent.first?.value(forHTTPHeaderField: "X-Capital-Tracker-Snapshot") == "20260101T000000.000000000Z-manual.db")
    do {
      try await api.logout()
      Issue.record("expected an error")
    } catch {
      #expect(error == .readOnlySnapshot)
    }
    #expect(sent.count == 1)
  }

  @Test func monthQueryIsExplicit() async throws {
    let api = client { _ in .init(status: 500) }
    _ = try? await api.dashboard(month: YearMonth("2026-09")!, columns: 12)
    let url = try #require(sent.first?.url)
    #expect(url.path == "/api/dashboard")
    #expect(url.query == "month=2026-09&columns=12")
  }

  @Test func successfulReadsAreCachedPerSnapshot() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = ResponseCache(directory: directory)
    let api = client(cache: cache) { _ in .init(status: 200, body: #"{"enabled":true,"authenticated":true}"#) }
    _ = try await api.authStatus()
    let hit = await api.cached("/api/auth/status", as: AuthStatus.self)
    #expect(hit?.value.enabled == true && hit?.value.authenticated == true)
    await api.setSnapshot("backup")
    #expect(await api.cached("/api/auth/status", as: AuthStatus.self) == nil)
    await cache.removeAll()
    await api.setSnapshot(nil)
    #expect(await api.cached("/api/auth/status", as: AuthStatus.self) == nil)
  }

  @Test func originsAreNormalised() {
    #expect(APIClient.normalizedOrigin("fin.example.test/")?.absoluteString == "https://fin.example.test")
    #expect(APIClient.normalizedOrigin(" HTTPS://Fin.Example.Test ")?.absoluteString == "https://fin.example.test")
    #expect(APIClient.normalizedOrigin("http://127.0.0.1:8765")?.absoluteString == "http://127.0.0.1:8765")
    #expect(APIClient.normalizedOrigin("http://fin.example.test") == nil)
    #expect(APIClient.normalizedOrigin("https://fin.example.test/app") == nil)
    #expect(APIClient.normalizedOrigin("") == nil)
  }

  @Test func offlineReadsFallBackToTheCacheAndWritesDoNot() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ct-cache-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let online = Mutex(true)
    let api = client(cache: ResponseCache(directory: directory)) { request in
      online.withLock { $0 } ? .init(status: 200, body: "[]") : .init(status: 0, offline: true)
    }
    let seen = Mutex<[Date?]>([])
    await api.setConnectivityHandler { date in seen.withLock { $0.append(date) } }

    let _: [MonthRecord] = try await api.months()
    online.withLock { $0 = false }
    let cached: [MonthRecord] = try await api.months()
    #expect(cached.isEmpty)
    #expect(seen.withLock { $0.count } == 2)
    #expect(seen.withLock { $0.first! } == nil)
    #expect(seen.withLock { $0.last! } != nil)

    await #expect(throws: APIError.self) { try await api.createGroup(name: "x") }
    // Nothing cached for this path: the transport error comes through.
    await #expect(throws: APIError.self) { _ = try await api.accounts() }

    await api.clearCache()
    await #expect(throws: APIError.self) { let _: [MonthRecord] = try await api.months() }
  }
}
