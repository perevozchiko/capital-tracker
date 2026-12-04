// Response and request shapes from docs/API.md. Amounts are decimal strings
// of minor units and rates are decimal strings, exactly as on the wire.
// Request types contain only fields the server accepts.

public struct Meta: Codable, Sendable, Equatable {
  public var app: String
  public var version: String
  public var commit: String?
  /// Instance label such as "DEV", shown as a banner.
  public var label: String?
}

public struct AuthStatus: Codable, Sendable, Equatable {
  public var enabled: Bool
  public var authenticated: Bool
}

public struct LoginRequest: Codable, Sendable, Equatable {
  public var username: String
  public var password: String
  public var remember: Bool
  /// Six-digit authenticator code, only on the second step.
  public var code: String?
  /// `false` would delete existing device trust on the server.
  public var trustDevice: Bool

  public init(username: String, password: String, remember: Bool = true, code: String? = nil, trustDevice: Bool = true) {
    self.username = username
    self.password = password
    self.remember = remember
    self.code = code
    self.trustDevice = trustDevice
  }
}

public struct Settings: Codable, Sendable, Equatable {
  public var language: String
  public var theme: String
  public var version: String?

  /// The PATCH body: the server requires both fields.
  public struct Update: Codable, Sendable, Equatable {
    public var language: String
    public var theme: String
    public init(language: String, theme: String) {
      self.language = language
      self.theme = theme
    }
  }
}

public struct CurrencyList: Codable, Sendable, Equatable {
  public var currencies: [String]
}

public struct Account: Codable, Sendable, Equatable, Identifiable {
  public var id: Int64
  public var name: String
  public var currency: String
  public var startMonth: YearMonth
  public var archivedFromMonth: YearMonth?
  public var sortOrder: Int64
  public var groupId: Int64?
  public var createdAt: String
  public var updatedAt: String

  public var isArchived: Bool { archivedFromMonth != nil }
}

public struct AccountGroup: Codable, Sendable, Equatable, Identifiable {
  public var id: Int64
  public var name: String
  public var sortOrder: Int64
  public var createdAt: String
  public var updatedAt: String
  /// Subtotal for the requested month; `nil` unless `complete`.
  public var totalEurMinor: String?
  public var complete: Bool
}

public struct GroupTotal: Codable, Sendable, Equatable {
  public var totalEurMinor: String?
  public var complete: Bool
}

public struct GroupsResponse: Codable, Sendable, Equatable {
  public var groups: [AccountGroup]
  public var ungrouped: GroupTotal
  public var archive: GroupTotal
  public var month: YearMonth
}

public struct MonthRecord: Codable, Sendable, Equatable {
  public var month: YearMonth
  public var createdAt: String
  public var updatedAt: String
}

public struct Balance: Codable, Sendable, Equatable {
  public var accountId: Int64
  public var amountMinor: String
  public init(accountId: Int64, amountMinor: String) {
    self.accountId = accountId
    self.amountMinor = amountMinor
  }
}

public struct Rate: Codable, Sendable, Equatable {
  public var currency: String
  public var rate: String
  public init(currency: String, rate: String) {
    self.currency = currency
    self.rate = rate
  }
}

public struct MonthData: Codable, Sendable, Equatable {
  public var month: YearMonth
  public var exists: Bool
  /// Accounts active in this month.
  public var accounts: [Account]
  /// Accounts that may receive a balance in this month.
  public var editableAccounts: [Account]
  public var balances: [Balance]
  public var rates: [Rate]
  public var complete: Bool
  /// `nil` when the month is incomplete: a missing balance is unknown, not zero.
  public var totalEurMinor: String?
  public var missingBalances: [Int64]
  public var missingRates: [String]
}

/// The `PUT /api/months/{month}` body. Balances are replaced as a whole;
/// saved rates are kept when omitted and cannot be changed.
public struct MonthUpdate: Codable, Sendable, Equatable {
  public var balances: [Balance]
  public var rates: [Rate]
  public init(balances: [Balance], rates: [Rate]) {
    self.balances = balances
    self.rates = rates
  }
}

public struct Dashboard: Codable, Sendable, Equatable {
  public var month: MonthData
  public var previous: MonthData?
  public var changeMinor: String?
  public var changePercentBp: String?
  /// Consecutive calendar months ending at `month`, oldest first.
  public var columns: [MonthData]
  public var accounts: [Account]
}

public struct CapitalHistory: Codable, Sendable, Equatable {
  public struct Point: Codable, Sendable, Equatable {
    public var month: YearMonth
    public var complete: Bool
    public var totalEurMinor: String?
  }
  public var points: [Point]
}

/// One saved month of income, major or recurring expenses, as listed by
/// `GET /api/incomes`, `/api/expenses` and `/api/recurring-expenses`. Only the
/// fields the dashboard needs; the editors decode their own shapes.
public struct FlowMonth: Codable, Sendable, Equatable {
  public var month: YearMonth
  public var totalEurMinor: String

  public init(month: YearMonth, totalEurMinor: String) {
    self.month = month
    self.totalEurMinor = totalEurMinor
  }
}

public struct NewAccount: Codable, Sendable, Equatable {
  public var name: String
  public var currency: String
  public var startMonth: YearMonth
  public var groupId: Int64?
  public init(name: String, currency: String, startMonth: YearMonth, groupId: Int64?) {
    self.name = name
    self.currency = currency
    self.startMonth = startMonth
    self.groupId = groupId
  }
}

/// `PATCH /api/accounts/{id}`: one of the two fields.
public struct AccountUpdate: Codable, Sendable, Equatable {
  public var name: String?
  public var currency: String?
  public init(name: String? = nil, currency: String? = nil) {
    self.name = name
    self.currency = currency
  }
}

/// One entry of the full `PUT /api/accounts/assignments` list.
public struct AccountAssignment: Codable, Sendable, Equatable {
  public var id: Int64
  public var groupId: Int64?
  public init(id: Int64, groupId: Int64?) {
    self.id = id
    self.groupId = groupId
  }

  // `group_id: null` is sent explicitly for Ungrouped.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(groupId, forKey: .groupId)
  }
}

/// Latest quotes from `GET /api/exchange-rates`: currency → canonical rate.
public struct LatestRates: Codable, Sendable, Equatable {
  public var date: String
  public var rates: [String: String]
}
