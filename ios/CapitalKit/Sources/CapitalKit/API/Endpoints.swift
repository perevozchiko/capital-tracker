import Foundation

/// Typed calls for the routes the app uses. The month is always passed
/// explicitly: the server's default is its own current month.
extension APIClient {
  public func meta() async throws(APIError) -> Meta { try await get("/api/meta") }

  public func authStatus() async throws(APIError) -> AuthStatus { try await get("/api/auth/status") }

  /// Throws a `ServerError` with `needsTwoFactorCode` when a code is required.
  public func login(_ request: LoginRequest) async throws(APIError) {
    try await send(.post, "/api/auth/login", body: request)
  }

  /// Ends the session; device trust stays.
  public func logout() async throws(APIError) {
    defer { cookies.removeSession() }
    try await send(.post, "/api/auth/logout")
  }

  public func settings() async throws(APIError) -> Settings { try await get("/api/settings") }

  public func updateSettings(_ update: Settings.Update) async throws(APIError) -> Settings {
    try await send(.patch, "/api/settings", body: update)
  }

  public func currencies() async throws(APIError) -> [String] {
    try await get("/api/currencies", as: CurrencyList.self).currencies
  }

  public func accounts() async throws(APIError) -> [Account] { try await get("/api/accounts") }

  public func groups(month: YearMonth, monthlyView: Bool = false) async throws(APIError) -> GroupsResponse {
    var query = [URLQueryItem(name: "month", value: month.description)]
    if monthlyView { query.append(URLQueryItem(name: "view", value: "monthly")) }
    return try await get("/api/groups", query: query)
  }

  public func months() async throws(APIError) -> [MonthRecord] { try await get("/api/months") }

  public func month(_ month: YearMonth) async throws(APIError) -> MonthData {
    try await get("/api/months/\(month)")
  }

  public func saveMonth(_ month: YearMonth, _ update: MonthUpdate) async throws(APIError) -> MonthData {
    try await send(.put, "/api/months/\(month)", body: update)
  }

  public func dashboard(month: YearMonth, columns: Int = 1) async throws(APIError) -> Dashboard {
    try await get(
      "/api/dashboard",
      query: [URLQueryItem(name: "month", value: month.description), URLQueryItem(name: "columns", value: String(columns))])
  }

  public func capitalHistory() async throws(APIError) -> CapitalHistory { try await get("/api/capital/history") }

  /// Saved income months, oldest first.
  public func incomes() async throws(APIError) -> [FlowMonth] { try await get("/api/incomes") }

  /// Saved major-expense months, oldest first.
  public func expenses() async throws(APIError) -> [FlowMonth] { try await get("/api/expenses") }

  /// Months with their own saved recurring-expense list, oldest first.
  public func recurringExpenseTotals() async throws(APIError) -> [FlowMonth] {
    try await get("/api/recurring-expenses")
  }
}
