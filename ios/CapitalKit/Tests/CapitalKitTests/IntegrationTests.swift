import Foundation
import Testing

@testable import CapitalKit

/// Runs against a real server started with `--demo` when `CT_TEST_SERVER` is
/// set (the iOS CI workflow does this). Local mode: no authentication.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["CT_TEST_SERVER"] != nil))
struct IntegrationTests {
  let api = APIClient(origin: URL(string: ProcessInfo.processInfo.environment["CT_TEST_SERVER"] ?? "http://127.0.0.1:8765")!)

  @Test func decodesTheDemoData() async throws {
    #expect(try await api.meta().app == "capital-tracker")
    #expect(try await api.authStatus().enabled == false)
    #expect(try await api.currencies() == Money.currencies)
    let accounts = try await api.accounts()
    #expect(!accounts.isEmpty)
    let months = try await api.months()
    let latest = try #require(months.map(\.month).max())
    let dashboard = try await api.dashboard(month: latest, columns: 12)
    #expect(dashboard.columns.count == 12)
    #expect(dashboard.month.month == latest)
    let groups = try await api.groups(month: latest)
    #expect(groups.month == latest)
    let history = try await api.capitalHistory()
    #expect(history.points.count == months.count)
    _ = try await api.settings()

    let incomes = try await api.incomes()
    let expenses = try await api.expenses()
    let recurring = try await api.recurringExpenseTotals()
    #expect(incomes.map(\.month) == incomes.map(\.month).sorted())
    let overview = DashboardOverview(
      month: latest, dashboard: try await api.dashboard(month: latest), groups: groups, accounts: accounts,
      incomes: incomes, expenses: expenses, recurringExpenses: recurring)
    #expect(overview.hasAccounts)
    #expect(overview.sections.count == 4)
  }

  @Test func savedMonthTotalsMatchTheClientArithmetic() async throws {
    for record in try await api.months() {
      let month = try await api.month(record.month)
      guard month.complete, let total = month.totalEurMinor else { continue }
      let rates = Dictionary(uniqueKeysWithValues: month.rates.map { ($0.currency, $0.rate) })
      let currencies = Dictionary(uniqueKeysWithValues: month.accounts.map { ($0.id, $0.currency) })
      let entries = month.balances.compactMap { balance -> Money.Entry? in
        guard let currency = currencies[balance.accountId] else { return nil }
        return Money.Entry(amountMinor: balance.amountMinor, rate: currency == "EUR" ? "1" : rates[currency] ?? "")
      }
      #expect(Money.totalEURMinor(entries)?.description == total, "\(record.month)")
    }
  }

  @Test func mutationsCarryTheRequiredHeader() async throws {
    let settings = try await api.settings()
    let updated = try await api.updateSettings(Settings.Update(language: settings.language, theme: settings.theme))
    #expect(updated.theme == settings.theme)
  }

  /// Every write of the Accounts and Monthly screens, round-tripped on the
  /// isolated demo database. The server rejects unknown fields, so this also
  /// checks the request bodies.
  @Test func accountAndMonthWrites() async throws {
    let latest = try #require(try await api.months().map(\.month).max())
    let target = try #require(latest.next?.next)

    try await api.createGroup(name: "CI group")
    let groups = try await api.groups(month: latest).groups
    let group = try #require(groups.first { $0.name == "CI group" })
    let created = try await api.createAccount(
      NewAccount(name: "CI account", currency: "USD", startMonth: target, groupId: group.id))
    #expect(created.groupId == group.id)
    try await api.updateAccount(created.id, AccountUpdate(name: "CI renamed"))
    try await api.updateAccount(created.id, AccountUpdate(currency: "EUR"))

    var accounts = try await api.accounts()
    let order = groups.map(\.id)
    let moved = AccountOrdering.move(
      created.id, toGroup: nil, in: AccountOrdering.assignments(accounts: accounts, groupOrder: order), groupOrder: order)
    try await api.assignAccounts(moved)
    accounts = try await api.accounts()
    #expect(accounts.first { $0.id == created.id }?.groupId == nil)
    #expect(accounts.first { $0.id == created.id }?.name == "CI renamed")

    try await api.reorderGroups(order.reversed())
    try await api.reorderGroups(order)
    try await api.renameGroup(group.id, name: "CI group 2")

    // A duplicate name is a conflict with a stable reason.
    do {
      try await api.createGroup(name: "ci GROUP 2")
      Issue.record("duplicate group accepted")
    } catch {
      #expect(error.serverError?.reason == "group_name_exists")
    }

    // Saving the latest month with its own values changes nothing.
    let month = try await api.month(latest)
    let draft = MonthlyDraft(month: month, previous: nil)
    let resaved = try await api.saveMonth(latest, try draft.update().get())
    #expect(resaved.totalEurMinor == month.totalEurMinor)
    #expect(resaved.balances.count == month.balances.count)

    // A month in the future, then removed again.
    let future = try await api.saveMonth(
      target, MonthUpdate(balances: [Balance(accountId: created.id, amountMinor: "0")], rates: []))
    #expect(future.exists)
    try await api.deleteMonth(target)
    #expect(try await api.months().map(\.month).contains(target) == false)

    try await api.deleteAccount(created.id)
    try await api.deleteGroup(group.id)
    #expect(try await api.accounts().contains { $0.id == created.id } == false)
  }

  /// Income, major and recurring expense writes on an unused future month.
  @Test func entryWrites() async throws {
    let latest = try #require(try await api.months().map(\.month).max())
    let month = try #require(latest.adding(months: 30))
    let after = try #require(month.next)

    var income = EntryDraft(kind: .incomes, month: month, saved: nil)
    #expect(income.add(name: "CI salary", amount: "1 000,50", currency: "USD", to: nil) == nil)
    income.rates["USD"] = "1.1"
    try await api.saveEntries(.incomes, month, try income.update().get())
    let savedIncome = try #require(try await api.entryMonths(.incomes).first { $0.month == month })
    #expect(savedIncome.totalEurMinor == income.totalMinor)
    try await api.deleteEntries(.incomes, month)
    #expect(try await api.entryMonths(.incomes).contains { $0.month == month } == false)

    var expenses = EntryDraft(kind: .expenses, month: month, saved: nil)
    let home = try expenses.createGroup("Home").get()
    #expect(expenses.add(name: "Sofa", amount: "300", currency: "EUR", to: home) == nil)
    #expect(expenses.add(name: "Ticket", amount: "100", currency: "EUR", to: nil) == nil)
    try await api.saveEntries(.expenses, month, try expenses.update().get())
    let savedExpenses = try #require(try await api.entryMonths(.expenses).first { $0.month == month })
    let reloaded = EntryDraft(kind: .expenses, month: month, saved: savedExpenses)
    #expect(reloaded.groups.map(\.name) == ["Home"])
    #expect(reloaded.groups.first?.rows.map(\.name) == ["Sofa"])
    #expect(savedExpenses.groups?.first?.totalEurMinor == "30000")
    try await api.deleteEntries(.expenses, month)

    let before = try await api.recurringExpenses(after)
    var recurring = EntryDraft(kind: .recurringExpenses, month: month, saved: before)
    #expect(recurring.add(name: "CI internet", amount: "20", currency: "EUR", to: nil) == nil)
    try await api.saveEntries(.recurringExpenses, month, try recurring.update().get())
    let inherited = try await api.recurringExpenses(after)
    #expect(inherited.inheritedFrom == month)
    #expect(inherited.entries.contains { $0.name == "CI internet" })
    // "Delete" saves an empty list for the month; the later month inherits it.
    try await api.saveEntries(.recurringExpenses, month, EntriesUpdate(entries: [], groups: nil))
    #expect(try await api.recurringExpenses(after).entries.isEmpty)

    let rates = try await api.savedRates()
    #expect(rates.allSatisfy { $0.currency != "EUR" })
  }

  /// Backups, read-only preview, exports and a full import round trip.
  @Test func dataAndBackupRoutes() async throws {
    let created = try await api.createBackup()
    let status = try await api.backups()
    #expect(status.limit == 50)
    #expect(status.backups.contains { $0.id == created.id })
    #expect(created.created != nil)

    let preview = APIClient(origin: api.origin)
    await preview.setSnapshot(created.id)
    #expect(try await preview.months() == (try await api.months()))
    await #expect(throws: APIError.readOnlySnapshot) {
      try await preview.createGroup(name: "never")
    }

    let export = try await api.exportData()
    let snapshot = try TabularExport.Snapshot.decode(export)
    #expect(!snapshot.balances.isEmpty)
    let csv = String(decoding: try TabularExport.csv(snapshot), as: UTF8.self)
    #expect(csv.split(separator: "\r\n").count == snapshot.balances.count + 1)
    #expect(try TabularExport.excel(snapshot).count > 1000)

    guard case .success(let summary) = ImportFile.check(export) else {
      Issue.record("the server's own export must pass the client check")
      return
    }
    let accounts = try await api.accounts().count
    #expect(summary.accounts == accounts)
    try await api.importData(export)
    #expect(try await api.accounts().count == accounts)

    let update = try await api.updateStatus()
    #expect(update.enabled == false)
    await #expect(throws: APIError.self) { _ = try await api.checkForUpdate() }
  }
}
