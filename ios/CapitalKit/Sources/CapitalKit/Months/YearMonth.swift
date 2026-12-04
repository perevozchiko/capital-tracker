import Foundation

/// A calendar month in the API's `YYYY-MM` form, limited to 1900-01…2200-12.
public struct YearMonth: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
  public let year: Int
  /// 1…12
  public let month: Int

  public static let first = YearMonth(uncheckedYear: 1900, month: 1)
  public static let last = YearMonth(uncheckedYear: 2200, month: 12)

  private init(uncheckedYear year: Int, month: Int) {
    self.year = year
    self.month = month
  }

  public init?(year: Int, month: Int) {
    guard (1...12).contains(month) else { return nil }
    let value = YearMonth(uncheckedYear: year, month: month)
    guard value >= .first, value <= .last else { return nil }
    self = value
  }

  /// Parses exactly `YYYY-MM` with ASCII digits.
  public init?(_ text: String) {
    let characters = Array(text)
    guard characters.count == 7, characters[4] == "-",
      characters.enumerated().allSatisfy({ $0.offset == 4 || ($0.element.isASCII && $0.element.isNumber) }),
      let year = Int(String(characters[0..<4])), let month = Int(String(characters[5..<7]))
    else { return nil }
    self.init(year: year, month: month)
  }

  /// The current month in the device's calendar and time zone, like the web
  /// app's local date. Always pass it explicitly to the server, whose own
  /// default month may differ.
  public static func current(now: Date = Date(), calendar: Calendar = .current) -> YearMonth {
    let parts = calendar.dateComponents([.year, .month], from: now)
    return YearMonth(year: parts.year!, month: parts.month!) ?? .last
  }

  /// `nil` when the result leaves the supported range.
  public func adding(months: Int) -> YearMonth? {
    let index = year * 12 + (month - 1) + months
    return YearMonth(year: index / 12, month: index % 12 + 1)
  }

  public var previous: YearMonth? { adding(months: -1) }
  public var next: YearMonth? { adding(months: 1) }

  public var description: String {
    String(format: "%04d-%02d", year, month)
  }

  private static let longNames = [
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
  ]

  /// "September 2026", or "Sep 2026" when short (en-US, as in the web app).
  public func label(short: Bool = false) -> String {
    let name = YearMonth.longNames[month - 1]
    return (short ? String(name.prefix(3)) : name) + " " + String(year)
  }

  public static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
    (lhs.year, lhs.month) < (rhs.year, rhs.month)
  }

  public init(from decoder: any Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let value = YearMonth(text) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid month \(text)"))
    }
    self = value
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(description)
  }
}
