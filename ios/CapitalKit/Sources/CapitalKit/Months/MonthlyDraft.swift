/// The monthly balance editor's rules (web/js/monthly.js and monthly-actions.js):
/// which accounts and currencies appear, live changes, and the exact body of
/// `PUT /api/months/{month}`.
public struct MonthlyDraft: Sendable, Equatable {
  public enum Field: Hashable, Sendable {
    case balance(Int64)
    case rate(String)
  }

  /// Accounts that may receive a balance this month, in server order.
  public let accounts: [Account]
  /// Non-EUR currencies of those accounts, sorted.
  public let currencies: [String]
  /// Rates already saved for the month: shown read-only.
  public let savedRates: [String: String]
  public let previousBalances: [Int64: String]
  /// Text of each field as typed.
  public var balances: [Int64: String]
  public var rates: [String: String]

  private let activeCurrencies: Set<String>
  private let editableCurrencies: [Int64: String]

  public init(month: MonthData, previous: MonthData?) {
    accounts = month.editableAccounts.isEmpty ? month.accounts : month.editableAccounts
    currencies = Array(Set(accounts.map(\.currency)).subtracting(["EUR"])).sorted()
    savedRates = Dictionary(month.rates.map { ($0.currency, $0.rate) }, uniquingKeysWith: { first, _ in first })
    previousBalances = Dictionary(
      (previous?.balances ?? []).map { ($0.accountId, $0.amountMinor) }, uniquingKeysWith: { first, _ in first })
    balances = Dictionary(
      month.balances.map { ($0.accountId, Money.inputText($0.amountMinor)) }, uniquingKeysWith: { first, _ in first })
    rates = savedRates
    activeCurrencies = Set(month.accounts.map(\.currency))
    editableCurrencies = Dictionary(accounts.map { ($0.id, $0.currency) }, uniquingKeysWith: { first, _ in first })
  }

  public func isSaved(_ currency: String) -> Bool { savedRates[currency] != nil }

  /// Whether "Load latest exchange rates" has anything to fill.
  public var canLoadRates: Bool { currencies.contains { !isSaved($0) } }

  /// The live "Change" next to a balance: `nil` while unknown or invalid.
  public func change(for account: Int64) -> String? {
    guard let text = balances[account], let current = try? Money.parseAmount(text) else { return nil }
    return Money.difference(current, previousBalances[account])
  }

  /// "Use previous": copies last month's value into the field.
  public mutating func usePrevious(_ account: Int64) {
    guard let previous = previousBalances[account] else { return }
    balances[account] = Money.inputText(previous)
  }

  /// Fills every editable rate with the loaded quotes, like the web app.
  /// Returns how many fields changed.
  @discardableResult
  public mutating func apply(_ latest: [String: String]) -> Int {
    var count = 0
    for currency in currencies where !isSaved(currency) {
      if let rate = latest[currency], rates[currency] != rate {
        rates[currency] = rate
        count += 1
      }
    }
    return count
  }

  /// The fields that do not parse.
  public var invalidFields: Set<Field> {
    var invalid = Set<Field>()
    // An empty field is valid: it means "unknown".
    for (id, text) in balances where !Money.isValidAmount(text) { invalid.insert(.balance(id)) }
    for (currency, text) in rates where !Money.isValidRate(text) { invalid.insert(.rate(currency)) }
    return invalid
  }

  /// The full replacement to send, or the invalid fields. Empty balances are
  /// left out (unknown); rates are sent only for currencies the month needs.
  public func update() -> Result<MonthUpdate, InvalidFields> {
    let invalid = invalidFields
    guard invalid.isEmpty else { return .failure(InvalidFields(fields: invalid)) }
    var balances: [Balance] = []
    for account in accounts {
      guard let text = self.balances[account.id], let minor = try? Money.parseAmount(text) else { continue }
      balances.append(Balance(accountId: account.id, amountMinor: minor))
    }
    let included = Set(balances.map(\.accountId))
    let required = activeCurrencies.union(included.compactMap { editableCurrencies[$0] })
    var rates: [Rate] = []
    for currency in currencies where required.contains(currency) {
      guard let text = self.rates[currency], let rate = try? Money.parseRate(text) else { continue }
      rates.append(Rate(currency: currency, rate: rate))
    }
    return .success(MonthUpdate(balances: balances, rates: rates))
  }

  public struct InvalidFields: Error, Equatable, Sendable {
    public var fields: Set<Field>
  }
}
