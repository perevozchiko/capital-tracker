import Foundation
import Testing

@testable import CapitalKit

/// The dashboard summary must match web/js/dashboard.js for the same answers.
struct DashboardOverviewTests {
  static func month(_ month: String, complete: Bool, total: String?) -> String {
    """
    {"month":"\(month)","exists":true,"accounts":[],"editable_accounts":[],"balances":[],"rates":[],
     "complete":\(complete),"total_eur_minor":\(total.map { "\"\($0)\"" } ?? "null"),
     "missing_balances":[],"missing_rates":[]}
    """
  }

  static let account = """
    {"id":1,"name":"Bank","currency":"EUR","start_month":"2026-01","archived_from_month":null,
     "sort_order":1,"group_id":null,"created_at":"x","updated_at":"x"}
    """

  static func dashboard(current: String, previous: String?, change: String?, percent: String?, accounts: Bool = true) throws
    -> Dashboard
  {
    let json = """
      {"month":\(current),"previous":\(previous ?? "null"),"change_minor":\(change.map { "\"\($0)\"" } ?? "null"),
       "change_percent_bp":\(percent.map { "\"\($0)\"" } ?? "null"),"columns":[],
       "accounts":[\(accounts ? account : "")]}
      """
    return try APIClient.decoder.decode(Dashboard.self, from: Data(json.utf8))
  }

  static let september = YearMonth("2026-09")!
  static let august = YearMonth("2026-08")!

  func overview(
    dashboard: Dashboard, incomes: [FlowMonth] = [], expenses: [FlowMonth] = [], recurring: [FlowMonth] = [],
    groups: GroupsResponse? = nil, accounts: [Account] = []
  ) -> DashboardOverview {
    DashboardOverview(
      month: Self.september, dashboard: dashboard, groups: groups, accounts: accounts, incomes: incomes,
      expenses: expenses, recurringExpenses: recurring)
  }

  @Test func completeMonthWithChange() throws {
    let dashboard = try Self.dashboard(
      current: Self.month("2026-09", complete: true, total: "110000"),
      previous: Self.month("2026-08", complete: true, total: "100000"), change: "10000", percent: "1000")
    let result = overview(dashboard: dashboard)
    #expect(result.hasAccounts)
    #expect(result.totalMinor == "110000")
    #expect(result.previousTotalMinor == "100000")
    #expect(result.previousMonth == Self.august)
    #expect(result.changeTrend == .positive)
    #expect(result.changePercentBp == "1000")
    #expect(result.completedSections == 1)
    #expect(!result.allComplete)
    #expect(result.nextSection == .incomes)
  }

  @Test func incompleteMonthHidesTotals() throws {
    let dashboard = try Self.dashboard(
      current: Self.month("2026-09", complete: false, total: nil),
      previous: Self.month("2026-08", complete: false, total: nil), change: nil, percent: nil, accounts: false)
    let result = overview(dashboard: dashboard)
    #expect(!result.hasAccounts)
    #expect(result.totalMinor == nil)
    #expect(result.previousTotalMinor == nil)
    #expect(result.changeMinor == nil)
    #expect(result.changeTrend == .neutral)
    #expect(result.completedSections == 0)
    #expect(result.nextSection == .monthly)
  }

  @Test func flowComparisonsFollowTheWebApp() throws {
    let dashboard = try Self.dashboard(
      current: Self.month("2026-09", complete: true, total: "1"), previous: nil, change: nil, percent: nil)
    let result = overview(
      dashboard: dashboard,
      incomes: [FlowMonth(month: Self.august, totalEurMinor: "300"), FlowMonth(month: Self.september, totalEurMinor: "200")],
      expenses: [FlowMonth(month: Self.august, totalEurMinor: "300"), FlowMonth(month: Self.september, totalEurMinor: "200")],
      recurring: [FlowMonth(month: Self.september, totalEurMinor: "500")])

    guard case .change(let income) = result.flows[0].comparison else { Issue.record("income"); return }
    #expect(income.deltaMinor == "-100")
    // 100/300 = 33.333…% → 3333 bp, rounded half away from zero.
    #expect(income.percentBp == "-3333")
    #expect(income.trend == .negative)
    #expect(income.previousMonth == Self.august)
    #expect(income.fromZero == nil)

    guard case .change(let expense) = result.flows[1].comparison else { Issue.record("expense"); return }
    #expect(expense.trend == .positive, "lower spending is good")

    #expect(result.flows[2].comparison == .noPrevious)
    #expect(result.flows[2].totalMinor == "500")
    #expect(result.allComplete)
    #expect(result.nextSection == .monthly)
  }

  @Test func flowFromZeroHasNoPercentage() throws {
    let dashboard = try Self.dashboard(
      current: Self.month("2026-09", complete: false, total: nil), previous: nil, change: nil, percent: nil)
    let result = overview(
      dashboard: dashboard,
      incomes: [FlowMonth(month: Self.august, totalEurMinor: "0"), FlowMonth(month: Self.september, totalEurMinor: "250")],
      expenses: [FlowMonth(month: Self.august, totalEurMinor: "0"), FlowMonth(month: Self.september, totalEurMinor: "0")])
    guard case .change(let grew) = result.flows[0].comparison,
      case .change(let same) = result.flows[1].comparison
    else { Issue.record("comparisons"); return }
    #expect(grew.percentBp == nil)
    #expect(grew.fromZero == .grew)
    #expect(same.fromZero == .unchanged)
    #expect(same.trend == .neutral)
    #expect(result.flows[2].comparison == .notSaved)
    #expect(result.nextSection == .monthly)
  }

  @Test func ungroupedAppearsOnlyWithActiveUngroupedAccounts() throws {
    let dashboard = try Self.dashboard(
      current: Self.month("2026-09", complete: true, total: "1"), previous: nil, change: nil, percent: nil)
    let groups = try APIClient.decoder.decode(
      GroupsResponse.self,
      from: Data(
        """
        {"groups":[{"id":4,"name":"Savings","sort_order":1,"created_at":"x","updated_at":"x",
          "total_eur_minor":"700","complete":true}],
         "ungrouped":{"total_eur_minor":"300","complete":true},
         "archive":{"total_eur_minor":null,"complete":false},"month":"2026-09"}
        """.utf8))
    let account = try APIClient.decoder.decode(Account.self, from: Data(Self.account.utf8))
    var archived = account
    archived.archivedFromMonth = Self.august

    let withUngrouped = overview(dashboard: dashboard, groups: groups, accounts: [account])
    #expect(withUngrouped.groups.map(\.name) == ["Savings", nil])
    #expect(withUngrouped.groups.map(\.totalMinor) == ["700", "300"])

    let archivedOnly = overview(dashboard: dashboard, groups: groups, accounts: [archived])
    #expect(archivedOnly.groups.map(\.name) == ["Savings"])

    #expect(overview(dashboard: dashboard, groups: nil, accounts: [account]).groups.isEmpty)
  }
}
