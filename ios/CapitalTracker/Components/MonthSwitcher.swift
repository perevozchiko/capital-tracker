import CapitalKit
import SwiftUI

/// ‹ September 2026 › in the navigation bar. Tapping the label opens a month
/// and year picker; a horizontal swipe on it moves one month.
struct MonthSwitcher: View {
  @Environment(AppModel.self) private var model
  @State private var picking = false

  var body: some View {
    HStack(spacing: 2) {
      Button {
        if let previous = model.month.previous { model.select(previous) }
      } label: {
        Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
      }
      .disabled(model.month.previous == nil)
      .accessibilityLabel("Previous")

      Button {
        picking = true
      } label: {
        Text(model.month.label())
          .font(.ledgerSerif(.headline))
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .accessibilityHint("Choose a month")

      Button {
        if let next = model.month.next { model.select(next) }
      } label: {
        Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle())
      }
      .disabled(model.month.next == nil)
      .accessibilityLabel("Next")
    }
    .foregroundStyle(Palette.text)
    .contentShape(Rectangle())
    .gesture(
      DragGesture(minimumDistance: 24).onEnded { value in
        guard abs(value.translation.width) > 40, abs(value.translation.width) > abs(value.translation.height)
        else { return }
        let target = value.translation.width < 0 ? model.month.next : model.month.previous
        if let target { model.select(target) }
      }
    )
    .sheet(isPresented: $picking) {
      MonthPicker(initial: model.month) { month in
        picking = false
        if let month { model.select(month) }
      }
      .presentationDetents([.medium])
    }
  }
}

/// Month and year wheels with "Current month" and "Go to month".
struct MonthPicker: View {
  var initial: YearMonth
  var done: (YearMonth?) -> Void

  @State private var month: Int
  @State private var year: Int

  init(initial: YearMonth, done: @escaping (YearMonth?) -> Void) {
    self.initial = initial
    self.done = done
    _month = State(initialValue: initial.month)
    _year = State(initialValue: initial.year)
  }

  private static let names = (1...12).map { YearMonth(year: 2000, month: $0)!.label().split(separator: " ")[0] }

  var body: some View {
    NavigationStack {
      VStack(spacing: 16) {
        HStack(spacing: 0) {
          Picker("Month", selection: $month) {
            ForEach(1...12, id: \.self) { Text(String(MonthPicker.names[$0 - 1])).tag($0) }
          }
          Picker("Year", selection: $year) {
            ForEach(YearMonth.first.year...YearMonth.last.year, id: \.self) { Text(String($0)).tag($0) }
          }
        }
        .pickerStyle(.wheel)
        Button {
          let current = YearMonth.current()
          month = current.month
          year = current.year
        } label: {
          Text("Current month").frame(maxWidth: .infinity)
        }
        .buttonStyle(LedgerButtonStyle())
      }
      .padding(.horizontal, 20)
      .navigationTitle("Go to month")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { done(nil) }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Go to month") { done(YearMonth(year: year, month: month)) }
        }
      }
    }
  }
}
