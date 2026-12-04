import CapitalKit
import SwiftUI

/// A money amount that honours the "hide amounts" eye button.
/// Unknown values stay a visible dash, as in the web app.
struct Amount: View {
  @Environment(AppModel.self) private var model
  var minor: String?
  var currency = "EUR"
  var signed = false

  var body: some View {
    let text = model.display(minor, currency: currency, signed: signed)
    Text(verbatim: text)
      .monospacedDigit()
      .accessibilityLabel(minor != nil && model.amountsHidden ? Text("Hidden amount") : Text(verbatim: text))
  }
}

/// "Complete" or "Incomplete", coloured like the web app's pills.
struct StatusPill: View {
  var good: Bool
  var text: LocalizedStringKey

  init(complete: Bool) {
    good = complete
    text = complete ? "Complete" : "Incomplete"
  }

  init(good: Bool, text: LocalizedStringKey) {
    self.good = good
    self.text = text
  }

  var body: some View {
    Text(text)
      .font(.caption.weight(.semibold))
      .monospacedDigit()
      .foregroundStyle(good ? Palette.positive : Palette.negative)
  }
}

/// The instance label of a test server, e.g. "DEV", on a red plate.
struct InstanceLabel: View {
  var text: String

  var body: some View {
    Text(text)
      .font(.caption.weight(.bold))
      .tracking(0.6)
      .foregroundStyle(.white)
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(Color(red: 0.70, green: 0.15, blue: 0.12), in: RoundedRectangle(cornerRadius: 2))
      .accessibilityLabel(Text("Instance \(text)"))
  }
}

extension DashboardOverview.Trend {
  var color: Color {
    switch self {
    case .positive: Palette.positive
    case .negative: Palette.negative
    case .neutral: Palette.muted
    }
  }
}
