import CapitalKit
import Charts
import SwiftUI

/// Saved monthly exchange rates per currency with their history
/// (web/js/fx-rates.js). Identical quotes from different sections show once.
struct FXRatesView: View {
  @Environment(AppModel.self) private var model
  @State private var quotes: [SavedRate]?
  @State private var error: String?
  @State private var period: Period = .all

  enum Period: Hashable, CaseIterable, Identifiable {
    case all, year, sixMonths
    var id: Self { self }
    var label: LocalizedStringKey {
      switch self {
      case .all: "All time"
      case .year: "1 year"
      case .sixMonths: "6 months"
      }
    }
    var months: Int? {
      switch self {
      case .all: nil
      case .year: 12
      case .sixMonths: 6
      }
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 8) {
          Text(
            "Saved monthly exchange rates relative to EUR. Identical quotes from different entries are shown once."
          )
          .font(.footnote)
          .foregroundStyle(Palette.muted)
          Text("Base currency: EUR · 1 EUR = 1 EUR").font(.subheadline.weight(.semibold))
          Picker("Chart period", selection: $period) {
            ForEach(Period.allCases) { Text($0.label).tag($0) }
          }
          .pickerStyle(.segmented)
          .padding(.top, 4)
        }
        if let quotes {
          let currencies = quotes.map(\.currency).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
          if currencies.isEmpty {
            Text(
              "No exchange rates saved yet. Save a non-EUR entry in Monthly balances, Income or Expenses to start a chart."
            )
            .foregroundStyle(Palette.muted)
            .padding(.top, 24)
          }
          ForEach(currencies, id: \.self) { currency in
            Rule().padding(.vertical, 20)
            CurrencyCard(
              currency: currency, quotes: quotes.filter { $0.currency == currency }, period: period, month: model.month)
          }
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
    .task(id: model.reloadToken) { await load() }
    .screenChrome("FX Rates")
  }

  private func load() async {
    do {
      let saved = try await model.call { api throws(APIError) in try await api.savedRates() }
      var seen = Set<String>()
      quotes = saved.filter { seen.insert("\($0.currency)|\($0.month)|\($0.rate)").inserted }
        .sorted { a, b in
          if a.currency != b.currency { return a.currency < b.currency }
          if a.month != b.month { return a.month < b.month }
          return (Money.scaledRate(a.rate) ?? .zero) < (Money.scaledRate(b.rate) ?? .zero)
        }
      error = nil
    } catch {
      self.error = Messages.text(for: error)
    }
  }
}

private struct CurrencyCard: View {
  var currency: String
  var quotes: [SavedRate]
  var period: FXRatesView.Period
  var month: YearMonth

  @ScaledMetric(relativeTo: .title) private var rateSize: CGFloat = 26
  @State private var selection: Int?

  var body: some View {
    let latest = quotes.last!.month
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: "EUR / \(currency)").font(.ledgerSerif(.title3))
        Spacer()
        CurrencyTag(code: currency)
      }
      Text(verbatim: String(localized: "Latest saved") + " · " + latest.label())
        .font(.footnote)
        .foregroundStyle(Palette.muted)
      ForEach(quotes.filter { $0.month == latest }, id: \.self) { quote in
        Text(verbatim: label(quote))
          .font(.system(size: rateSize, weight: .bold, design: .serif))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.6)
      }
      chart(latest: latest)
      let visibleMonths = Set(visible(latest).map(\.month))
      if visibleMonths.count < visible(latest).count {
        Text("Different saved quotes within a month appear at the same date.")
          .font(.footnote)
          .foregroundStyle(Palette.muted)
      }
      Text("Saved quotes for \(month.label())").font(.headline).padding(.top, 6)
      let selected = quotes.filter { $0.month == month }
      if selected.isEmpty {
        Text("No saved quotes for this month.").font(.subheadline).foregroundStyle(Palette.muted)
      }
      ForEach(selected, id: \.self) { quote in
        Text(verbatim: label(quote)).font(.subheadline.weight(.semibold)).monospacedDigit()
      }
    }
  }

  private func label(_ quote: SavedRate) -> String { "1 EUR = \(quote.rate) \(quote.currency)" }

  private func visible(_ latest: YearMonth) -> [SavedRate] {
    guard let months = period.months, let from = latest.adding(months: 1 - months) else { return quotes }
    return quotes.filter { $0.month >= from }
  }

  private func chart(latest: YearMonth) -> some View {
    let points = visible(latest)
    let from = points.first?.month ?? latest
    let values = points.map { Double($0.rate) ?? 0 }
    let low = values.min() ?? 0
    let high = values.max() ?? 1
    let margin = max(high - low, high * 0.02) * 0.2
    let minimum = max(0, low - margin)
    let maximum = high + margin
    let ticks = (0...4).map { minimum + (maximum - minimum) * Double($0) / 4 }
    let span = latest.index - from.index
    let count = min(3, span + 1)
    let labels = (0..<count).map { i in
      from.index + (count == 1 ? 0 : Int((Double(span * i) / Double(count - 1)).rounded()))
    }
    let selected = selection.flatMap { index in
      points.min { abs($0.month.index - index) < abs($1.month.index - index) }
    }
    let domain = span == 0 ? (from.index - 1)...(latest.index + 1) : from.index...latest.index
    return Chart {
      ForEach(Array(points.enumerated()), id: \.offset) { _, quote in
        LineMark(x: .value("Month", quote.month.index), y: .value("Rate", Double(quote.rate) ?? 0))
          .foregroundStyle(Palette.text)
          .lineStyle(StrokeStyle(lineWidth: 1.75))
        PointMark(x: .value("Month", quote.month.index), y: .value("Rate", Double(quote.rate) ?? 0))
          .symbol {
            Circle().strokeBorder(Palette.text, lineWidth: 1.5).background(Circle().fill(Palette.background))
              .frame(width: 10, height: 10)
          }
          .accessibilityLabel(Text(verbatim: quote.month.label() + " · " + label(quote)))
      }
      if let selected {
        RuleMark(x: .value("Month", selected.month.index))
          .foregroundStyle(Palette.borderStrong)
          .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
            Text(verbatim: selected.month.label() + " · " + label(selected))
              .font(.caption.weight(.semibold))
              .padding(.horizontal, 8)
              .padding(.vertical, 4)
              .foregroundStyle(Palette.onPrimary)
              .background(Palette.text, in: RoundedRectangle(cornerRadius: 2))
          }
      }
    }
    .chartXScale(domain: domain)
    .chartYScale(domain: minimum...maximum)
    .chartXAxis {
      AxisMarks(values: labels) { value in
        AxisValueLabel {
          if let index = value.as(Int.self), let month = YearMonth(year: index / 12, month: index % 12 + 1) {
            Text(month.label(short: true)).font(.caption2).foregroundStyle(Palette.muted)
          }
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading, values: ticks) { value in
        AxisGridLine().foregroundStyle(Palette.chartGrid)
        AxisValueLabel {
          if let rate = value.as(Double.self) {
            Text(verbatim: rate.formatted(.number.precision(.significantDigits(1...5)).grouping(.never).locale(Locale(identifier: "en_US"))))
              .font(.caption2)
              .foregroundStyle(Palette.muted)
          }
        }
      }
    }
    .chartXSelection(value: $selection)
    .frame(height: 220)
    .accessibilityLabel(Text(verbatim: "EUR / \(currency)"))
  }
}
