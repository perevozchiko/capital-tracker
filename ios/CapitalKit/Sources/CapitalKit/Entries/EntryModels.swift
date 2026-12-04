/// Income, major and recurring expenses share one shape (docs/API.md).
public enum EntryKind: String, Sendable, CaseIterable, Hashable {
  case incomes
  case expenses
  case recurringExpenses

  /// The API path segment.
  public var path: String {
    switch self {
    case .incomes: "incomes"
    case .expenses: "expenses"
    case .recurringExpenses: "recurring-expenses"
    }
  }

  /// Only expenses have groups.
  public var hasGroups: Bool { self != .incomes }
}

public struct EntryRecord: Codable, Sendable, Equatable {
  public var month: YearMonth
  public var name: String
  public var currency: String
  public var amountMinor: String
  /// Canonical decimal rate; `"1"` for EUR.
  public var rate: String

  public init(month: YearMonth, name: String, currency: String, amountMinor: String, rate: String) {
    self.month = month
    self.name = name
    self.currency = currency
    self.amountMinor = amountMinor
    self.rate = rate
  }
}

/// A named group: zero-based positions into the month's entries.
public struct EntryGroup: Codable, Sendable, Equatable {
  public var name: String
  public var entryPositions: [Int]
  /// Present in answers only.
  public var totalEurMinor: String?

  public init(name: String, entryPositions: [Int]) {
    self.name = name
    self.entryPositions = entryPositions
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encode(entryPositions, forKey: .entryPositions)
  }
}

/// One month of entries as the server answers it.
public struct EntryMonth: Codable, Sendable, Equatable {
  public var month: YearMonth
  public var entries: [EntryRecord]
  public var totalEurMinor: String
  public var groups: [EntryGroup]?
  public var ungroupedTotalEurMinor: String?
  /// Recurring expenses only: the earlier month this list is copied from.
  public var inheritedFrom: YearMonth?

  enum CodingKeys: String, CodingKey {
    case month, entries, totalEurMinor, groups, ungroupedTotalEurMinor, inheritedFrom
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    month = try container.decode(YearMonth.self, forKey: .month)
    entries = try container.decodeIfPresent([EntryRecord].self, forKey: .entries) ?? []
    totalEurMinor = try container.decodeIfPresent(String.self, forKey: .totalEurMinor) ?? "0"
    groups = try container.decodeIfPresent([EntryGroup].self, forKey: .groups)
    ungroupedTotalEurMinor = try container.decodeIfPresent(String.self, forKey: .ungroupedTotalEurMinor)
    // The server omits it, or sends an empty string, when the month has its own list.
    let inherited = try container.decodeIfPresent(String.self, forKey: .inheritedFrom) ?? ""
    inheritedFrom = YearMonth(inherited)
  }
}

/// The `PUT /api/{kind}/{month}` body. `groups` is sent only for expenses:
/// the income route rejects unknown fields.
public struct EntriesUpdate: Encodable, Sendable, Equatable {
  public var entries: [EntryRecord]
  public var groups: [EntryGroup]?

  public init(entries: [EntryRecord], groups: [EntryGroup]?) {
    self.entries = entries
    self.groups = groups
  }

  enum CodingKeys: String, CodingKey { case entries, groups }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(entries, forKey: .entries)
    if let groups { try container.encode(groups, forKey: .groups) }
  }
}

/// A saved quote from `GET /api/exchange-rates/history`.
public struct SavedRate: Codable, Sendable, Equatable, Hashable {
  public var month: YearMonth
  public var currency: String
  public var rate: String
  /// `monthly`, `incomes`, `expenses` or `recurringExpenses`.
  public var source: String
}
