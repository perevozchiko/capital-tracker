import CapitalKit
import Foundation

/// User-facing texts for server errors, taken from web/js/i18n/en.js.
enum Messages {
  static func text(for error: APIError) -> String {
    switch error {
    case .transport:
      String(localized: "Unable to connect. Check your connection and try again.")
    case .readOnlySnapshot:
      String(localized: "This archive is read only. Return to current data to make changes.")
    case .invalidResponse, .decoding:
      String(localized: "This address does not answer like a Capital Tracker server.")
    case .server(let server):
      text(for: server)
    }
  }

  /// For errors that lost their type, e.g. across `async let` or a `Task`.
  static func text(for error: any Error) -> String {
    text(for: (error as? APIError) ?? .transport(String(describing: error)))
  }

  static func text(for server: ServerError) -> String {
    if let reason = server.reason, let text = reasons[reason] { return text }
    return codes[server.code] ?? String(localized: "Something went wrong.")
  }

  private static let codes: [String: String] = [
    "unauthorized": String(localized: "Your session expired. Please sign in again."),
    "invalid_credentials": String(localized: "Incorrect username or password."),
    "login_rate_limited": String(localized: "Too many sign-in attempts. Try again in a minute."),
    "invalid_two_factor_code": String(
      localized: "Invalid or already used code. Try the next code from your authenticator app."),
    "validation_error": String(localized: "Check the highlighted input."),
    "invalid_json": String(localized: "Invalid request."),
    "conflict": String(localized: "This operation conflicts with existing recorded data."),
    "not_found": String(localized: "Item not found."),
    "internal_error": String(localized: "Database or server error."),
    "invalid_origin": String(localized: "Invalid request origin."),
    "csrf_header_required": String(localized: "Invalid request header."),
    "invalid_host": String(
      localized: "The server does not accept this address. Use exactly the address configured as its public origin."),
    "cross_site_request": String(localized: "Cross-site requests are blocked."),
    "method_not_allowed": String(localized: "This action is not allowed."),
    "backup_read_only": String(localized: "This archive is read only. Return to current data to make changes."),
  ]

  /// Conflict reasons (`reason_*`); later stages add the editing ones.
  private static let reasons: [String: String] = [:]
}
