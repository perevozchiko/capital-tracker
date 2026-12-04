import CapitalKit
import Charts
import SwiftUI

/// Month-end history with period presets, as in web/js/chart.js: a calendar
/// x-axis, a line through complete months across gaps, hollow points and red
/// points for months lower than the previous recorded one.
struct HistoryChart: View {
  @Environment(AppModel.self) private var model
  var series: HistorySeries
  var title: LocalizedStringKey
  var emptyText: LocalizedStringKey

  @State private var preset: Preset = .threeYears
  @State private var customFrom = YearMonth.current()
  @State private var customTo = YearMonth.current()
  @State private var applied: HistorySeries.Period?
  @State private var rangeError = false
  @State private var selection: Int?
  @Environment(\.horizontalSizeClass) private var sizeClass

  enum Preset: Hashable, CaseIterable, Identifiable {
    case sixMonths, year, threeYears, all, custom
    var id: Self { self }
    var label: LocalizedStringKey {
      switch self {
      case .sixMonths: "6 months"
      case .year: "1 year"
      case .threeYears: "3 years"
      case .all: "All time"
      case .custom: "Custom"
      }
    }
  }

  private var period: HistorySeries.Period {
    switch preset {
    case .sixMonths: .sixMonths
    case .year: .year
    case .threeYears: .threeYears
    case .all: .all
    case .custom: applied ?? .custom(from: customFrom, to: customTo)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if series.points.isEmpty {
        Text(emptyText).font(.footnote).foregroundStyle(Palette.muted)
      } else {
        controls
        let range = series.range(period)
        let visible = series.visible(in: range)
        if visible.isEmpty {
          Text("No complete months in this period. Try another range.")
            .font(.footnote)
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity, minHeight: 120)
        } else {
          chart(visible, range: range)
          if visible.contains(where: \.decreased) {
            HStack(spacing: 6) {
              Circle().fill(Palette.negative).frame(width: 8, height: 8)
              Text("Lower than previous recorded month")
            }
            .font(.footnote)
            .foregroundStyle(Palette.muted)
          }
          Text("The line connects complete months across gaps in the data.")
            .font(.footnote)
            .foregroundStyle(Palette.muted)
        }
      }
    }
  }

  // MARK: Controls

  private var controls: some View {
    VStack(alignment: .leading, spacing: 8) {
      Picker("Chart period", selection: $preset) {
        ForEach(Preset.allCases) { Text($0.label).tag($0) }
      }
      .pickerStyle(.segmented)
      .onChange(of: preset) { _, new in
        selection = nil
        if new == .custom, applied == nil {
          let range = series.range(.threeYears)
          customFrom = range.lowerBound
          customTo = range.upperBound
        }
      }
      let range = series.range(period)
      Text(verbatim: range.lowerBound.label(short: true) + " – " + range.upperBound.label(short: true))
        .font(.caption)
        .foregroundStyle(Palette.muted)
      if preset == .custom {
        VStack(alignment: .leading, spacing: 6) {
          LabeledContent("From month") { MonthField(selection: $customFrom) }
          LabeledContent("To month") { MonthField(selection: $customTo) }
          if rangeError {
            Text("The end month must be the same as or after the start month.")
              .font(.footnote)
              .foregroundStyle(Palette.negative)
          }
          Button("Apply") {
            rangeError = customTo < customFrom
            if !rangeError { applied = .custom(from: customFrom, to: customTo) }
          }
          .buttonStyle(LedgerButtonStyle(compact: true))
        }
        .font(.subheadline)
      }
    }
  }

  // MARK: Chart

  private func chart(_ points: [HistorySeries.Point], range: ClosedRange<YearMonth>) -> some View {
    let axis = HistorySeries.axis(for: points.map(\.value))
    let ticks = (0...4).map { axis.min + axis.step * Double($0) }
    let span = range.upperBound.index - range.lowerBound.index
    let labelCount = min(sizeClass == .compact ? 3 : 6, span + 1)
    let labels = (0..<labelCount).map { i in
      range.lowerBound.index + (labelCount == 1 ? 0 : Int((Double(span * i) / Double(labelCount - 1)).rounded()))
    }
    let selected = selection.flatMap { index in points.min { abs($0.month.index - index) < abs($1.month.index - index) } }
    let domain = span == 0
      ? (range.lowerBound.index - 1)...(range.upperBound.index + 1) : range.lowerBound.index...range.upperBound.index

    return Chart {
      ForEach(points) { point in
        AreaMark(
          x: .value("Month", point.month.index), yStart: .value("Base", axis.min), yEnd: .value("EUR", point.value)
        )
        .foregroundStyle(
          LinearGradient(
            colors: [Palette.text.opacity(0.07), Palette.text.opacity(0)], startPoint: .top, endPoint: .bottom))
        LineMark(x: .value("Month", point.month.index), y: .value("EUR", point.value))
          .foregroundStyle(Palette.text)
          .lineStyle(StrokeStyle(lineWidth: 1.75))
        PointMark(x: .value("Month", point.month.index), y: .value("EUR", point.value))
          .symbol {
            if point.decreased {
              Circle().fill(Palette.negative).frame(width: 11, height: 11)
            } else {
              Circle().strokeBorder(Palette.text, lineWidth: 1.5).background(Circle().fill(Palette.background))
                .frame(width: 9, height: 9)
            }
          }
          .accessibilityLabel(Text(point.month.label()))
          .accessibilityValue(
            Text(
              verbatim: (model.amountsHidden ? "" : Money.format(point.minor))
                + (point.decreased ? " · " + String(localized: "Lower than previous recorded month") : "")))
      }
      if let selected {
        RuleMark(x: .value("Month", selected.month.index))
          .foregroundStyle(Palette.borderStrong)
          .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
            Text(verbatim: selected.month.label() + (model.amountsHidden ? "" : " · " + Money.format(selected.minor)))
              .font(.caption.weight(.semibold))
              .monospacedDigit()
              .padding(.horizontal, 8)
              .padding(.vertical, 4)
              .foregroundStyle(Palette.onPrimary)
              .background(Palette.text, in: RoundedRectangle(cornerRadius: 2))
          }
      }
    }
    .chartXScale(domain: domain)
    .chartYScale(domain: axis.min...axis.max)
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
        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.chartGrid)
        AxisValueLabel {
          if let amount = value.as(Double.self) {
            Text(verbatim: model.amountsHidden ? "••••" : compact(amount))
              .font(.caption2)
              .foregroundStyle(Palette.muted)
          }
        }
      }
    }
    .chartXSelection(value: $selection)
    .frame(height: 240)
    .accessibilityLabel(Text(title))
  }

  /// "25K €", like Intl.NumberFormat("en-US", {notation: "compact"}).
  private func compact(_ value: Double) -> String {
    value.formatted(.number.notation(.compactName).precision(.fractionLength(0...3)).locale(Locale(identifier: "en_US")))
      + " €"
  }
}
