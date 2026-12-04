import Foundation

/// The editor for one month of income, major or recurring expenses
/// (web/js/incomes.js, expenses.js, recurring-expenses.js, entry-groups.js).
///
/// Rows live in named groups (expenses only) or in Ungrouped. One rate per
/// foreign currency applies to every row in that currency. Totals are exact:
/// the sum of `amount·10^8/rate` rounded once to the cent.
public struct EntryDraft: Sendable, Equatable {
  public struct Row: Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var currency: String
    public var amountMinor: String

    public init(id: UUID = UUID(), name: String, currency: String, amountMinor: String) {
      self.id = id
      self.name = name
      self.currency = currency
      self.amountMinor = amountMinor
    }
  }

  public struct Group: Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var rows: [Row]

    public init(id: UUID = UUID(), name: String, rows: [Row] = []) {
      self.id = id
      self.name = name
      self.rows = rows
    }
  }

  public enum EditError: Error, Equatable, Sendable {
    case emptyName
    case invalidAmount
    case negativeAmount
    case duplicateGroup
    /// A currency in use has no valid rate.
    case invalidRate(String)
  }

  public let kind: EntryKind
  public let month: YearMonth
  /// Named groups in order (expenses only).
  public var groups: [Group]
  public var ungrouped: [Row]
  /// The typed rate per currency. Kept when the last row in a currency is
  /// removed, so adding it again restores the rate.
  public var rates: [String: String]

  public init(kind: EntryKind, month: YearMonth, saved: EntryMonth?) {
    self.kind = kind
    self.month = month
    let entries = saved?.entries ?? []
    let rows = entries.map { Row(name: $0.name, currency: $0.currency, amountMinor: $0.amountMinor) }
    var assigned = Set<Int>()
    var groups: [Group] = []
    if kind.hasGroups {
      for group in saved?.groups ?? [] {
        let positions = group.entryPositions.filter { rows.indices.contains($0) && !assigned.contains($0) }
        assigned.formUnion(positions)
        groups.append(Group(name: group.name, rows: positions.map { rows[$0] }))
      }
    }
    self.groups = groups
    ungrouped = rows.indices.filter { !assigned.contains($0) }.map { rows[$0] }
    // A currency saved with different rates starts empty, like the web app.
    var rates: [String: String] = [:]
    var conflicting = Set<String>()
    for entry in entries where entry.currency != "EUR" {
      if let known = rates[entry.currency], known != entry.rate { conflicting.insert(entry.currency) }
      rates[entry.currency] = rates[entry.currency] ?? entry.rate
    }
    for currency in conflicting { rates[currency] = "" }
    self.rates = rates
  }

  // MARK: Reading

  public var allRows: [Row] { groups.flatMap(\.rows) + ungrouped }

  public var isEmpty: Bool { allRows.isEmpty }

  /// Foreign currencies in use, in the server's currency order.
  public var usedCurrencies: [String] {
    let used = Set(allRows.map(\.currency)).subtracting(["EUR"])
    let known = Money.currencies.filter(used.contains)
    return known + used.subtracting(known).sorted()
  }

  /// The canonical rate of a currency, or `nil` while empty or invalid.
  public func rate(for currency: String) -> String? {
    if currency == "EUR" { return "1" }
    guard let text = rates[currency], let rate = try? Money.parseRate(text) else { return nil }
    return rate
  }

  public func isRateInvalid(_ currency: String) -> Bool {
    guard let text = rates[currency] else { return false }
    return !Money.isValidRate(text)
  }

  /// A row in EUR, or `nil` while its rate is missing.
  public func eurMinor(_ row: Row) -> String? { total(of: [row]) }

  /// `nil` while any rate is missing; `"0"` for no rows.
  public var totalMinor: String? { total(of: allRows) }

  public func subtotal(_ group: Group) -> String? { total(of: group.rows) }

  public var ungroupedSubtotal: String? { total(of: ungrouped) }

  private func total(of rows: [Row]) -> String? {
    var entries: [Money.Entry] = []
    for row in rows {
      guard let rate = rate(for: row.currency) else { return nil }
      entries.append(Money.Entry(amountMinor: row.amountMinor, rate: rate))
    }
    return Money.totalEURMinor(entries)?.description
  }

  // MARK: Rows

  /// Validates a name and a non-negative amount from the form.
  public static func validated(name: String, amount: String) -> Result<(String, String), EditError> {
    let name = name.trimmingWhitespace()
    guard !name.isEmpty else { return .failure(.emptyName) }
    let minor: String?
    do { minor = try Money.parseAmount(amount) } catch { return .failure(.invalidAmount) }
    guard let minor else { return .failure(.negativeAmount) }
    guard !minor.hasPrefix("-") else { return .failure(.negativeAmount) }
    return .success((String(name.prefix(100)), minor))
  }

  /// Adds a row at the end of a group, or of Ungrouped when `group` is `nil`.
  public mutating func add(name: String, amount: String, currency: String, to group: Group.ID?) -> EditError? {
    switch Self.validated(name: name, amount: amount) {
    case .failure(let error): return error
    case .success(let (name, minor)):
      let row = Row(name: name, currency: currency, amountMinor: minor)
      if let group, let index = groups.firstIndex(where: { $0.id == group }) {
        groups[index].rows.append(row)
      } else {
        ungrouped.append(row)
      }
      return nil
    }
  }

  /// Changes a row's name and amount; its currency stays.
  public mutating func edit(_ id: Row.ID, name: String, amount: String) -> EditError? {
    switch Self.validated(name: name, amount: amount) {
    case .failure(let error): return error
    case .success(let (name, minor)):
      update(id) {
        $0.name = name
        $0.amountMinor = minor
      }
      return nil
    }
  }

  public mutating func remove(_ id: Row.ID) {
    for index in groups.indices { groups[index].rows.removeAll { $0.id == id } }
    ungrouped.removeAll { $0.id == id }
  }

  /// The group a row is in; `nil` for Ungrouped.
  public func group(of id: Row.ID) -> Group.ID? {
    groups.first { $0.rows.contains { $0.id == id } }?.id
  }

  /// Moves a row to the end of another group (`nil` is Ungrouped).
  public mutating func move(_ id: Row.ID, to target: Group.ID?) {
    guard let row = allRows.first(where: { $0.id == id }), group(of: id) != target else { return }
    remove(id)
    if let target, let index = groups.firstIndex(where: { $0.id == target }) {
      groups[index].rows.append(row)
    } else {
      ungrouped.append(row)
    }
  }

  /// Swaps a row with its neighbour inside its group. Returns `false` at the edge.
  @discardableResult
  public mutating func step(_ id: Row.ID, by offset: Int) -> Bool {
    func swap(_ rows: inout [Row]) -> Bool {
      guard let index = rows.firstIndex(where: { $0.id == id }), rows.indices.contains(index + offset) else {
        return false
      }
      rows.swapAt(index, index + offset)
      return true
    }
    if let group = groups.firstIndex(where: { $0.rows.contains { $0.id == id } }) {
      return swap(&groups[group].rows)
    }
    return swap(&ungrouped)
  }

  /// Drag inside one group (`List.onMove` offsets).
  public mutating func moveRows(in group: Group.ID?, from source: IndexSet, to destination: Int) {
    if let group, let index = groups.firstIndex(where: { $0.id == group }) {
      groups[index].rows.moveElements(from: source, to: destination)
    } else {
      ungrouped.moveElements(from: source, to: destination)
    }
  }

  // MARK: Groups

  private func nameTaken(_ name: String, except id: Group.ID?) -> Bool {
    groups.contains { $0.id != id && $0.name.lowercased() == name.lowercased() }
  }

  /// Adds a group before Ungrouped. Names are unique, ignoring case.
  public mutating func createGroup(_ name: String) -> Result<Group.ID, EditError> {
    let name = String(name.trimmingWhitespace().prefix(100))
    guard !name.isEmpty else { return .failure(.emptyName) }
    guard !nameTaken(name, except: nil) else { return .failure(.duplicateGroup) }
    let group = Group(name: name)
    groups.append(group)
    return .success(group.id)
  }

  public mutating func renameGroup(_ id: Group.ID, to name: String) -> EditError? {
    let name = String(name.trimmingWhitespace().prefix(100))
    guard !name.isEmpty else { return .emptyName }
    guard !nameTaken(name, except: id) else { return .duplicateGroup }
    guard let index = groups.firstIndex(where: { $0.id == id }) else { return nil }
    groups[index].name = name
    return nil
  }

  /// Its rows move to the end of Ungrouped.
  public mutating func deleteGroup(_ id: Group.ID) {
    guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
    ungrouped.append(contentsOf: groups.remove(at: index).rows)
  }

  @discardableResult
  public mutating func stepGroup(_ id: Group.ID, by offset: Int) -> Bool {
    guard let index = groups.firstIndex(where: { $0.id == id }), groups.indices.contains(index + offset) else {
      return false
    }
    groups.swapAt(index, index + offset)
    return true
  }

  // MARK: Rates and saving

  /// Fills every rate in use with the loaded quotes. Returns how many changed.
  @discardableResult
  public mutating func apply(_ latest: [String: String]) -> Int {
    var count = 0
    for currency in usedCurrencies {
      if let rate = latest[currency], rates[currency] != rate {
        rates[currency] = rate
        count += 1
      }
    }
    return count
  }

  /// The full replacement: entries in display order (groups, then Ungrouped)
  /// and groups as positions into that list.
  public func update() -> Result<EntriesUpdate, EditError> {
    var entries: [EntryRecord] = []
    var groups: [EntryGroup] = []
    for group in self.groups {
      var positions: [Int] = []
      for row in group.rows {
        positions.append(entries.count)
        guard let record = record(row) else { return .failure(.invalidRate(row.currency)) }
        entries.append(record)
      }
      groups.append(EntryGroup(name: group.name, entryPositions: positions))
    }
    for row in ungrouped {
      guard let record = record(row) else { return .failure(.invalidRate(row.currency)) }
      entries.append(record)
    }
    return .success(EntriesUpdate(entries: entries, groups: kind.hasGroups ? groups : nil))
  }

  private func record(_ row: Row) -> EntryRecord? {
    guard let rate = rate(for: row.currency) else { return nil }
    return EntryRecord(month: month, name: row.name, currency: row.currency, amountMinor: row.amountMinor, rate: rate)
  }

  private mutating func update(_ id: Row.ID, _ change: (inout Row) -> Void) {
    for group in groups.indices {
      if let index = groups[group].rows.firstIndex(where: { $0.id == id }) {
        change(&groups[group].rows[index])
        return
      }
    }
    if let index = ungrouped.firstIndex(where: { $0.id == id }) { change(&ungrouped[index]) }
  }
}

extension Array {
  /// `List.onMove` semantics without SwiftUI: `destination` is an offset in
  /// the original array.
  mutating func moveElements(from source: IndexSet, to destination: Int) {
    let moving = source.sorted().filter(indices.contains).map { self[$0] }
    let before = source.filter { $0 < destination }.count
    for index in source.sorted(by: >) where indices.contains(index) { remove(at: index) }
    insert(contentsOf: moving, at: Swift.min(Swift.max(0, destination - before), count))
  }
}
