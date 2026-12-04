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
        NavigationStack {
          LaterStageView(title: "Monthly balances").screenChrome("Monthly balances")
        }
      }
      Tab("Income", systemImage: "arrow.down.circle", value: AppModel.Tab.income) {
        NavigationStack { LaterStageView(title: "Income").screenChrome("Income") }
      }
      Tab("Expenses", systemImage: "arrow.up.circle", value: AppModel.Tab.expenses) {
        NavigationStack { LaterStageView(title: "Major expenses").screenChrome("Major expenses") }
      }
      Tab("More", systemImage: "ellipsis", value: AppModel.Tab.more) {
        NavigationStack(path: $model.morePath) {
          MoreView()
            .navigationDestination(for: AppModel.MoreDestination.self) { destination in
              switch destination {
              case .accounts:
                LaterStageView(title: "Accounts").screenChrome("Accounts")
              case .recurringExpenses:
                LaterStageView(title: "Recurring expenses").screenChrome("Recurring expenses")
              case .fxRates:
                LaterStageView(title: "FX Rates").screenChrome("FX Rates", showsMonth: false)
              case .settings:
                SettingsView()
              }
            }
        }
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
