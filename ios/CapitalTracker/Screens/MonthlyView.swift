import CapitalKit
import SwiftUI

/// Monthly balances: one field per account and one rate per foreign currency;
/// "Save month" replaces the month's balances as a whole
/// (web/js/monthly.js, monthly-actions.js).
struct MonthlyView: View {
  @Environment(AppModel.self) private var model

  @State private var data: MonthData?
  @State private var groups: GroupsResponse?
  @State private var original: MonthlyDraft?
  @State private var draft: MonthlyDraft?
  @State private var error: String?
  @State private var invalid: Set<MonthlyDraft.Field> = []
  @State private var saving = false
  @State private var loadingRates = false
  @State private var ratesStatus: String?
  @State private var confirmDelete = false
  @FocusState private var focus: MonthlyDraft.Field?

  private struct LoadKey: Equatable {
    var month: YearMonth
    var reload: Int
  }

  var body: some View {
    ScrollView {
      Group {
        if let data, let draft, let groups, data.month == model.month {
          content(data: data, groups: groups, draft: draft)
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
    .refreshable { if draft == original { await load() } }
    .task(id: LoadKey(month: model.month, reload: model.reloadToken)) { await load() }
    .onChange(of: draft) { _, new in model.hasUnsavedChanges = new != original }
    .onChange(of: model.discardToken) {
      draft = original
      invalid = []
    }
    .screenChrome("Monthly balances")
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        if case .balance = focus {
          Button {
            toggleMinus()
          } label: {
            Text(verbatim: "−").font(.title3.weight(.semibold))
          }
          .accessibilityLabel("Minus")
        }
        Spacer()
        Button("Done") { focus = nil }
      }
    }
    .confirmationDialog("Delete month", isPresented: $confirmDelete, titleVisibility: .visible) {
      Button("Delete", role: .destructive) { Task { await deleteMonth() } }
    } message: {
      Text(
        "Delete this month and ALL its saved balances and rates? This cannot be undone. Consider making a backup first.")
    }
  }

  // MARK: Layout

  @ViewBuilder
  private func content(data: MonthData, groups: GroupsResponse, draft: MonthlyDraft) -> some View {
    let editable = model.readOnlyReason == nil
    VStack(alignment: .leading, spacing: 0) {
      status(data: data, draft: draft)
      Rule().padding(.vertical, 20)

      HStack(alignment: .firstTextBaseline) {
        Text("Balance").font(.ledgerSerif(.title3))
        Spacer()
        Text(model.month.label()).font(.subheadline).foregroundStyle(Palette.muted)
      }
      Text(
        "You can save one balance now and fill in other accounts later. Empty means not entered; zero means exactly zero. Saving an earlier balance moves that account’s start month back."
      )
      .font(.footnote)
      .foregroundStyle(Palette.muted)
      .padding(.top, 6)
      CollapseAllButtons(keys: groupKeys(groups)).padding(.vertical, 8)

      ForEach(groups.groups) { group in
        groupSection(
          key: "g-\(group.id)", title: group.name, total: group.totalEurMinor,
          members: draft.accounts.filter { $0.groupId == group.id }, draft: draft, editable: editable)
      }
      groupSection(
        key: "ungrouped", title: String(localized: "Ungrouped"), total: groups.ungrouped.totalEurMinor,
        members: draft.accounts.filter { account in account.groupId == nil || !groups.groups.contains { $0.id == account.groupId } },
        draft: draft, editable: editable)

      Rule().padding(.vertical, 20)
      rates(draft: draft, editable: editable)

      Rule(weight: 2).padding(.top, 24).padding(.bottom, 12)
      Text("Only complete months have a reliable EUR total.").font(.footnote).foregroundStyle(Palette.muted)
      if let reason = model.readOnlyReason {
        Text(reason).font(.footnote).foregroundStyle(Palette.negative).padding(.top, 6)
      }
      HStack(spacing: 12) {
        Button("Delete month") { confirmDelete = true }
          .buttonStyle(LedgerButtonStyle(danger: true))
          .disabled(!data.exists || saving || !editable)
        Spacer()
        Button(saving ? "Saving…" : "Save month") { Task { await save() } }
          .buttonStyle(LedgerButtonStyle(primary: true))
          .disabled(draft.accounts.isEmpty || saving || loadingRates || !editable)
      }
      .padding(.top, 12)
    }
  }

  private func status(data: MonthData, draft: MonthlyDraft) -> some View {
    let total = draft.accounts.count
    let recorded = max(0, total - data.missingBalances.count)
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text("Month status").overline()
        StatusPill(complete: data.complete)
      }
      Text(missingText(data)).font(.subheadline).foregroundStyle(Palette.muted)
      if data.complete {
        Amount(minor: data.totalEurMinor).font(.ledgerSerif(.title))
      }
      HStack {
        Text("Accounts updated").font(.subheadline)
        Spacer()
        Text(verbatim: "\(recorded) / \(total)").font(.subheadline.weight(.semibold)).monospacedDigit()
      }
      .padding(.top, 8)
      ProgressView(value: Double(recorded), total: Double(max(total, 1)))
        .tint(Palette.text)
        .accessibilityLabel("Accounts updated")
      Text(
        data.missingBalances.isEmpty
          ? String(localized: "All account balances recorded")
          : String(localized: "\(data.missingBalances.count) accounts still need a balance")
      )
      .font(.footnote)
      .foregroundStyle(Palette.muted)
    }
  }

  private func missingText(_ data: MonthData) -> String {
    if data.complete { return String(localized: "Complete") }
    var parts: [String] = []
    if !data.missingBalances.isEmpty {
      parts.append(String(localized: "Missing balances") + ": \(data.missingBalances.count)")
    }
    if !data.missingRates.isEmpty {
      parts.append(String(localized: "Missing exchange rates") + ": " + data.missingRates.joined(separator: ", "))
    }
    return parts.isEmpty
      ? String(localized: "Enter every active balance and required rate to calculate the total.")
      : parts.joined(separator: " · ")
  }

  private func groupKeys(_ groups: GroupsResponse) -> [String] {
    groups.groups.map { "g-\($0.id)" } + ["ungrouped"]
  }

  @ViewBuilder
  private func groupSection(
    key: String, title: String, total: String?, members: [Account], draft: MonthlyDraft, editable: Bool
  ) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Rectangle().fill(Palette.line).frame(height: 1)
      GroupHeader(
        key: key, title: title, count: members.count, totalMinor: total, month: model.month,
        incomplete: !members.isEmpty && total == nil
      ) { EmptyView() }
      if !model.isCollapsed(key) {
        if members.isEmpty {
          Text("There are no active accounts for this month.")
            .font(.footnote)
            .foregroundStyle(Palette.muted)
            .padding(.bottom, 12)
        }
        ForEach(members) { account in
          BalanceRow(
            account: account, draft: $draft, invalid: invalid.contains(.balance(account.id)), editable: editable,
            focus: $focus)
        }
      }
    }
  }

  @ViewBuilder
  private func rates(draft: MonthlyDraft, editable: Bool) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text("Exchange rates").font(.ledgerSerif(.title3))
        Spacer()
        Text(verbatim: "EUR = 1").font(.subheadline).foregroundStyle(Palette.muted)
      }
      Text(
        "Enter rates manually or load the latest available rates on request, even for a past month. Loading replaces unsaved rates, including manual entries. Saving fixes each rate for that month; editing balances keeps the saved rates."
      )
      .font(.footnote)
      .foregroundStyle(Palette.muted)
      if draft.currencies.isEmpty {
        Text(verbatim: "EUR = 1").foregroundStyle(Palette.muted)
      } else {
        Button(loadingRates ? String(localized: "Loading…") : String(localized: "Load latest exchange rates")) {
          Task { await loadRates() }
        }
        .buttonStyle(LedgerButtonStyle())
        .disabled(!draft.canLoadRates || loadingRates || saving || !editable)
        if let ratesStatus {
          Text(ratesStatus).font(.footnote).foregroundStyle(Palette.muted)
        }
        ForEach(draft.currencies, id: \.self) { currency in
          RateRow(
            currency: currency, text: rateBinding(currency), saved: draft.isSaved(currency),
            invalid: invalid.contains(.rate(currency)), editable: editable, focus: $focus)
        }
      }
      Text("Use a dot or comma as the decimal separator.").font(.footnote).foregroundStyle(Palette.muted)
    }
  }

  private func rateBinding(_ currency: String) -> Binding<String> {
    Binding(
      get: { draft?.rates[currency] ?? "" },
      set: { value in
        draft?.rates[currency] = value
        invalid.remove(.rate(currency))
      })
  }

  // MARK: Actions

  private func load() async {
    guard let api = model.api else { return }
    let month = model.month
    do {
      async let current = api.month(month)
      async let previous: MonthData? =
        if let previous = month.previous { try await api.month(previous) } else { nil }
      async let groupData = api.groups(month: month, monthlyView: true)
      let (data, previousData, groups) = try await (current, previous, groupData)
      guard !Task.isCancelled, month == model.month else { return }
      let fresh = MonthlyDraft(month: data, previous: previousData)
      self.data = data
      self.groups = groups
      original = fresh
      draft = fresh
      invalid = []
      ratesStatus = nil
      error = nil
      model.hasUnsavedChanges = false
    } catch {
      guard !Task.isCancelled else { return }
      let failure = (error as? APIError) ?? .transport(String(describing: error))
      model.report(failure)
      self.error = Messages.text(for: failure)
    }
  }

  private func save() async {
    guard let draft else { return }
    switch draft.update() {
    case .failure(let failure):
      invalid = failure.fields
      let rateProblem = failure.fields.contains { if case .rate = $0 { true } else { false } }
      let balanceProblem = failure.fields.contains { if case .balance = $0 { true } else { false } }
      if balanceProblem {
        model.notify(
          String(
            localized:
              "Enter an amount with up to two decimal places. Use spaces for thousands and . or , for decimals."),
          error: true)
      } else if rateProblem {
        model.notify(String(localized: "Enter a positive exchange rate with up to eight decimal places."), error: true)
      }
    case .success(let update):
      let month = model.month
      saving = true
      defer { saving = false }
      do {
        let saved = try await model.call { api throws(APIError) in try await api.saveMonth(month, update) }
        model.hasUnsavedChanges = false
        original = draft
        await load()
        model.notify(
          saved.complete
            ? String(localized: "Month saved.")
            : String(localized: "Partial month saved. You can fill in the rest later."))
      } catch {
        model.notify(
          String(localized: "Unable to save. Your edits are still on this screen.") + " " + Messages.text(for: error),
          error: true)
      }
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
      invalid = invalid.filter { if case .rate = $0 { false } else { true } }
      ratesStatus = String(localized: "Rates for \(latest.date): updated \(count) fields. Save the month to keep them.")
    } catch {
      ratesStatus = String(localized: "Could not load rates. Check your connection or enter them manually.")
    }
  }

  private func deleteMonth() async {
    let month = model.month
    do {
      try await model.call { api throws(APIError) in try await api.deleteMonth(month) }
      let months = (try? await model.call { api throws(APIError) in try await api.months() }) ?? []
      model.hasUnsavedChanges = false
      original = draft
      model.select(months.map(\.month).max() ?? model.month)
      await load()
      model.notify(String(localized: "Month deleted."))
    } catch {
      model.notify(error)
    }
  }

  private func toggleMinus() {
    guard case .balance(let id) = focus, var text = draft?.balances[id] else {
      if case .balance(let id) = focus { draft?.balances[id] = "-" }
      return
    }
    if text.hasPrefix("-") { text.removeFirst() } else { text = "-" + text }
    draft?.balances[id] = text
  }
}

/// One account: last month, this month's field, the live change and "Use previous".
private struct BalanceRow: View {
  @Environment(AppModel.self) private var model
  var account: Account
  @Binding var draft: MonthlyDraft?
  var invalid: Bool
  var editable: Bool
  var focus: FocusState<MonthlyDraft.Field?>.Binding

  var body: some View {
    let previous = draft?.previousBalances[account.id]
    let change = draft?.change(for: account.id)
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Text(verbatim: account.name).font(.body.weight(.semibold))
        CurrencyTag(code: account.currency)
      }
      HStack(alignment: .firstTextBaseline) {
        Text("Last month").font(.caption).foregroundStyle(Palette.muted)
        Spacer()
        Amount(minor: previous, currency: account.currency).font(.subheadline)
      }
      HStack(spacing: 8) {
        AmountInput(
          prompt: "Enter balance",
          text: Binding(
            get: { draft?.balances[account.id] ?? "" },
            set: { draft?.balances[account.id] = $0 }),
          invalid: invalid
        )
        .focused(focus, equals: .balance(account.id))
        .disabled(!editable)
        .accessibilityLabel(Text(verbatim: account.name + ", " + String(localized: "This month")))
        Button("Use previous") { draft?.usePrevious(account.id) }
          .buttonStyle(LedgerButtonStyle(compact: true))
          .disabled(previous == nil || !editable)
          .accessibilityLabel(Text(verbatim: String(localized: "Use previous") + " — " + account.name))
      }
      HStack(alignment: .firstTextBaseline) {
        Text("Change").font(.caption).foregroundStyle(Palette.muted)
        Spacer()
        Amount(minor: change, currency: account.currency, signed: true)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(DashboardOverview.trend(of: change).color)
      }
    }
    .padding(.vertical, 12)
    .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
  }
}

/// "EUR → USD" with the rate field; saved rates are read-only.
private struct RateRow: View {
  var currency: String
  @Binding var text: String
  var saved: Bool
  var invalid: Bool
  var editable: Bool
  var focus: FocusState<MonthlyDraft.Field?>.Binding

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: "EUR → \(currency)").font(.body.weight(.semibold))
        Text(verbatim: String(localized: "1 EUR equals…") + " \(currency)").font(.caption).foregroundStyle(
          Palette.muted)
      }
      Spacer()
      TextField("Enter rate", text: $text)
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.trailing)
        .monospacedDigit()
        .frame(maxWidth: 160)
        .ledgerField(invalid: invalid)
        .focused(focus, equals: .rate(currency))
        .disabled(saved || !editable)
        .foregroundStyle(saved ? Palette.muted : Palette.text)
        .accessibilityLabel(Text(verbatim: "EUR → \(currency)"))
        .accessibilityHint(saved ? Text("Saved monthly exchange rates cannot be changed.") : Text(""))
    }
    .padding(.vertical, 6)
  }
}

/// A money field; masked while amounts are hidden.
struct AmountInput: View {
  @Environment(AppModel.self) private var model
  var prompt: LocalizedStringKey
  @Binding var text: String
  var invalid = false

  var body: some View {
    Group {
      if model.amountsHidden {
        SecureField(prompt, text: $text)
      } else {
        TextField(prompt, text: $text)
      }
    }
    .keyboardType(.decimalPad)
    .monospacedDigit()
    .autocorrectionDisabled()
    .ledgerField(invalid: invalid)
  }
}

/// "Collapse all" and "Expand all" for the visible groups.
struct CollapseAllButtons: View {
  @Environment(AppModel.self) private var model
  var keys: [String]

  var body: some View {
    HStack(spacing: 16) {
      Button("Collapse all") { withAnimation(.snappy) { model.setCollapsed(keys, true) } }
      Button("Expand all") { withAnimation(.snappy) { model.setCollapsed(keys, false) } }
    }
    .font(.footnote.weight(.semibold))
    .foregroundStyle(Palette.text)
  }
}
