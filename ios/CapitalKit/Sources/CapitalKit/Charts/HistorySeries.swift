import Foundation

/// Points and scale of a history chart, as in web/js/chart.js.
///
/// Values are converted to `Double` only for drawing; nothing here feeds back
/// into money arithmetic.
public struct HistorySeries: Sendable, Equatable {
  public struct Point: Sendable, Equatable, Identifiable {
    public var month: YearMonth
    public var minor: String
    /// Lower than the previous complete month in the whole history.
    public var decreased: Bool
    public var id: YearMonth { month }

    /// Euros as a chart coordinate.
    public var value: Double { (Double(minor) ?? 0) / 100 }
  }

  public enum Period: Hashable, Sendable {
    case months(Int)
    case all
    case custom(from: YearMonth, to: YearMonth)

    public static let sixMonths = Period.months(6)
    public static let year = Period.months(12)
    public static let threeYears = Period.months(36)
  }

  /// Complete months only, oldest first.
  public let points: [Point]
  /// The last month of the history (complete or not), for period ranges.
  public let lastMonth: YearMonth?
  public let firstMonth: YearMonth?

  /// `minor` is `nil` for incomplete months: they are skipped, and the line
  /// connects complete months across them.
  public init(_ history: [(month: YearMonth, minor: String?)]) {
    let sorted = history.sorted { $0.month < $1.month }
    var previous: BigInt?
    var points: [Point] = []
    for entry in sorted {
      guard let minor = entry.minor, let value = BigInt(minor) else { continue }
      points.append(Point(month: entry.month, minor: minor, decreased: previous.map { value < $0 } ?? false))
      previous = value
    }
    self.points = points
    lastMonth = sorted.last?.month
    firstMonth = sorted.first?.month
  }

  public func range(_ period: Period, now: YearMonth = .current()) -> ClosedRange<YearMonth> {
    let end = lastMonth ?? now
    switch period {
    case .custom(let from, let to):
      return min(from, to)...max(from, to)
    case .all:
      return min(firstMonth ?? end, end)...end
    case .months(let count):
      return (end.adding(months: 1 - count) ?? .first)...end
    }
  }

  public func visible(in range: ClosedRange<YearMonth>) -> [Point] {
    points.filter { range.contains($0.month) }
  }

  /// Five grid lines with round steps around the visible values.
  public static func axis(for values: [Double]) -> (min: Double, max: Double, step: Double) {
    guard var low = values.min(), var high = values.max() else { return (0, 4, 1) }
    let spread = Swift.max(1, high - low, Swift.max(abs(low), abs(high)) * 0.01)
    low -= spread * 0.16
    high += spread * 0.16
    var step = niceStep((high - low) / 4)
    while (low / step).rounded(.down) * step + step * 4 < high { step = niceStep(step * 1.01) }
    let bottom = (low / step).rounded(.down) * step
    return (bottom, bottom + step * 4, step)
  }

  static func niceStep(_ value: Double) -> Double {
    guard value > 0, value.isFinite else { return 1 }
    let magnitude = pow(10, (log10(value)).rounded(.down))
    let factor = [1, 2, 2.5, 5, 10].first { $0 * magnitude >= value } ?? 10
    return factor * magnitude
  }
}

extension YearMonth {
  /// Months since year 0, for calendar axes.
  public var index: Int { year * 12 + month - 1 }
}
