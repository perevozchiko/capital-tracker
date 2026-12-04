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

  /// The same order as web/js/api.js: conflict reason, invalid field, code.
  static func text(for server: ServerError) -> String {
    if let reason = server.reason, let text = catalog["reason_" + reason] { return text }
    if let field = server.field, let text = catalog["field_" + field] { return text }
    return codes[server.code] ?? catalog[server.code] ?? String(localized: "Something went wrong.")
  }

  /// Codes without an underscore-free key in en.js, and texts that differ on iOS.
  private static let codes: [String: String] = [
    "unauthorized": String(localized: "Your session expired. Please sign in again."),
    "conflict": String(localized: "This operation conflicts with existing recorded data."),
    "invalid_two_factor_code": String(
      localized: "Invalid or already used code. Try the next code from your authenticator app."),
    "invalid_host": String(
      localized: "The server does not accept this address. Use exactly the address configured as its public origin."),
  ]
}
