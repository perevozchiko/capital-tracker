import CapitalKit
import SwiftUI

/// Home: the family total for the selected month, its change, the three money
/// flows, the month review and money by account group (web/js/dashboard.js).
struct DashboardView: View {
  @Environment(AppModel.self) private var model
  @State private var overview: DashboardOverview?
  @State private var history = HistorySeries([])
  @State private var error: String?

  private struct LoadKey: Equatable {
    var month: YearMonth
    var reload: Int
  }

  var body: some View {
    ScrollView {
      Group {
        if let overview, overview.month == model.month {
          DashboardContent(overview: overview, history: history)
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
    .background(Palette.background)
    .foregroundStyle(Palette.text)
    .refreshable { await load() }
    .task(id: LoadKey(month: model.month, reload: model.reloadToken)) { await load() }
    .screenChrome("Dashboard")
  }

  private func load() async {
    guard let api = model.api else { return }
    let month = model.month
    do {
      async let dashboard = api.dashboard(month: month, columns: 1)
      // Group subtotals are optional on the page, as in the web app.
      async let groups: GroupsResponse? = try? await api.groups(month: month)
      async let accounts = api.accounts()
      async let incomes = api.incomes()
      async let expenses = api.expenses()
      async let recurring = api.recurringExpenseTotals()
      async let capital = api.capitalHistory()
      let result = try await DashboardOverview(
        month: month, dashboard: dashboard, groups: groups, accounts: accounts, incomes: incomes,
        expenses: expenses, recurringExpenses: recurring)
      let points = try await capital.points
      guard !Task.isCancelled, month == model.month else { return }
      history = HistorySeries(points.map { (month: $0.month, minor: $0.complete ? $0.totalEurMinor : nil) })
      overview = result
      error = nil
    } catch {
      guard !Task.isCancelled else { return }
      let failure = (error as? APIError) ?? .transport(String(describing: error))
      model.report(failure)
      self.error = Messages.text(for: failure)
    }
  }
}

private struct DashboardContent: View {
  @Environment(AppModel.self) private var model
  var overview: DashboardOverview
  var history: HistorySeries
  @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 44
  @ScaledMetric(relativeTo: .title) private var changeSize: CGFloat = 28

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if !overview.hasAccounts { welcome.padding(.bottom, 24) }
      total
      Rule().padding(.vertical, 20)
      change
      Rule().padding(.vertical, 20)
      flows
      Rule().padding(.vertical, 20)
      review
      Rule().padding(.vertical, 20)
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text("Family balance over time").font(.ledgerSerif(.title3))
          Spacer()
          Text("Month-end balances in EUR").font(.footnote).foregroundStyle(Palette.muted)
        }
        HistoryChart(
          series: history, title: "Balance history",
          emptyText: "Complete two months to see how your family balance changes.")
      }
      if !overview.groups.isEmpty {
        Rule().padding(.vertical, 20)
        groups
      }
      Rule(weight: 2).padding(.top, 24).padding(.bottom, 16)
      footer
    }
  }

  // MARK: Sections

  private var welcome: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Welcome to Capital Tracker").font(.ledgerSerif(.title2))
      Text("Track your money by entering account balances once a month. Create your first account to begin.")
        .foregroundStyle(Palette.muted)
      Button("+ Add account") { model.open(.accounts) }
        .buttonStyle(LedgerButtonStyle(primary: true))
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(Rectangle().stroke(Palette.border, lineWidth: 1))
  }

  private var total: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Total family balance").overline()
      Amount(minor: overview.totalMinor)
        .font(.system(size: heroSize, weight: .bold, design: .serif))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.top, 8)
        .padding(.bottom, 12)
      HStack(spacing: 8) {
        StatusPill(complete: overview.allComplete)
        Text(overview.month.label()).foregroundStyle(Palette.muted)
      }
      .font(.subheadline)
      VStack(spacing: 8) {
        PastRow(title: "Previous month", minor: overview.previousTotalMinor)
        PastRow(title: "This month", minor: overview.totalMinor)
      }
      .padding(.top, 16)
    }
    .accessibilityElement(children: .combine)
  }

  private var change: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Monthly change").overline()
      Text(verbatim: changeText)
        .font(.system(size: changeSize, weight: .bold, design: .serif))
        .monospacedDigit()
        .foregroundStyle(overview.changeTrend.color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
      Group {
        if overview.changeMinor != nil, let previous = overview.previousMonth {
          Text(
            "compared with previous month: \(previous.label()) · \(model.display(overview.previousTotalMinor))")
        } else {
          Text("Previous month is incomplete or missing")
        }
      }
      .font(.subheadline)
      .foregroundStyle(Palette.muted)
      Text("Balance change is not the same as monthly spending.")
        .font(.footnote)
        .foregroundStyle(Palette.muted)
    }
    .accessibilityElement(children: .combine)
  }

  private var changeText: String {
    guard let delta = overview.changeMinor else { return "—" }
    let amount = model.display(delta, signed: true)
    guard let bp = overview.changePercentBp else { return amount }
    return amount + " (" + signedPercent(bp) + ")"
  }

  private var flows: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(overview.flows.enumerated()), id: \.element.id) { index, flow in
        if index > 0 { Rectangle().fill(Palette.border).frame(height: 1) }
        FlowRow(flow: flow, month: overview.month)
      }
    }
  }

  private var review: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(overview.allComplete ? "Month completed" : "Month not yet complete")
          .font(.ledgerSerif(.title3))
        Spacer()
        StatusPill(good: overview.allComplete, text: "\(overview.completedSections) of 4 sections complete")
      }
      Text(reviewHelp).font(.footnote).foregroundStyle(Palette.muted)
      VStack(spacing: 0) {
        ForEach(overview.sections) { state in
          Button {
            model.open(state.section)
          } label: {
            HStack(spacing: 10) {
              Rectangle()
                .fill(state.saved ? Palette.positive : Color.clear)
                .overlay(Rectangle().stroke(state.saved ? Palette.positive : Palette.muted, lineWidth: 1.5))
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)
              Text(state.section.title)
              Spacer()
              StatusPill(good: state.saved, text: state.saved ? "Saved" : "Needs saving")
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          Rectangle().fill(Palette.border).frame(height: 1)
        }
      }
    }
  }

  private var reviewHelp: LocalizedStringKey {
    overview.allComplete
      ? "Balances are complete and every income and expense section has been saved for this month."
      : "Complete balances and save Income, Major expenses and Recurring expenses for this month. An empty list saved as zero counts as reviewed."
  }

  private var groups: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Money by account group").font(.ledgerSerif(.title3))
          Text("Subtotal in EUR").font(.footnote).foregroundStyle(Palette.muted)
        }
        Spacer()
        Button("Accounts →") { model.open(.accounts) }
          .font(.subheadline.weight(.semibold))
      }
      .padding(.bottom, 4)
      ForEach(overview.groups) { group in
        Button {
          model.open(.accounts)
        } label: {
          HStack(alignment: .lastTextBaseline, spacing: 6) {
            Group {
              if let name = group.name { Text(verbatim: name) } else { Text("Ungrouped") }
            }
            .lineLimit(2)
            DottedLeader()
            Amount(minor: group.totalMinor)
              .font(.ledgerSerif(.title3))
          }
          .padding(.vertical, 11)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(overview.allComplete ? "Month completed" : "Month not yet complete").font(.headline)
      Text(reviewHelp).font(.footnote).foregroundStyle(Palette.muted)
      Button {
        model.open(overview.nextSection)
      } label: {
        Text("\(Text(overview.nextSection.title)) →").frame(maxWidth: .infinity)
      }
      .buttonStyle(LedgerButtonStyle(primary: true))
    }
  }
}

/// "Previous month ……… €1 234.00" under the total.
private struct PastRow: View {
  var title: LocalizedStringKey
  var minor: String?

  var body: some View {
    HStack {
      Text(title).foregroundStyle(Palette.muted)
      Spacer()
      Amount(minor: minor).font(.body.weight(.semibold))
    }
    .font(.subheadline)
  }
}

/// Income, major or recurring expenses: total and change to the previous month.
private struct FlowRow: View {
  @Environment(AppModel.self) private var model
  var flow: DashboardOverview.Flow
  var month: YearMonth

  var body: some View {
    Button {
      model.open(flow.section)
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text(flow.section.title).font(.subheadline.weight(.semibold))
          Spacer()
          Text(verbatim: "→").foregroundStyle(Palette.muted).accessibilityHidden(true)
        }
        Amount(minor: flow.totalMinor).font(.ledgerSerif(.title2))
        comparison.font(.subheadline)
        Text(period).font(.footnote).foregroundStyle(Palette.muted)
      }
      .padding(.vertical, 14)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder private var comparison: some View {
    switch flow.comparison {
    case .notSaved:
      Text("Not saved for this month").foregroundStyle(Palette.muted)
    case .noPrevious:
      Text("Save both months to compare").foregroundStyle(Palette.muted)
    case .change(let change):
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: changeText(change)).monospacedDigit().foregroundStyle(change.trend.color)
        switch change.fromZero {
        case .grew:
          Text("Previous month: €0.00 · percentage unavailable").font(.footnote).foregroundStyle(Palette.muted)
        case .unchanged:
          Text("No change from zero").font(.footnote).foregroundStyle(Palette.muted)
        case nil:
          EmptyView()
        }
      }
    }
  }

  private func changeText(_ change: DashboardOverview.Flow.Change) -> String {
    let delta = BigInt(change.deltaMinor) ?? .zero
    let arrow = delta.isZero ? "→" : delta.isNegative ? "↓" : "↑"
    var text = arrow + " " + model.display(change.deltaMinor, signed: true)
    if let bp = change.percentBp { text += " (" + signedPercent(bp) + ")" }
    return text
  }

  private var period: String {
    guard case .change(let change) = flow.comparison else { return month.label() }
    return month.label() + " · " + String(localized: "compared with previous month") + " "
      + change.previousMonth.label(short: true)
  }
}

/// The dotted guide between a name and its amount, as in a printed ledger.
private struct DottedLeader: View {
  var body: some View {
    GeometryReader { proxy in
      Path { path in
        path.move(to: CGPoint(x: 0, y: proxy.size.height - 1))
        path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height - 1))
      }
      .stroke(Palette.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
    }
    .frame(minWidth: 12, maxHeight: 4)
    .accessibilityHidden(true)
  }
}

/// A failed load with the reason and a retry button.
struct ErrorState: View {
  var message: String
  var retry: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(message).foregroundStyle(Palette.negative)
      Button("Retry", action: retry).buttonStyle(LedgerButtonStyle())
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 24)
  }
}

/// "+1.23%" for gains, "-1.23%" for losses, as on the dashboard.
func signedPercent(_ basisPoints: String) -> String {
  let text = Money.percent(basisPoints: basisPoints)
  guard let value = BigInt(basisPoints), value > .zero else { return text }
  return "+" + text
}

extension DashboardOverview.Section {
  var title: LocalizedStringKey {
    switch self {
    case .monthly: "Monthly balances"
    case .incomes: "Income"
    case .expenses: "Major expenses"
    case .recurringExpenses: "Recurring expenses"
    }
  }
}
