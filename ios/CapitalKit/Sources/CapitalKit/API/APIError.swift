import Foundation

/// An error answer from the server: `{"error":{"code","field"?,"reason"?}}`.
public struct ServerError: Error, Sendable, Equatable {
  public var status: Int
  public var code: String
  public var field: String?
  /// Stable conflict reason, e.g. `rate_locked_by_history`.
  public var reason: String?
  /// Seconds from `Retry-After` (login rate limiting).
  public var retryAfter: Int?

  public init(status: Int, code: String, field: String? = nil, reason: String? = nil, retryAfter: Int? = nil) {
    self.status = status
    self.code = code
    self.field = field
    self.reason = reason
    self.retryAfter = retryAfter
  }

  /// The session is missing or expired: show the sign-in screen.
  public var isUnauthorized: Bool { status == 401 && code == "unauthorized" }
  /// The password was right and an authenticator code is needed (or was wrong).
  public var needsTwoFactorCode: Bool { code == "two_factor_required" || code == "invalid_two_factor_code" }
}

public enum APIError: Error, Sendable, Equatable {
  case server(ServerError)
  /// The request did not reach the server or got no answer.
  case transport(String)
  /// The server answered with something that is not the documented JSON.
  case invalidResponse(status: Int)
  case decoding(String)
  /// Changes are not allowed while a backup is viewed read-only.
  case readOnlySnapshot

  public var serverError: ServerError? {
    if case .server(let error) = self { return error }
    return nil
  }
}

struct ErrorEnvelope: Decodable {
  struct Body: Decodable {
    var code: String
    var field: String?
    var reason: String?
  }
  var error: Body
}
