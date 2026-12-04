import CapitalKit
import SwiftUI

/// Accounts in their groups, Ungrouped and Archive, with every action of the
/// web app's account and group menus (web/js/accounts.js, account-actions.js).
/// Changes are saved immediately.
struct AccountsView: View {
  @Environment(AppModel.self) private var model

  @State private var accounts: [Account] = []
  @State private var groups: GroupsResponse?
  @State private var balances: [Int64: String] = [:]
  @State private var months: [YearMonth] = []
  @State private var currencies: [String] = Money.currencies
  @State private var error: String?
  @State private var sheet: Sheet?
  @State private var deleteAccount: Account?
  @State private var deleteGroup: AccountGroup?
  @State private var editMode: EditMode = .inactive

  enum Sheet: Identifiable {
    case add, newGroup
    case rename(Account), currency(Account), archive(Account), restore(Account)
    case renameGroup(AccountGroup)

    var id: String {
      switch self {
      case .add: "add"
      case .newGroup: "newGroup"
      case .rename(let a): "rename-\(a.id)"
      case .currency(let a): "currency-\(a.id)"
      case .archive(let a): "archive-\(a.id)"
      case .restore(let a): "restore-\(a.id)"
      case .renameGroup(let g): "group-\(g.id)"
      }
    }
  }

  private struct LoadKey: Equatable {
    var month: YearMonth
    var reload: Int
  }

  private var editable: Bool { model.readOnlyReason == nil }

  var body: some View {
    Group {
      if let groups {
        list(groups)
      } else if let error {
        ScrollView { ErrorState(message: error) { Task { await load() } }.padding(20) }
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .background(Palette.background)
    .foregroundStyle(Palette.text)
    .task(id: LoadKey(month: model.month, reload: model.reloadToken)) { await load() }
    .screenChrome("Accounts")
    .toolbar {
      ToolbarItem(placement: .bottomBar) {
        Menu {
          Button("Add account", systemImage: "plus") { sheet = .add }
          Button("New group", systemImage: "folder.badge.plus") { sheet = .newGroup }
        } label: {
          Label("Add", systemImage: "plus")
        }
        .disabled(!editable)
      }
      ToolbarSpacer(.flexible, placement: .bottomBar)
      ToolbarItem(placement: .bottomBar) {
        Button(editMode.isEditing ? "Done" : "Reorder") {
          withAnimation { editMode = editMode.isEditing ? .inactive : .active }
        }
        .disabled(!editable)
      }
    }
    .environment(\.editMode, $editMode)
    .sheet(item: $sheet) { sheet in sheetView(sheet) }
    .confirmationDialog(
      "Delete account?", isPresented: present($deleteAccount), titleVisibility: .visible, presenting: deleteAccount
    ) { account in
      Button("Delete", role: .destructive) {
        Task {
          await mutate(String(localized: "Account deleted.")) { api throws(APIError) in
            try await api.deleteAccount(account.id)
          }
        }
      }
    } message: { _ in
      Text("Delete this account? Only accounts without recorded balances can be deleted.")
    }
    .confirmationDialog(
      "Delete group", isPresented: present($deleteGroup), titleVisibility: .visible, presenting: deleteGroup
    ) { group in
      Button("Delete", role: .destructive) {
        Task {
          await mutate(String(localized: "Group deleted.")) { api throws(APIError) in try await api.deleteGroup(group.id) }
        }
      }
    } message: { _ in
      Text("Delete this group? The accounts will move to Ungrouped. No account, balance or history will be deleted.")
    }
  }

  // MARK: List

  private func list(_ groups: GroupsResponse) -> some View {
    let known = Set(groups.groups.map(\.id))
    let active = accounts.filter { !$0.isArchived }
    let archived = accounts.filter(\.isArchived)
    return List {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline) {
            Text("Your accounts").font(.ledgerSerif(.title3))
            Spacer()
            Text(accountCount(accounts.count)).font(.subheadline).foregroundStyle(Palette.muted)
          }
          Text("One currency per account. Changes to recorded currency are not permitted.")
            .font(.footnote)
            .foregroundStyle(Palette.muted)
          CollapseAllButtons(
            keys: groups.groups.map { "g-\($0.id)" } + ["ungrouped", "archive"]
          )
          .padding(.top, 4)
        }
        .listRowBackground(Palette.background)
      }
      if accounts.isEmpty {
        Section {
          VStack(alignment: .leading, spacing: 10) {
            Text("Welcome to Capital Tracker").font(.ledgerSerif(.title3))
            Text("Track your money by entering account balances once a month. Create your first account to begin.")
              .foregroundStyle(Palette.muted)
            Button("+ Add account") { sheet = .add }
              .buttonStyle(LedgerButtonStyle(primary: true))
              .disabled(!editable)
          }
          .listRowBackground(Palette.background)
        }
      }
      ForEach(Array(groups.groups.enumerated()), id: \.element.id) { index, group in
        accountSection(
          key: "g-\(group.id)", title: group.name, group: group.id, total: group.totalEurMinor,
          members: active.filter { $0.groupId == group.id }
        ) {
          groupMenu(group, index: index, count: groups.groups.count)
        }
      }
      accountSection(
        key: "ungrouped", title: String(localized: "Ungrouped"), group: nil, total: groups.ungrouped.totalEurMinor,
        members: active.filter { $0.groupId == nil || !known.contains($0.groupId!) }
      ) { EmptyView() }
      archiveSection(total: groups.archive.totalEurMinor, members: archived)
    }
    .listStyle(.insetGrouped)
    .scrollContentBackground(.hidden)
    .refreshable { await load() }
  }

  @ViewBuilder
  private func accountSection(
    key: String, title: String, group: Int64?, total: String?, members: [Account],
    @ViewBuilder menu: () -> some View
  ) -> some View {
    Section {
      if !model.isCollapsed(key) {
        if members.isEmpty {
          Text("Drop accounts here").font(.footnote).foregroundStyle(Palette.muted)
            .listRowBackground(Palette.raised)
        }
        ForEach(Array(members.enumerated()), id: \.element.id) { index, account in
          row(account, index: index, count: members.count)
        }
        .onMove { source, destination in
          let items = AccountOrdering.assignments(accounts: accounts, groupOrder: groupOrder)
          let reordered = AccountOrdering.reorder(
            group: group, from: source, to: destination, in: items, members: members.map(\.id))
          Task { await saveAssignments(reordered) }
        }
        .moveDisabled(!editable)
      }
    } header: {
      GroupHeader(
        key: key, title: title, count: members.count, totalMinor: total, month: model.month, incomplete: total == nil,
        actions: menu)
    }
  }

  @ViewBuilder
  private func archiveSection(total: String?, members: [Account]) -> some View {
    Section {
      if !model.isCollapsed("archive") {
        if members.isEmpty {
          Text("Archived accounts appear here.").font(.footnote).foregroundStyle(Palette.muted)
            .listRowBackground(Palette.raised)
        }
        ForEach(Array(members.enumerated()), id: \.element.id) { index, account in
          row(account, index: index, count: members.count)
        }
        .moveDisabled(true)
      }
    } header: {
      GroupHeader(
        key: "archive", title: String(localized: "Archive"), count: members.count, totalMinor: total,
        month: model.month, incomplete: total == nil
      ) { EmptyView() }
    }
  }

  private func row(_ account: Account, index: Int, count: Int) -> some View {
    AccountRow(account: account, balance: balances[account.id], month: model.month)
      .listRowBackground(Palette.raised)
      .contextMenu { accountActions(account, index: index, count: count) }
      .swipeActions(edge: .trailing) {
        if editable {
          Button("Delete", role: .destructive) { deleteAccount = account }
          if account.isArchived {
            Button("Restore") { sheet = .restore(account) }.tint(Palette.muted)
          } else {
            Button("Archive") { sheet = .archive(account) }.tint(Palette.muted)
          }
        }
      }
      .swipeActions(edge: .leading) {
        Button("History") { model.morePath.append(.accountHistory(account.id)) }.tint(Palette.borderStrong)
      }
  }

  @ViewBuilder
  private func accountActions(_ account: Account, index: Int, count: Int) -> some View {
    Button("History", systemImage: "clock") { model.morePath.append(.accountHistory(account.id)) }
    if editable {
      Button("Rename", systemImage: "pencil") { sheet = .rename(account) }
      Button("Change currency", systemImage: "dollarsign.circle") { sheet = .currency(account) }
      if !account.isArchived {
        Menu("Move to group", systemImage: "folder") {
          ForEach(groups?.groups ?? []) { group in
            Button(group.name) { Task { await move(account, to: group.id) } }
              .disabled(account.groupId == group.id)
          }
          Button("Ungrouped") { Task { await move(account, to: nil) } }
            .disabled(account.groupId == nil)
        }
        Button("Move up", systemImage: "arrow.up") { Task { await step(account, by: -1) } }
          .disabled(index == 0)
        Button("Move down", systemImage: "arrow.down") { Task { await step(account, by: 1) } }
          .disabled(index == count - 1)
        Button("Archive", systemImage: "archivebox") { sheet = .archive(account) }
      } else {
        Button("Restore", systemImage: "arrow.uturn.backward") { sheet = .restore(account) }
      }
      Button("Delete", systemImage: "trash", role: .destructive) { deleteAccount = account }
    }
  }

  @ViewBuilder
  private func groupMenu(_ group: AccountGroup, index: Int, count: Int) -> some View {
    if editable {
      Menu {
        Button("Move up", systemImage: "arrow.up") { Task { await stepGroup(group, by: -1) } }
          .disabled(index == 0)
        Button("Move down", systemImage: "arrow.down") { Task { await stepGroup(group, by: 1) } }
          .disabled(index == count - 1)
        Button("Rename", systemImage: "pencil") { sheet = .renameGroup(group) }
        Button("Delete", systemImage: "trash", role: .destructive) { deleteGroup = group }
      } label: {
        Image(systemName: "ellipsis")
          .frame(width: 32, height: 32)
          .contentShape(Rectangle())
      }
      .accessibilityLabel("Group actions")
      .foregroundStyle(Palette.text)
    }
  }

  // MARK: Sheets

  @ViewBuilder
  private func sheetView(_ sheet: Sheet) -> some View {
    switch sheet {
    case .add:
      AddAccountSheet(
        currencies: currencies, groups: groups?.groups ?? [], defaultStart: defaultStartMonth
      ) { account in
        await submit(String(localized: "Account created.")) { api throws(APIError) in
          try await api.createAccount(account)
        }
      }
    case .newGroup, .renameGroup:
      GroupNameSheet(group: { if case .renameGroup(let g) = sheet { g } else { nil } }()) { id, name in
        await submit(String(localized: "Group saved.")) { api throws(APIError) in
          if let id { try await api.renameGroup(id, name: name) } else { try await api.createGroup(name: name) }
        }
      }
    case .rename(let account):
      RenameAccountSheet(account: account) { name in
        await submit(String(localized: "Account updated.")) { api throws(APIError) in
          try await api.updateAccount(account.id, AccountUpdate(name: name))
        }
      }
    case .currency(let account):
      CurrencySheet(account: account, currencies: currencies) { currency in
        await submit(String(localized: "Account updated.")) { api throws(APIError) in
          try await api.updateAccount(account.id, AccountUpdate(currency: currency))
        }
      }
    case .archive(let account):
      ArchiveSheet(account: account, restore: false, initial: nextAfterLatest) { month in
        await submit(String(localized: "Account archived.")) { api throws(APIError) in
          try await api.archiveAccount(account.id, from: month)
        }
      }
    case .restore(let account):
      ArchiveSheet(account: account, restore: true, initial: nextAfterLatest) { month in
        await submit(String(localized: "Account restored.")) { api throws(APIError) in
          try await api.restoreAccount(account.id, from: month)
        }
      }
    }
  }

  /// The month after the latest saved month (or after the selected month).
  private var nextAfterLatest: YearMonth {
    let latest = months.max() ?? model.month
    return latest.next ?? latest
  }

  /// Like the web app: after the latest saved month when the selected month is
  /// already saved or earlier, otherwise the selected month.
  private var defaultStartMonth: YearMonth {
    if let latest = months.max(), model.month <= latest { return latest.next ?? latest }
    return model.month
  }

  // MARK: Actions

  private var groupOrder: [Int64] { groups?.groups.map(\.id) ?? [] }

  private func load() async {
    guard let api = model.api else { return }
    let month = model.month
    do {
      async let accountList = api.accounts()
      async let groupData = api.groups(month: month)
      async let monthData = api.month(month)
      async let monthList = api.months()
      async let currencyList: [String]? = try? await api.currencies()
      let (accounts, groups, data, months, currencies) = try await (
        accountList, groupData, monthData, monthList, currencyList
      )
      guard !Task.isCancelled, month == model.month else { return }
      self.accounts = accounts
      self.groups = groups
      balances = Dictionary(data.balances.map { ($0.accountId, $0.amountMinor) }, uniquingKeysWith: { a, _ in a })
      self.months = months.map(\.month)
      if let currencies, !currencies.isEmpty { self.currencies = currencies }
      error = nil
    } catch {
      guard !Task.isCancelled else { return }
      let failure = (error as? APIError) ?? .transport(String(describing: error))
      model.report(failure)
      self.error = Messages.text(for: failure)
    }
  }

  /// For sheets: returns the error to show inside the sheet.
  private func submit(_ success: String, _ operation: (APIClient) async throws(APIError) -> Void) async -> String? {
    do {
      try await model.call(operation)
      await load()
      model.notify(success)
      return nil
    } catch {
      return Messages.text(for: error)
    }
  }

  private func mutate(_ success: String?, _ operation: (APIClient) async throws(APIError) -> Void) async {
    do {
      try await model.call(operation)
      if let success { model.notify(success) }
    } catch {
      model.notify(error)
    }
    await load()
  }

  private func saveAssignments(_ items: [AccountAssignment]) async {
    await mutate(nil) { api throws(APIError) in try await api.assignAccounts(items) }
  }

  private func move(_ account: Account, to group: Int64?) async {
    let items = AccountOrdering.assignments(accounts: accounts, groupOrder: groupOrder)
    await saveAssignments(AccountOrdering.move(account.id, toGroup: group, in: items, groupOrder: groupOrder))
  }

  private func step(_ account: Account, by offset: Int) async {
    let items = AccountOrdering.assignments(accounts: accounts, groupOrder: groupOrder)
    guard let moved = AccountOrdering.step(account.id, by: offset, in: items) else { return }
    await saveAssignments(moved)
  }

  private func stepGroup(_ group: AccountGroup, by offset: Int) async {
    guard let order = AccountOrdering.stepGroup(group.id, by: offset, in: groupOrder) else { return }
    await mutate(nil) { api throws(APIError) in try await api.reorderGroups(order) }
  }

  private func present<T>(_ binding: Binding<T?>) -> Binding<Bool> {
    Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } })
  }
}

/// Mark, name, currency, period and the balance of the selected month.
private struct AccountRow: View {
  var account: Account
  var balance: String?
  var month: YearMonth

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      Text(verbatim: Money.mark(for: account.currency))
        .font(.ledgerSerif(.headline))
        .frame(width: 32, height: 32)
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Palette.border, lineWidth: 1))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(verbatim: account.name).font(.body.weight(.semibold))
          CurrencyTag(code: account.currency)
        }
        Text(period).font(.caption).foregroundStyle(Palette.muted)
      }
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 2) {
        Amount(minor: balance, currency: account.currency).font(.subheadline.weight(.semibold))
        Text(month.label(short: true)).font(.caption2).foregroundStyle(Palette.muted)
      }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }

  private var period: String {
    let start = String(localized: "Start month") + ": " + account.startMonth.label()
    if let archived = account.archivedFromMonth {
      return start + " · " + String(localized: "Archived") + " " + archived.label()
    }
    return start + " · " + String(localized: "Active")
  }
}

// MARK: - Sheets

private struct AddAccountSheet: View {
  var currencies: [String]
  var groups: [AccountGroup]
  var submit: (NewAccount) async -> String?

  @State private var name = ""
  @State private var currency = "EUR"
  @State private var group: Int64?
  @State private var start: YearMonth

  init(
    currencies: [String], groups: [AccountGroup], defaultStart: YearMonth, submit: @escaping (NewAccount) async -> String?
  ) {
    self.currencies = currencies
    self.groups = groups
    self.submit = submit
    _start = State(initialValue: defaultStart)
  }

  var body: some View {
    FormSheet(
      title: String(localized: "Add account"),
      help: "One currency per account. Changes to recorded currency are not permitted.",
      confirmLabel: "Create account",
      canSubmit: !name.trimmingCharacters(in: .whitespaces).isEmpty
    ) {
      await submit(NewAccount(name: name, currency: currency, startMonth: start, groupId: group))
    } fields: {
      NameField(label: "Account name", placeholder: "e.g. Main Bank", text: $name)
      Picker("Currency", selection: $currency) {
        ForEach(currencies, id: \.self) { Text(verbatim: $0).tag($0) }
      }
      Picker("Group", selection: $group) {
        Text("Ungrouped").tag(Int64?.none)
        ForEach(groups) { Text(verbatim: $0.name).tag(Optional($0.id)) }
      }
      LabeledContent("Start month") { MonthField(selection: $start) }
    }
  }
}

private struct GroupNameSheet: View {
  var group: AccountGroup?
  var submit: (Int64?, String) async -> String?
  @State private var name: String

  init(group: AccountGroup?, submit: @escaping (Int64?, String) async -> String?) {
    self.group = group
    self.submit = submit
    _name = State(initialValue: group?.name ?? "")
  }

  var body: some View {
    FormSheet(
      title: group == nil ? String(localized: "New group") : String(localized: "Rename group"),
      help: "Give each group a distinct name (for example, Savings, Investments or Loans).",
      canSubmit: !name.trimmingCharacters(in: .whitespaces).isEmpty
    ) {
      await submit(group?.id, name)
    } fields: {
      NameField(label: "Group name", text: $name)
    }
  }
}

private struct RenameAccountSheet: View {
  var account: Account
  var submit: (String) async -> String?
  @State private var name: String

  init(account: Account, submit: @escaping (String) async -> String?) {
    self.account = account
    self.submit = submit
    _name = State(initialValue: account.name)
  }

  var body: some View {
    FormSheet(
      title: String(localized: "Rename") + " · " + account.name,
      canSubmit: !name.trimmingCharacters(in: .whitespaces).isEmpty
    ) {
      await submit(name)
    } fields: {
      NameField(label: "Account name", text: $name)
    }
  }
}

private struct CurrencySheet: View {
  var account: Account
  var currencies: [String]
  var submit: (String) async -> String?
  @State private var currency: String

  init(account: Account, currencies: [String], submit: @escaping (String) async -> String?) {
    self.account = account
    self.currencies = currencies
    self.submit = submit
    _currency = State(initialValue: account.currency)
  }

  var body: some View {
    FormSheet(
      title: String(localized: "Change currency") + " · " + account.name,
      help: "One currency per account. Changes to recorded currency are not permitted.",
      canSubmit: currency != account.currency
    ) {
      await submit(currency)
    } fields: {
      Picker("Currency", selection: $currency) {
        ForEach(currencies, id: \.self) { Text(verbatim: $0).tag($0) }
      }
    }
  }
}

private struct ArchiveSheet: View {
  var account: Account
  var restore: Bool
  var submit: (YearMonth) async -> String?
  @State private var month: YearMonth

  init(account: Account, restore: Bool, initial: YearMonth, submit: @escaping (YearMonth) async -> String?) {
    self.account = account
    self.restore = restore
    self.submit = submit
    _month = State(initialValue: initial)
  }

  var body: some View {
    FormSheet(
      title: (restore ? String(localized: "Restore") : String(localized: "Archive")) + " · " + account.name,
      help: restore
        ? "Restoration creates a new active period and never rewrites past months."
        : "Archiving requires a saved zero balance in the latest recorded month and preserves all history. Enter the first month the account should be excluded from totals."
    ) {
      await submit(month)
    } fields: {
      LabeledContent(restore ? "First restored month" : "First excluded month") { MonthField(selection: $month) }
    }
  }
}

// MARK: - History

/// "Month — balance" for one account across every saved month.
struct AccountHistoryView: View {
  @Environment(AppModel.self) private var model
  var accountID: Int64

  @State private var account: Account?
  @State private var rows: [(month: YearMonth, minor: String)]?
  @State private var error: String?

  var body: some View {
    List {
      Section {
        Text("Archived account balances remain visible here.")
          .font(.footnote)
          .foregroundStyle(Palette.muted)
          .listRowBackground(Palette.background)
      }
      if let rows {
        Section {
          if rows.isEmpty {
            Text("No recorded balances.").foregroundStyle(Palette.muted)
          }
          ForEach(rows, id: \.month) { row in
            HStack {
              Text(row.month.label())
              Spacer()
              Amount(minor: row.minor, currency: account?.currency ?? "EUR").font(.body.weight(.semibold))
            }
          }
        }
        .listRowBackground(Palette.raised)
      } else if let error {
        ErrorState(message: error) { Task { await load() } }.listRowBackground(Palette.background)
      } else {
        ProgressView().frame(maxWidth: .infinity).listRowBackground(Palette.background)
      }
    }
    .scrollContentBackground(.hidden)
    .background(Palette.background)
    .screenChrome("Balance history", showsMonth: false)
    .navigationTitle(Text(verbatim: (account?.name ?? "") + " · " + String(localized: "Balance history")))
    .task(id: model.reloadToken) { await load() }
  }

  private func load() async {
    guard let api = model.api else { return }
    do {
      let accounts = try await api.accounts()
      account = accounts.first { $0.id == accountID }
      let months = try await api.months().map(\.month)
      // A few requests at a time keeps long histories quick without flooding the server.
      var found: [YearMonth: String] = [:]
      for chunk in stride(from: 0, to: months.count, by: 6).map({ Array(months[$0..<min($0 + 6, months.count)]) }) {
        try await withThrowingTaskGroup(of: (YearMonth, String?).self) { group in
          for month in chunk {
            group.addTask {
              let data = try await api.month(month)
              return (month, data.balances.first { $0.accountId == accountID }?.amountMinor)
            }
          }
          for try await (month, minor) in group {
            if let minor { found[month] = minor }
          }
        }
      }
      rows = found.sorted { $0.key < $1.key }.map { (month: $0.key, minor: $0.value) }
      error = nil
    } catch {
      let failure = (error as? APIError) ?? .transport(String(describing: error))
      model.report(failure)
      self.error = Messages.text(for: failure)
    }
  }
}
