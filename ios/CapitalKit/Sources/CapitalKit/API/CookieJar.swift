import Foundation
import Synchronization

/// A cookie as persisted by the app (the Keychain on iOS).
public struct StoredCookie: Codable, Sendable, Equatable {
  public var name: String
  public var value: String
  public var expires: Date?

  public init(name: String, value: String, expires: Date?) {
    self.name = name
    self.value = value
    self.expires = expires
  }
}

/// Holds the server's cookies for one origin.
///
/// URLSession's own cookie storage is turned off: the server refreshes the
/// session cookie on every authenticated response, and the app keeps the
/// latest values in the Keychain through `onChange`.
public final class CookieJar: Sendable {
  public static let sessionCookie = "capital_tracker_session"
  public static let trustedDeviceCookie = "capital_tracker_trusted_device"

  private let state: Mutex<[String: StoredCookie]>
  private let onChange: @Sendable ([StoredCookie]) -> Void

  public init(cookies: [StoredCookie] = [], onChange: @escaping @Sendable ([StoredCookie]) -> Void = { _ in }) {
    state = Mutex(Dictionary(cookies.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last }))
    self.onChange = onChange
  }

  public var cookies: [StoredCookie] {
    state.withLock { $0.values.sorted { $0.name < $1.name } }
  }

  public var hasSession: Bool { header(now: Date())?.contains(CookieJar.sessionCookie + "=") ?? false }

  /// The `Cookie` request header, without expired cookies.
  public func header(now: Date = Date()) -> String? {
    let live = cookies.filter { ($0.expires ?? .distantFuture) > now }
    return live.isEmpty ? nil : live.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
  }

  /// Applies `Set-Cookie` headers. Expired or deleted cookies are removed.
  public func update(from response: HTTPURLResponse, url: URL, now: Date = Date()) {
    let fields = response.allHeaderFields.reduce(into: [String: String]()) { result, pair in
      if let key = pair.key as? String, let value = pair.value as? String { result[key] = value }
    }
    let received = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
    guard !received.isEmpty else { return }
    let snapshot = state.withLock { current -> [StoredCookie] in
      for cookie in received {
        if cookie.value.isEmpty || (cookie.expiresDate.map { $0 <= now } ?? false) {
          current[cookie.name] = nil
        } else {
          current[cookie.name] = StoredCookie(name: cookie.name, value: cookie.value, expires: cookie.expiresDate)
        }
      }
      return current.values.sorted { $0.name < $1.name }
    }
    onChange(snapshot)
  }

  /// Forgets the session but keeps device trust, like signing out in the browser.
  public func removeSession() {
    let snapshot = state.withLock { current -> [StoredCookie] in
      current[CookieJar.sessionCookie] = nil
      return current.values.sorted { $0.name < $1.name }
    }
    onChange(snapshot)
  }

  public func removeAll() {
    state.withLock { $0.removeAll() }
    onChange([])
  }
}
