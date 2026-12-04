import CapitalKit
import SwiftUI

/// Five tabs as in the mobile web app. Switching tabs, months or screens goes
/// through the model, which asks before discarding an unsaved draft.
struct MainView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    TabView(selection: Binding(get: { model.tab }, set: { model.select($0) })) {
      Tab("Home", systemImage: "house", value: AppModel.Tab.home) {
        NavigationStack { DashboardView() }
      }
      Tab("Balances", systemImage: "calendar", value: AppModel.Tab.balances) {
        NavigationStack { MonthlyView() }
      }
      Tab("Income", systemImage: "arrow.down.circle", value: AppModel.Tab.income) {
        NavigationStack { EntryEditorView(kind: .incomes) }
      }
      Tab("Expenses", systemImage: "arrow.up.circle", value: AppModel.Tab.expenses) {
        NavigationStack { EntryEditorView(kind: .expenses) }
      }
      Tab("More", systemImage: "ellipsis", value: AppModel.Tab.more) {
        NavigationStack(path: $model.morePath) {
          MoreView()
            .navigationDestination(for: AppModel.MoreDestination.self) { destination in
              switch destination {
              case .accounts:
                AccountsView()
              case .accountHistory(let id):
                AccountHistoryView(accountID: id)
              case .recurringExpenses:
                EntryEditorView(kind: .recurringExpenses)
              case .fxRates:
                FXRatesView()
              case .settings:
                SettingsView()
              }
            }
        }
      }
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      VStack(spacing: 0) {
        if let snapshot = model.snapshot { BackupBanner(backup: snapshot) }
        if let since = model.offlineSince { OfflineBanner(since: since) }
      }
    }
    .confirmationDialog(
      "Discard unsaved changes?",
      isPresented: Binding(get: { model.pendingNavigation != nil }, set: { if !$0 { model.keepEditing() } }),
      titleVisibility: .visible
    ) {
      Button("Discard changes", role: .destructive) { model.discardAndContinue() }
      Button("Keep editing", role: .cancel) { model.keepEditing() }
    } message: {
      Text("You have unsaved edits. Discard them?")
    }
  }
}

/// Accounts, recurring expenses, FX rates and settings.
struct MoreView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    List {
      Section {
        row("Accounts", systemImage: "building.columns", .accounts)
        row("Recurring expenses", systemImage: "arrow.triangle.2.circlepath", .recurringExpenses)
        row("FX Rates", systemImage: "chart.line.uptrend.xyaxis", .fxRates)
        row("Settings", systemImage: "gearshape", .settings)
      }
    }
    .scrollContentBackground(.hidden)
    .background(Palette.background)
    .screenChrome("More", showsMonth: false)
  }

  private func row(_ title: LocalizedStringKey, systemImage: String, _ destination: AppModel.MoreDestination)
    -> some View
  {
    Button {
      model.open(destination)
    } label: {
      HStack {
        Label(title, systemImage: systemImage)
        Spacer()
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
      }
      .contentShape(Rectangle())
    }
    .foregroundStyle(Palette.text)
    .listRowBackground(Palette.raised)
  }
}

/// A screen that later stages of docs/IOS_SPEC.md fill in. The web app on the
/// same server already offers it.
struct LaterStageView: View {
  var title: LocalizedStringKey

  var body: some View {
    ContentUnavailableView {
      Label(title, systemImage: "hammer")
    } description: {
      Text("This screen arrives in a later version of the app. Use the web app for it until then.")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.background)
  }
}

/// "Archive · read only" while a backup is viewed.
struct BackupBanner: View {
  @Environment(AppModel.self) private var model
  var backup: BackupInfo

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(verbatim: String(localized: "Archive · read only") + (backup.created.map { " · " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""))
        .font(.subheadline.weight(.bold))
      Text("You are viewing an older copy. Your current data is safe. Browse any section, then return when you are ready.")
        .font(.caption)
      Button("Return to current data") { model.returnToCurrentData() }
        .buttonStyle(LedgerButtonStyle(primary: true, compact: true))
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.surface2)
    .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 2) }
    .foregroundStyle(Palette.text)
  }
}

/// "Offline · data from {time}" while cached answers are shown.
struct OfflineBanner: View {
  var since: Date

  var body: some View {
    Label {
      Text(verbatim: String(localized: "Offline") + " · " + String(localized: "data from") + " "
        + since.formatted(date: .abbreviated, time: .shortened))
    } icon: {
      Image(systemName: "wifi.slash")
    }
    .font(.footnote.weight(.semibold))
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.surface2)
    .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    .foregroundStyle(Palette.text)
    .accessibilityElement(children: .combine)
  }
}
