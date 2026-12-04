import CapitalKit
import SwiftUI

/// Month and year menus for a `YYYY-MM` value (1900-01…2200-12).
struct MonthField: View {
  @Binding var selection: YearMonth

  private static let names = (1...12).map { String(YearMonth(year: 2000, month: $0)!.label().split(separator: " ")[0]) }

  var body: some View {
    HStack(spacing: 8) {
      Picker(
        "Month",
        selection: Binding(
          get: { selection.month },
          set: { selection = YearMonth(year: selection.year, month: $0) ?? selection })
      ) {
        ForEach(1...12, id: \.self) { Text(MonthField.names[$0 - 1]).tag($0) }
      }
      Picker(
        "Year",
        selection: Binding(
          get: { selection.year },
          set: { selection = YearMonth(year: $0, month: selection.month) ?? selection })
      ) {
        ForEach(YearMonth.first.year...YearMonth.last.year, id: \.self) { Text(verbatim: String($0)).tag($0) }
      }
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .accessibilityElement(children: .contain)
    .accessibilityValue(Text(selection.label()))
  }
}

/// A sheet with a form, a confirm button and the server's answer shown inline.
/// `submit` returns an error message, or `nil` to close the sheet.
struct FormSheet<Fields: View>: View {
  var title: String
  var help: LocalizedStringKey?
  var confirmLabel: LocalizedStringKey = "Confirm"
  var canSubmit = true
  var submit: () async -> String?
  @ViewBuilder var fields: Fields

  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var busy = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          fields
        } footer: {
          if let help { Text(help) }
        }
        .listRowBackground(Palette.raised)
        if let error {
          Section {
            Text(error).foregroundStyle(Palette.negative)
          }
          .listRowBackground(Palette.raised)
        }
      }
      .scrollContentBackground(.hidden)
      .background(Palette.background)
      .navigationTitle(Text(verbatim: title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(confirmLabel) {
            Task {
              busy = true
              defer { busy = false }
              error = await submit()
              if error == nil { dismiss() }
            }
          }
          .disabled(busy || !canSubmit)
        }
      }
      .interactiveDismissDisabled(busy)
      .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
    }
    .presentationDetents([.medium, .large])
  }
}

/// A name field for accounts and groups (at most 100 characters).
struct NameField: View {
  var label: LocalizedStringKey
  var placeholder: LocalizedStringKey = ""
  @Binding var text: String
  @FocusState private var focused: Bool

  var body: some View {
    TextField(label, text: $text, prompt: Text(placeholder))
      .focused($focused)
      .onAppear { focused = true }
      .onChange(of: text) { _, value in
        if value.count > 100 { text = String(value.prefix(100)) }
      }
  }
}

/// Collapsible group header used on Accounts and Monthly balances.
struct GroupHeader<Actions: View>: View {
  @Environment(AppModel.self) private var model
  var key: String
  var title: String
  var count: Int
  var totalMinor: String?
  var month: YearMonth
  var incomplete: Bool
  @ViewBuilder var actions: Actions

  var body: some View {
    let collapsed = model.isCollapsed(key)
    HStack(alignment: .center, spacing: 10) {
      Button {
        withAnimation(.snappy) { model.setCollapsed([key], !collapsed) }
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .rotationEffect(.degrees(collapsed ? 0 : 90))
            .foregroundStyle(Palette.muted)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.ledgerSerif(.headline)).foregroundStyle(Palette.text)
            Text(accountCount(count)).font(.caption).foregroundStyle(Palette.muted)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(verbatim: title))
      .accessibilityValue(collapsed ? Text("Collapsed") : Text("Expanded"))
      .accessibilityHint("Collapse or expand group")
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 2) {
        Amount(minor: totalMinor).font(.ledgerSerif(.headline)).foregroundStyle(Palette.text)
        Text(subtotalCaption).font(.caption2).foregroundStyle(Palette.muted).multilineTextAlignment(.trailing)
      }
      actions
    }
    .textCase(nil)
    .padding(.vertical, 6)
  }

  private var subtotalCaption: String {
    String(localized: "Subtotal in EUR") + " · " + month.label(short: true)
      + (incomplete ? " · " + String(localized: "Incomplete") : "")
  }
}

/// "1 account", "3 accounts" (pluralAccounts in web/js/format.js).
func accountCount(_ count: Int) -> String {
  count == 1 ? String(localized: "1 account") : String(localized: "\(count) accounts")
}

/// A currency code tag next to a name.
struct CurrencyTag: View {
  var code: String
  var body: some View {
    Text(verbatim: code)
      .font(.caption2.weight(.semibold))
      .tracking(0.6)
      .foregroundStyle(Palette.muted)
      .padding(.horizontal, 4)
      .padding(.vertical, 1)
      .overlay(RoundedRectangle(cornerRadius: 2).stroke(Palette.border, lineWidth: 1))
  }
}
