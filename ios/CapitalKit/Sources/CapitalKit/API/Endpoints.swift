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

  // MARK: Accounts and groups

  @discardableResult
  public func createAccount(_ account: NewAccount) async throws(APIError) -> Account {
    try await send(.post, "/api/accounts", body: account)
  }

  @discardableResult
  public func updateAccount(_ id: Int64, _ update: AccountUpdate) async throws(APIError) -> Account {
    try await send(.patch, "/api/accounts/\(id)", body: update)
  }

  /// Only accounts that were never active in a saved month can be deleted.
  public func deleteAccount(_ id: Int64) async throws(APIError) {
    try await send(.delete, "/api/accounts/\(id)")
  }

  /// `month` is the first month excluded from totals.
  public func archiveAccount(_ id: Int64, from month: YearMonth) async throws(APIError) {
    struct Body: Encodable, Sendable { var month: YearMonth }
    try await send(.post, "/api/accounts/\(id)/archive", body: Body(month: month))
  }

  public func restoreAccount(_ id: Int64, from month: YearMonth) async throws(APIError) {
    struct Body: Encodable, Sendable { var startMonth: YearMonth }
    try await send(.post, "/api/accounts/\(id)/restore", body: Body(startMonth: month))
  }

  /// Groups and order of every account at once.
  public func assignAccounts(_ assignments: [AccountAssignment]) async throws(APIError) {
    struct Body: Encodable, Sendable { var accounts: [AccountAssignment] }
    try await send(.put, "/api/accounts/assignments", body: Body(accounts: assignments))
  }

  public func createGroup(name: String) async throws(APIError) {
    struct Body: Encodable, Sendable { var name: String }
    try await send(.post, "/api/groups", body: Body(name: name))
  }

  public func renameGroup(_ id: Int64, name: String) async throws(APIError) {
    struct Body: Encodable, Sendable { var name: String }
    try await send(.patch, "/api/groups/\(id)", body: Body(name: name))
  }

  /// Its accounts become ungrouped; nothing else changes.
  public func deleteGroup(_ id: Int64) async throws(APIError) {
    try await send(.delete, "/api/groups/\(id)")
  }

  public func reorderGroups(_ ids: [Int64]) async throws(APIError) {
    struct Body: Encodable, Sendable { var ids: [Int64] }
    try await send(.put, "/api/groups/reorder", body: Body(ids: ids))
  }

  // MARK: Months and rates

  /// Removes the month with all its balances and rates.
  public func deleteMonth(_ month: YearMonth) async throws(APIError) {
    struct Body: Encodable, Sendable { var confirm: Bool }
    try await send(.delete, "/api/months/\(month)", body: Body(confirm: true))
  }

  /// The latest available quotes. Nothing is saved.
  public func latestRates(for month: YearMonth) async throws(APIError) -> LatestRates {
    try await get("/api/exchange-rates", query: [URLQueryItem(name: "month", value: month.description)])
  }

  // MARK: Income and expenses

  /// Every saved month of income or major expenses, with entries, oldest first.
  public func entryMonths(_ kind: EntryKind) async throws(APIError) -> [EntryMonth] {
    try await get("/api/\(kind.path)")
  }

  /// The month's recurring expenses, inherited from an earlier month when it
  /// has no list of its own.
  public func recurringExpenses(_ month: YearMonth) async throws(APIError) -> EntryMonth {
    try await get("/api/recurring-expenses/\(month)")
  }

  /// Replaces the month's entries (and groups for expenses) as a whole.
  public func saveEntries(_ kind: EntryKind, _ month: YearMonth, _ update: EntriesUpdate) async throws(APIError) {
    try await send(.put, "/api/\(kind.path)/\(month)", body: update)
  }

  /// Removes the month's entries and its review marker (income and major expenses).
  public func deleteEntries(_ kind: EntryKind, _ month: YearMonth) async throws(APIError) {
    try await send(.delete, "/api/\(kind.path)/\(month)")
  }

  public func savedRates() async throws(APIError) -> [SavedRate] { try await get("/api/exchange-rates/history") }
}
