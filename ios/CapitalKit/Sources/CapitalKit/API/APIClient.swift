import Foundation

/// HTTP client for the Capital Tracker server API (docs/API.md).
///
/// Every non-GET request carries `X-Capital-Tracker: 1`. Bodies are encoded
/// with only the fields the server knows, because it rejects unknown ones.
public actor APIClient {
  public enum Method: String, Sendable { case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE" }

  /// `https://host` without a trailing slash; the `Host` header must match the
  /// server's public origin exactly.
  public nonisolated let origin: URL
  public nonisolated let cookies: CookieJar
  private let session: URLSession
  private let cache: ResponseCache?
  /// A backup id: reads come from that backup and every change is refused.
  public private(set) var snapshotID: String?
  /// Told when a GET is answered from the cache because the server is out of
  /// reach (with the cached time), and with `nil` once it answers again.
  private var onConnectivity: (@Sendable (Date?) -> Void)?

  public static let csrfHeader = "X-Capital-Tracker"
  public static let snapshotHeader = "X-Capital-Tracker-Snapshot"

  /// - Parameter configuration: tests pass one with mock protocol classes.
  public init(
    origin: URL, cookies: CookieJar = CookieJar(), cache: ResponseCache? = nil,
    configuration: URLSessionConfiguration = .ephemeral
  ) {
    self.origin = origin
    self.cookies = cookies
    self.cache = cache
    let config = configuration
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.httpCookieAcceptPolicy = .never
    config.urlCache = nil
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.timeoutIntervalForRequest = 30
    session = URLSession(configuration: config)
  }

  /// Normalizes user input such as `fin.example.net/` into `https://fin.example.net`.
  public static func normalizedOrigin(_ text: String) -> URL? {
    var value = text.trimmingWhitespace()
    if !value.contains("://") { value = "https://" + value }
    while value.hasSuffix("/") { value.removeLast() }
    guard let components = URLComponents(string: value), let scheme = components.scheme?.lowercased(),
      let host = components.host, !host.isEmpty, components.path.isEmpty, components.query == nil,
      components.user == nil, scheme == "https" || (scheme == "http" && isLoopback(host))
    else { return nil }
    var clean = URLComponents()
    clean.scheme = scheme
    clean.host = host.lowercased()
    clean.port = components.port
    return clean.url
  }

  static func isLoopback(_ host: String) -> Bool { ["127.0.0.1", "localhost", "::1"].contains(host.lowercased()) }

  public func setSnapshot(_ id: String?) { snapshotID = id }

  public func setConnectivityHandler(_ handler: (@Sendable (Date?) -> Void)?) { onConnectivity = handler }

  /// Forgets every cached answer (sign-out, another server).
  public func clearCache() async { await cache?.removeAll() }

  // MARK: Requests

  public func get<Response: Decodable>(
    _ path: String, query: [URLQueryItem] = [], as type: Response.Type = Response.self
  ) async throws(APIError) -> Response {
    let data = try await perform(.get, path, query: query, body: nil, headers: [:])
    return try decode(Response.self, from: data)
  }

  /// The last cached answer for a GET, with the time it was received.
  public func cached<Response: Decodable>(
    _ path: String, query: [URLQueryItem] = [], as type: Response.Type = Response.self
  ) async -> (value: Response, received: Date)? {
    guard let cache, let entry = await cache.load(key: cacheKey(path, query)) else { return nil }
    guard let value = try? decode(Response.self, from: entry.data) else { return nil }
    return (value, entry.received)
  }

  public func send<Response: Decodable>(
    _ method: Method, _ path: String, body: (some Encodable & Sendable)? = Optional<Empty>.none,
    headers: [String: String] = [:], as type: Response.Type = Response.self
  ) async throws(APIError) -> Response {
    let data = try await perform(method, path, query: [], body: try encodeBody(body), headers: headers)
    return try decode(Response.self, from: data)
  }

  /// For `204 No Content` and answers whose body the caller does not need.
  public func send(
    _ method: Method, _ path: String, body: (some Encodable & Sendable)? = Optional<Empty>.none,
    headers: [String: String] = [:]
  ) async throws(APIError) {
    _ = try await perform(method, path, query: [], body: try encodeBody(body), headers: headers)
  }

  /// Raw bytes of a GET, e.g. the JSON export.
  public func data(_ path: String, query: [URLQueryItem] = []) async throws(APIError) -> Data {
    try await perform(.get, path, query: query, body: nil, headers: [:])
  }

  /// POST of pre-encoded JSON, e.g. a whole import document.
  public func sendRaw(_ method: Method, _ path: String, json: Data, headers: [String: String] = [:]) async throws(APIError) {
    _ = try await perform(method, path, query: [], body: json, headers: headers)
  }

  // MARK: Internals

  public struct Empty: Codable, Sendable {}

  public static let encoder: JSONEncoder = {
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    return encoder
  }()

  public static let decoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
  }()

  private func encodeBody(_ body: (some Encodable)?) throws(APIError) -> Data? {
    guard let body else { return nil }
    do { return try APIClient.encoder.encode(body) } catch { throw .decoding("Cannot encode request: \(error)") }
  }

  private nonisolated func decode<Response: Decodable>(_ type: Response.Type, from data: Data) throws(APIError) -> Response {
    if Response.self == Empty.self { return Empty() as! Response }
    do { return try APIClient.decoder.decode(Response.self, from: data) } catch {
      throw .decoding(String(describing: error))
    }
  }

  private func cacheKey(_ path: String, _ query: [URLQueryItem]) -> String {
    var key = path
    if !query.isEmpty { key += "?" + query.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&") }
    if let snapshotID { key += "#snapshot=" + snapshotID }
    return origin.absoluteString + key
  }

  func request(_ method: Method, _ path: String, query: [URLQueryItem], body: Data?, headers: [String: String]) -> URLRequest {
    var components = URLComponents(url: origin, resolvingAgainstBaseURL: false)!
    components.path = path
    components.queryItems = query.isEmpty ? nil : query
    var request = URLRequest(url: components.url!)
    request.httpMethod = method.rawValue
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if method != .get { request.setValue("1", forHTTPHeaderField: APIClient.csrfHeader) }
    if let snapshotID, method == .get { request.setValue(snapshotID, forHTTPHeaderField: APIClient.snapshotHeader) }
    if let body {
      request.httpBody = body
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    if let cookie = cookies.header() { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    return request
  }

  private func perform(
    _ method: Method, _ path: String, query: [URLQueryItem], body: Data?, headers: [String: String]
  ) async throws(APIError) -> Data {
    if snapshotID != nil, method != .get { throw .readOnlySnapshot }
    let request = request(method, path, query: query, body: body, headers: headers)
    let data: Data
    let response: URLResponse
    do { (data, response) = try await session.data(for: request) } catch {
      // Offline: reads fall back to the last answer; changes never do.
      if method == .get, !(error is CancellationError), (error as? URLError)?.code != .cancelled, let cache,
        let entry = await cache.load(key: cacheKey(path, query))
      {
        onConnectivity?(entry.received)
        return entry.data
      }
      throw .transport((error as? URLError)?.localizedDescription ?? String(describing: error))
    }
    onConnectivity?(nil)
    guard let http = response as? HTTPURLResponse else { throw .invalidResponse(status: 0) }
    cookies.update(from: http, url: request.url!)
    guard (200..<300).contains(http.statusCode) else {
      guard let envelope = try? APIClient.decoder.decode(ErrorEnvelope.self, from: data) else {
        throw .invalidResponse(status: http.statusCode)
      }
      throw .server(
        ServerError(
          status: http.statusCode, code: envelope.error.code, field: envelope.error.field,
          reason: envelope.error.reason, retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) }))
    }
    if method == .get, let cache { await cache.store(data, key: cacheKey(path, query)) }
    return data
  }
}
