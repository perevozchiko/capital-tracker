/// Everything the dashboard shows for one month, derived from server answers
/// the same way as `web/js/dashboard.js`. Totals always come from the server;
/// the only arithmetic here is exact differences and percentages of them.
public struct DashboardOverview: Sendable, Equatable {
  public enum Trend: Sendable, Equatable { case positive, negative, neutral }

  /// The four sections a month needs before it counts as reviewed.
  public enum Section: String, Sendable, CaseIterable, Identifiable {
    case monthly, incomes, expenses, recurringExpenses
    public var id: String { rawValue }
  }

  public struct SectionState: Sendable, Equatable, Identifiable {
    public var section: Section
    public var saved: Bool
    public var id: Section { section }
  }

  public struct Flow: Sendable, Equatable, Identifiable {
    public enum Comparison: Sendable, Equatable {
      /// Nothing saved for the selected month.
      case notSaved
      /// The selected month is saved but the previous calendar month is not.
      case noPrevious
      case change(Change)
    }

    public struct Change: Sendable, Equatable {
      public var deltaMinor: String
      /// `nil` when the previous month was zero.
      public var percentBp: String?
      public var trend: Trend
      public var previousMonth: YearMonth
      /// Set only when the previous month was zero.
      public var fromZero: FromZero?
    }

    public enum FromZero: Sendable, Equatable { case grew, unchanged }

    public var section: Section
    public var totalMinor: String?
    public var comparison: Comparison
    public var id: Section { section }
  }

  public struct GroupTotal: Sendable, Equatable, Identifiable {
    /// `nil` for Ungrouped.
    public var groupID: Int64?
    public var name: String?
    /// `nil` unless the group is complete for the month.
    public var totalMinor: String?
    public var id: String { groupID.map(String.init) ?? "ungrouped" }
  }

  public var month: YearMonth
  public var hasAccounts: Bool
  /// `nil` unless the month is complete.
  public var totalMinor: String?
  public var previousMonth: YearMonth?
  /// `nil` unless the previous month is complete.
  public var previousTotalMinor: String?
  /// Month-on-month change; `nil` when either month is incomplete.
  public var changeMinor: String?
  public var changePercentBp: String?
  public var changeTrend: Trend
  public var flows: [Flow]
  public var sections: [SectionState]
  /// Empty when the group subtotals could not be loaded.
  public var groups: [GroupTotal]

  public var completedSections: Int { sections.filter(\.saved).count }
  public var allComplete: Bool { completedSections == sections.count }
  /// The first section still to save, or balances when all are saved.
  public var nextSection: Section { sections.first { !$0.saved }?.section ?? .monthly }

  public init(
    month: YearMonth, dashboard: Dashboard, groups: GroupsResponse?, accounts: [Account],
    incomes: [FlowMonth], expenses: [FlowMonth], recurringExpenses: [FlowMonth]
  ) {
    self.month = month
    let current = dashboard.month
    hasAccounts = !dashboard.accounts.isEmpty
    totalMinor = current.complete ? current.totalEurMinor : nil
    previousMonth = dashboard.previous?.month
    previousTotalMinor = dashboard.previous?.complete == true ? dashboard.previous?.totalEurMinor : nil
    changeMinor = dashboard.changeMinor
    changePercentBp = dashboard.changeMinor == nil ? nil : dashboard.changePercentBp
    changeTrend = DashboardOverview.trend(of: dashboard.changeMinor)

    flows = [
      DashboardOverview.flow(.incomes, incomes, month: month),
      DashboardOverview.flow(.expenses, expenses, month: month),
      DashboardOverview.flow(.recurringExpenses, recurringExpenses, month: month),
    ]
    sections =
      [SectionState(section: .monthly, saved: current.complete)]
      + flows.map { SectionState(section: $0.section, saved: $0.totalMinor != nil) }

    var groupTotals: [GroupTotal] = []
    if let groups {
      groupTotals = groups.groups.map { GroupTotal(groupID: $0.id, name: $0.name, totalMinor: $0.totalEurMinor) }
      if accounts.contains(where: { !$0.isArchived && $0.groupId == nil }) {
        groupTotals.append(GroupTotal(groupID: nil, name: nil, totalMinor: groups.ungrouped.totalEurMinor))
      }
    }
    self.groups = groupTotals
  }

  public static func trend(of delta: String?) -> Trend {
    guard let delta, let value = BigInt(delta), !value.isZero else { return .neutral }
    return value.isNegative ? .negative : .positive
  }

  static func flow(_ section: Section, _ history: [FlowMonth], month: YearMonth) -> Flow {
    let current = history.first { $0.month == month }
    guard let current else { return Flow(section: section, totalMinor: nil, comparison: .notSaved) }
    guard let previousMonth = month.previous, let previous = history.first(where: { $0.month == previousMonth }),
      let delta = Money.difference(current.totalEurMinor, previous.totalEurMinor),
      let deltaValue = BigInt(delta), let oldValue = BigInt(previous.totalEurMinor),
      let newValue = BigInt(current.totalEurMinor)
    else { return Flow(section: section, totalMinor: current.totalEurMinor, comparison: .noPrevious) }

    // Income going up is good; spending going up is not.
    let improved = section == .incomes ? deltaValue > .zero : deltaValue < .zero
    let trend: Trend = deltaValue.isZero ? .neutral : improved ? .positive : .negative
    let change = Flow.Change(
      deltaMinor: delta,
      percentBp: Money.changePercentBasisPoints(current: current.totalEurMinor, previous: previous.totalEurMinor),
      trend: trend, previousMonth: previousMonth,
      fromZero: oldValue.isZero ? (newValue.isZero ? .unchanged : .grew) : nil)
    return Flow(section: section, totalMinor: current.totalEurMinor, comparison: .change(change))
  }
}
