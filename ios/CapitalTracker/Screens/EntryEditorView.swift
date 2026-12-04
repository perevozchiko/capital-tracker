import CapitalKit
import SwiftUI

/// Income, major expenses and recurring expenses: a draft list for the
/// selected month with shared rates per currency, an exact EUR total, groups
/// for expenses and the history chart. "Save" replaces the month's list.
struct EntryEditorView: View {
  @Environment(AppModel.self) private var model
  var kind: EntryKind

  @State private var original: EntryDraft?
  @State private var draft: EntryDraft?
  @State private var savedMonth: EntryMonth?
  @State private var history = HistorySeries([])
  @State private var error: String?
  @State private var saving = false
  @State private var loadingRates = false
  @State private var ratesStatus: String?
  @State private var confirmDelete = false
  @State private var editing: EntryDraft.Row?
  @State private var groupSheet: GroupSheet?
  @State private var deleteGroup: EntryDraft.Group?

  // The add form.
  @State private var name = ""
  @State private var amount = ""
  @State private var currency = "EUR"
  @State private var targetGroup: EntryDraft.Group.ID?
  @State private var formError: String?
  @FocusState private var focus: Field?

  private enum Field: Hashable { case name, amount, rate(String) }

  enum GroupSheet: Identifiable {
    case create
    case rename(EntryDraft.Group)
    var id: String {
      switch self {
      case .create: "create"
      case .rename(let group): group.id.uuidString
      }
    }
  }

  private struct LoadKey: Equatable {
    var month: YearMonth
    var reload: Int
  }

  private var texts: EntryTexts { EntryTexts(kind) }
  private var editable: Bool { model.readOnlyReason == nil && !saving }
  private var dirty: Bool { draft != original }

  var body: some View {
    ScrollView {
      Group {
        if let draft, draft.month == model.month {
          content(draft)
        } else if let error {
          ErrorState(message: error) { Task { await load() } }
        } else {
          ProgressView().frame(maxWidth: .infinity, minHeight: 240)
        }
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 16)
      .frame(maxWidth: 720)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .background(Palette.background)
    .foregroundStyle(Palette.text)
    .refreshable { if !dirty { await load() } }
    .task(id: LoadKey(month: model.month, reload: model.reloadToken)) { await load() }
    .onChange(of: draft) { model.hasUnsavedChanges = dirty }
    .onChange(of: model.discardToken) { draft = original }
    .screenChrome(texts.navigation)
    .navigationBarBackButtonHidden(kind == .recurringExpenses && dirty)
    .toolbar {
      if kind == .recurringExpenses && dirty {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            model.navigate { model.morePath.removeLast() }
          } label: {
            Image(systemName: "chevron.left")
          }
          .accessibilityLabel("Back")
        }
      }
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { focus = nil }
      }
    }
    .confirmationDialog(texts.delete, isPresented: $confirmDelete, titleVisibility: .visible) {
      Button("Delete", role: .destructive) { Task { await deleteMonth() } }
    } message: {
      Text(texts.confirmDelete)
    }
    .confirmationDialog(
      "Delete group",
      isPresented: Binding(get: { deleteGroup != nil }, set: { if !$0 { deleteGroup = nil } }),
      titleVisibility: .visible, presenting: deleteGroup
    ) { group in
      Button("Delete", role: .destructive) { draft?.deleteGroup(group.id) }
    } message: { _ in
      Text("Delete this group? Its expenses will move to Ungrouped. Save the month to keep this change.")
    }
    .sheet(item: $editing) { row in
      EditEntrySheet(kind: kind, row: row, month: model.month) { name, amount in
        guard var current = draft else { return nil }
        if let error = current.edit(row.id, name: name, amount: amount) { return texts.message(for: error) }
        draft = current
        return nil
      }
    }
    .sheet(item: $groupSheet) { sheet in
      EntryGroupSheet(group: { if case .rename(let g) = sheet { g } else { nil } }()) { name in
        guard var current = draft else { return nil }
        switch sheet {
        case .create:
          switch current.createGroup(name) {
          case .success(let id):
            targetGroup = id
          case .failure(let error):
            return texts.message(for: error)
          }
        case .rename(let group):
          if let error = current.renameGroup(group.id, to: name) { return texts.message(for: error) }
        }
        draft = current
        return nil
      }
    }
  }

  // MARK: Layout

  @ViewBuilder
  private func content(_ draft: EntryDraft) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      // A backup preview hides the add form, like the web app.
      if model.readOnlyReason == nil {
        addForm(draft)
        Rule().padding(.vertical, 20)
      }
      editor(draft)
      Rule().padding(.vertical, 20)
      VStack(alignment: .leading, spacing: 10) {
        Text(texts.history).font(.ledgerSerif(.title3))
        HistoryChart(series: history, title: texts.history, emptyText: texts.historyEmpty)
      }
    }
  }

  private func addForm(_ draft: EntryDraft) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(texts.add).font(.ledgerSerif(.title3))
      Text(texts.addHelp).font(.footnote).foregroundStyle(Palette.muted)
      LabeledField(label: "Name") {
        TextField("", text: $name, prompt: Text(texts.namePlaceholder))
          .focused($focus, equals: .name)
          .submitLabel(.next)
          .onSubmit { focus = .amount }
          .onChange(of: name) { _, value in if value.count > 100 { name = String(value.prefix(100)) } }
          .ledgerField()
          .accessibilityIdentifier("entry.name")
      }
      HStack(alignment: .bottom, spacing: 12) {
        LabeledField(label: texts.amount) {
          AmountInput(prompt: "", text: $amount, invalid: formError != nil)
            .focused($focus, equals: .amount)
            .accessibilityIdentifier("entry.amount")
        }
        LabeledField(label: "Currency") {
          Picker("Currency", selection: $currency) {
            ForEach(Money.currencies, id: \.self) { Text(verbatim: $0).tag($0) }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .frame(minHeight: 44)
        }
        .fixedSize()
      }
      if kind.hasGroups {
        LabeledField(label: "Group") {
          Picker("Group", selection: $targetGroup) {
            ForEach(draft.groups) { Text(verbatim: $0.name).tag(Optional($0.id)) }
            Text("Ungrouped").tag(EntryDraft.Group.ID?.none)
          }
          .labelsHidden()
          .pickerStyle(.menu)
        }
      }
      if let formError {
        Text(formError).font(.footnote).foregroundStyle(Palette.negative)
      }
      Button(texts.add) { addRow() }
        .buttonStyle(LedgerButtonStyle(primary: true))
        .disabled(!editable)
    }
  }

  @ViewBuilder
  private func editor(_ draft: EntryDraft) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(texts.editor).font(.ledgerSerif(.title3))
        Spacer()
        if kind.hasGroups {
          Button("+ New group") { groupSheet = .create }
            .font(.subheadline.weight(.semibold))
            .disabled(!editable)
        }
      }
      Text(texts.help).font(.footnote).foregroundStyle(Palette.muted)
      if let inherited = savedMonth?.inheritedFrom {
        Text("Copied from \(inherited.description). Save to keep a separate list for this month.")
          .font(.footnote.weight(.semibold))
          .padding(10)
          .frame(maxWidth: .infinity, alignment: .leading)
          .overlay(Rectangle().stroke(Palette.borderStrong, lineWidth: 1))
      }
      if draft.isEmpty {
        Text(texts.listEmpty).font(.footnote).foregroundStyle(Palette.muted).padding(.vertical, 8)
      }
      if kind.hasGroups {
        ForEach(Array(draft.groups.enumerated()), id: \.element.id) { index, group in
          groupBlock(group, index: index, count: draft.groups.count, draft: draft)
        }
        ungroupedBlock(draft)
      } else {
        VStack(spacing: 0) {
          ForEach(Array(draft.ungrouped.enumerated()), id: \.element.id) { index, row in
            entryRow(row, index: index, count: draft.ungrouped.count, draft: draft)
          }
        }
      }
      if !draft.usedCurrencies.isEmpty { rates(draft) }
      HStack(alignment: .firstTextBaseline) {
        Text(texts.total).font(.headline)
        Spacer()
        Amount(minor: draft.totalMinor).font(.ledgerSerif(.title2))
      }
      .padding(.top, 12)
      if let reason = model.readOnlyReason {
        Text(reason).font(.footnote).foregroundStyle(Palette.negative)
      }
      HStack(spacing: 12) {
        Button(texts.delete) { confirmDelete = true }
          .buttonStyle(LedgerButtonStyle(danger: true))
          .disabled(!canDelete || !editable)
        Spacer()
        Button(saving ? String(localized: "Saving…") : String(localized: texts.saveKey)) { Task { await save() } }
          .buttonStyle(LedgerButtonStyle(primary: true))
          .disabled(!editable || loadingRates)
      }
      .padding(.top, 8)
    }
  }

  private var canDelete: Bool {
    kind == .recurringExpenses ? !(savedMonth?.entries.isEmpty ?? true) : savedMonth != nil
  }

  private func groupBlock(_ group: EntryDraft.Group, index: Int, count: Int, draft: EntryDraft) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Rectangle().fill(Palette.line).frame(height: 1)
      EntryGroupHeader(
        title: group.name, count: group.rows.count, kind: kind, totalMinor: draft.subtotal(group),
        collapsed: model.isCollapsed(collapseKey(group.name))
      ) {
        model.setCollapsed([collapseKey(group.name)], !model.isCollapsed(collapseKey(group.name)))
      } menu: {
        if editable {
          Menu {
            Button("Move up", systemImage: "arrow.up") { self.draft?.stepGroup(group.id, by: -1) }
              .disabled(index == 0)
            Button("Move down", systemImage: "arrow.down") { self.draft?.stepGroup(group.id, by: 1) }
              .disabled(index == count - 1)
            Button("Rename", systemImage: "pencil") { groupSheet = .rename(group) }
            Button("Delete", systemImage: "trash", role: .destructive) { deleteGroup = group }
          } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
          }
          .accessibilityLabel("Group actions")
        }
      }
      if !model.isCollapsed(collapseKey(group.name)) {
        if group.rows.isEmpty {
          Text(texts.dropHere).font(.footnote).foregroundStyle(Palette.muted).padding(.bottom, 10)
        }
        ForEach(Array(group.rows.enumerated()), id: \.element.id) { index, row in
          entryRow(row, index: index, count: group.rows.count, draft: draft)
        }
      }
    }
  }

  private func ungroupedBlock(_ draft: EntryDraft) -> some View {
    let key = collapseKey("")
    return VStack(alignment: .leading, spacing: 0) {
      Rectangle().fill(Palette.line).frame(height: 1)
      EntryGroupHeader(
        title: String(localized: "Ungrouped"), count: draft.ungrouped.count, kind: kind,
        totalMinor: draft.ungroupedSubtotal, collapsed: model.isCollapsed(key)
      ) {
        model.setCollapsed([key], !model.isCollapsed(key))
      } menu: {
        EmptyView()
      }
      if !model.isCollapsed(key) {
        if draft.ungrouped.isEmpty {
          Text(texts.dropHere).font(.footnote).foregroundStyle(Palette.muted).padding(.bottom, 10)
        }
        ForEach(Array(draft.ungrouped.enumerated()), id: \.element.id) { index, row in
          entryRow(row, index: index, count: draft.ungrouped.count, draft: draft)
        }
      }
    }
  }

  /// Collapsed state of expense groups, by name like the web app.
  private func collapseKey(_ name: String) -> String { "\(kind.rawValue):\(name)" }

  private func entryRow(_ row: EntryDraft.Row, index: Int, count: Int, draft: EntryDraft) -> some View {
    HStack(alignment: .center, spacing: 10) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
          Text(verbatim: row.name).font(.body.weight(.semibold)).lineLimit(2)
          CurrencyTag(code: row.currency)
        }
        Amount(minor: row.amountMinor, currency: row.currency).font(.subheadline).foregroundStyle(Palette.muted)
      }
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 2) {
        Amount(minor: draft.eurMinor(row)).font(.body.weight(.semibold))
        Text("Total EUR").font(.caption2).foregroundStyle(Palette.muted)
      }
      if editable {
        Menu {
          rowActions(row, index: index, count: count, draft: draft)
        } label: {
          Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(texts.actions)
      }
    }
    .padding(.vertical, 10)
    .contentShape(Rectangle())
    .onTapGesture { if editable { editing = row } }
    .contextMenu { if editable { rowActions(row, index: index, count: count, draft: draft) } }
    .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    .accessibilityElement(children: .combine)
    .accessibilityAction(named: texts.edit) { if editable { editing = row } }
  }

  @ViewBuilder
  private func rowActions(_ row: EntryDraft.Row, index: Int, count: Int, draft: EntryDraft) -> some View {
    Button(texts.edit, systemImage: "pencil") { editing = row }
    if kind.hasGroups {
      Menu("Move to group", systemImage: "folder") {
        ForEach(draft.groups) { group in
          Button(group.name) { self.draft?.move(row.id, to: group.id) }
            .disabled(draft.group(of: row.id) == group.id)
        }
        Button("Ungrouped") { self.draft?.move(row.id, to: nil) }
          .disabled(draft.group(of: row.id) == nil)
      }
      Button("Move up", systemImage: "arrow.up") { self.draft?.step(row.id, by: -1) }
        .disabled(index == 0)
      Button("Move down", systemImage: "arrow.down") { self.draft?.step(row.id, by: 1) }
        .disabled(index == count - 1)
    }
    Button(texts.remove, systemImage: "trash", role: .destructive) { self.draft?.remove(row.id) }
  }

  private func rates(_ draft: EntryDraft) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Exchange rates").font(.headline).padding(.top, 12)
      Text(texts.sharedRatesHelp).font(.footnote).foregroundStyle(Palette.muted)
      ForEach(draft.usedCurrencies, id: \.self) { currency in
        HStack {
          Text(verbatim: "1 EUR = … \(currency)").font(.subheadline.weight(.semibold))
          Spacer()
          TextField(
            "Enter rate",
            text: Binding(get: { self.draft?.rates[currency] ?? "" }, set: { self.draft?.rates[currency] = $0 })
          )
          .keyboardType(.decimalPad)
          .multilineTextAlignment(.trailing)
          .monospacedDigit()
          .frame(maxWidth: 160)
          .ledgerField(invalid: draft.isRateInvalid(currency))
          .focused($focus, equals: .rate(currency))
          .disabled(!editable)
          .accessibilityLabel(Text(verbatim: "1 EUR = … \(currency)"))
        }
      }
      Button(loadingRates ? String(localized: "Loading…") : String(localized: "Load latest exchange rates")) {
        Task { await loadRates() }
      }
      .buttonStyle(LedgerButtonStyle())
      .disabled(loadingRates || !editable)
      if let ratesStatus {
        Text(ratesStatus).font(.footnote).foregroundStyle(Palette.muted)
      }
    }
  }

  // MARK: Actions

  private func addRow() {
    guard var current = draft else { return }
    let group = kind.hasGroups ? targetGroup : nil
    if let error = current.add(name: name, amount: amount, currency: currency, to: group) {
      formError = texts.message(for: error)
      return
    }
    draft = current
    formError = nil
    name = ""
    amount = ""
    currency = "EUR"
    focus = .name
  }

  private func load() async {
    guard let api = model.api else { return }
    let month = model.month
    do {
      let months = try await api.entryMonths(kind)
      let saved: EntryMonth? =
        kind == .recurringExpenses
        ? try await api.recurringExpenses(month) : months.first { $0.month == month }
      guard !Task.isCancelled, month == model.month else { return }
      history = HistorySeries(months.map { (month: $0.month, minor: $0.totalEurMinor) })
      savedMonth = saved
      let fresh = EntryDraft(kind: kind, month: month, saved: saved)
      original = fresh
      draft = fresh
      if let target = targetGroup, !fresh.groups.contains(where: { $0.id == target }) { targetGroup = nil }
      ratesStatus = nil
      formError = nil
      error = nil
      model.hasUnsavedChanges = false
    } catch {
      guard !Task.isCancelled else { return }
      model.report(error)
      self.error = Messages.text(for: error)
    }
  }

  private func save() async {
    guard let draft else { return }
    switch draft.update() {
    case .failure(let failure):
      model.notify(texts.message(for: failure), error: true)
    case .success(let update):
      let month = model.month
      saving = true
      defer { saving = false }
      do {
        try await model.call { api throws(APIError) in try await api.saveEntries(kind, month, update) }
        original = draft
        model.hasUnsavedChanges = false
        await load()
        model.notify(String(localized: texts.savedKey))
      } catch {
        model.notify(
          String(localized: "Unable to save. Your edits are still on this screen.") + " " + Messages.text(for: error),
          error: true)
      }
    }
  }

  private func deleteMonth() async {
    let month = model.month
    do {
      try await model.call { api throws(APIError) in
        if kind == .recurringExpenses {
          // Deleting recurring expenses saves an empty list for this month.
          try await api.saveEntries(kind, month, EntriesUpdate(entries: [], groups: nil))
        } else {
          try await api.deleteEntries(kind, month)
        }
      }
      model.hasUnsavedChanges = false
      await load()
      model.notify(String(localized: texts.deletedKey))
    } catch {
      model.notify(error)
    }
  }

  private func loadRates() async {
    let month = model.month
    loadingRates = true
    defer { loadingRates = false }
    ratesStatus = String(localized: "Loading…")
    do {
      let latest = try await model.call { api throws(APIError) in try await api.latestRates(for: month) }
      guard month == model.month else { return }
      let count = draft?.apply(latest.rates) ?? 0
      ratesStatus = String(localized: "Rates for \(latest.date): updated \(count) fields. Save the month to keep them.")
    } catch {
      ratesStatus = String(localized: "Could not load rates. Check your connection or enter them manually.")
    }
  }
}

/// Header of an expense group: name, count, EUR subtotal and actions.
private struct EntryGroupHeader<Menu: View>: View {
  var title: String
  var count: Int
  var kind: EntryKind
  var totalMinor: String?
  var collapsed: Bool
  var toggle: () -> Void
  @ViewBuilder var menu: Menu

  var body: some View {
    HStack(spacing: 10) {
      Button(action: { withAnimation(.snappy) { toggle() } }) {
        HStack(spacing: 8) {
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .rotationEffect(.degrees(collapsed ? 0 : 90))
            .foregroundStyle(Palette.muted)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.ledgerSerif(.headline))
            Text(count == 1 ? String(localized: "1 expense") : String(localized: "\(count) expenses"))
              .font(.caption)
              .foregroundStyle(Palette.muted)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue(collapsed ? Text("Collapsed") : Text("Expanded"))
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        Amount(minor: totalMinor).font(.ledgerSerif(.headline))
        Text("Subtotal in EUR").font(.caption2).foregroundStyle(Palette.muted)
      }
      menu
    }
    .padding(.vertical, 8)
  }
}

private struct EditEntrySheet: View {
  var kind: EntryKind
  var row: EntryDraft.Row
  var month: YearMonth
  var submit: (String, String) async -> String?

  @State private var name: String
  @State private var amount: String

  init(kind: EntryKind, row: EntryDraft.Row, month: YearMonth, submit: @escaping (String, String) async -> String?) {
    self.kind = kind
    self.row = row
    self.month = month
    self.submit = submit
    _name = State(initialValue: row.name)
    _amount = State(initialValue: Money.inputText(row.amountMinor))
  }

  var body: some View {
    let texts = EntryTexts(kind)
    FormSheet(title: String(localized: texts.editTitleKey), help: texts.editHelp(month)) {
      await submit(name, amount)
    } fields: {
      NameField(label: "Name", text: $name)
      LabeledContent {
        AmountInput(prompt: "", text: $amount)
      } label: {
        Text(verbatim: String(localized: texts.amountKey) + " · " + row.currency)
      }
    }
  }
}

private struct EntryGroupSheet: View {
  var group: EntryDraft.Group?
  var submit: (String) async -> String?
  @State private var name: String

  init(group: EntryDraft.Group?, submit: @escaping (String) async -> String?) {
    self.group = group
    self.submit = submit
    _name = State(initialValue: group?.name ?? "")
  }

  var body: some View {
    FormSheet(
      title: group == nil ? String(localized: "New group") : String(localized: "Rename group"),
      canSubmit: !name.trimmingCharacters(in: .whitespaces).isEmpty
    ) {
      await submit(name)
    } fields: {
      NameField(label: "Group name", text: $name)
    }
  }
}

/// The texts that differ between income, major and recurring expenses
/// (web/js/i18n/en.js).
struct EntryTexts {
  var kind: EntryKind
  init(_ kind: EntryKind) { self.kind = kind }

  private func pick(_ income: String.LocalizationValue, _ expense: String.LocalizationValue, _ recurring: String.LocalizationValue)
    -> String
  {
    switch kind {
    case .incomes: String(localized: income)
    case .expenses: String(localized: expense)
    case .recurringExpenses: String(localized: recurring)
    }
  }

  private func key(_ text: String) -> LocalizedStringKey { LocalizedStringKey(text) }

  var navigation: LocalizedStringKey { key(pick("Income", "Major expenses", "Recurring expenses")) }
  var add: LocalizedStringKey { key(pick("Add income", "Add expense", "Add recurring expense")) }
  var addHelp: LocalizedStringKey {
    key(
      pick(
        "Enter a name, amount and currency to add income for the selected month.",
        "Enter a name, amount and currency to add an expense for the selected month.",
        "Enter a name, amount and currency to add a recurring expense for the selected month."))
  }
  var namePlaceholder: LocalizedStringKey {
    key(pick("e.g. Salary or insurance refund", "e.g. Car, holiday or home renovation", "e.g. Rent, internet or subscriptions"))
  }
  var amountKey: String.LocalizationValue {
    switch kind {
    case .incomes: "Income"
    case .expenses: "Expense"
    case .recurringExpenses: "Recurring expense"
    }
  }
  var amount: LocalizedStringKey { key(String(localized: amountKey)) }
  var editor: LocalizedStringKey {
    key(pick("Monthly income", "Major expenses for the month", "Recurring expenses for the month"))
  }
  var help: LocalizedStringKey {
    key(
      pick(
        "Edit an income name or amount and save the month to keep your changes. Other months stay unchanged. Each exchange rate applies to all income in that currency.",
        "Edit an expense name or amount and save the month to keep your changes. Other months stay unchanged. Each exchange rate applies to all expenses in that currency.",
        "New months start with the last saved list. Add, edit or remove entries and save this month. Earlier months stay unchanged."
      ))
  }
  var listEmpty: LocalizedStringKey {
    key(
      pick(
        "No income added for this month yet.", "No expenses added for this month yet.",
        "No recurring expenses added for this month yet."))
  }
  var dropHere: LocalizedStringKey { key(pick("", "Drop expenses here.", "Drop recurring expenses here.")) }
  var sharedRatesHelp: LocalizedStringKey {
    key(
      pick(
        "One exchange rate per currency for all income entries in this month.",
        "One exchange rate per currency for all expense entries in this month.",
        "One exchange rate per currency for all recurring expense entries in this month."))
  }
  var total: LocalizedStringKey { key(String(localized: "Monthly total in EUR")) }
  var saveKey: String.LocalizationValue {
    switch kind {
    case .incomes: "Save income"
    case .expenses: "Save expense"
    case .recurringExpenses: "Save recurring expense"
    }
  }
  var savedKey: String.LocalizationValue {
    switch kind {
    case .incomes: "Income saved."
    case .expenses: "Expense saved."
    case .recurringExpenses: "Recurring expense saved."
    }
  }
  var deletedKey: String.LocalizationValue {
    switch kind {
    case .incomes: "Income deleted."
    case .expenses: "Expense deleted."
    case .recurringExpenses: "Recurring expense deleted."
    }
  }
  var delete: LocalizedStringKey { key(pick("Delete income", "Delete expense", "Delete recurring expense")) }
  var confirmDelete: LocalizedStringKey {
    key(
      pick(
        "Delete all income notes and their rates for the selected month?",
        "Delete all expense notes and their rates for the selected month?",
        "Delete all recurring expense notes and their rates for the selected month?"))
  }
  var history: LocalizedStringKey {
    key(pick("Income history in EUR", "Expense history in EUR", "Recurring expense history in EUR"))
  }
  var historyEmpty: LocalizedStringKey {
    key(
      pick(
        "Save monthly income to see how it changes in EUR.", "Save monthly expenses to see how they change in EUR.",
        "Save monthly recurring expenses to see how they change in EUR."))
  }
  var edit: LocalizedStringKey { key(String(localized: editTitleKey)) }
  var editTitleKey: String.LocalizationValue {
    switch kind {
    case .incomes: "Edit income"
    case .expenses: "Edit expense"
    case .recurringExpenses: "Edit recurring expense"
    }
  }
  var remove: LocalizedStringKey { key(pick("Remove income", "Remove expense", "Remove recurring expense")) }
  var actions: LocalizedStringKey { key(pick("Actions", "Expense actions", "Recurring expense actions")) }

  func editHelp(_ month: YearMonth) -> LocalizedStringKey {
    kind == .recurringExpenses
      ? "Changes apply to \(month.label()) and following months without a saved list. Earlier months stay unchanged. Save the month after editing."
      : "Changes apply only to \(month.label()). Save the month after editing."
  }

  func message(for error: EntryDraft.EditError) -> String {
    switch error {
    case .emptyName: String(localized: "Please enter a name.")
    case .invalidAmount:
      String(
        localized: "Enter an amount with up to two decimal places. Use spaces for thousands and . or , for decimals.")
    case .negativeAmount:
      pick(
        "Income must be zero or positive.", "Expense must be zero or positive.",
        "Recurring expense must be zero or positive.")
    case .duplicateGroup: String(localized: "A group with that name already exists.")
    case .invalidRate: String(localized: "Enter a positive exchange rate with up to eight decimal places.")
    }
  }
}
