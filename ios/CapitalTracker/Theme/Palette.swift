import SwiftUI
import UIKit

/// Colour tokens from web/css/app.css ("printed ledger"). Colour is used only
/// for gains, losses and errors; everything else is monochrome.
enum Palette {
  static let background = Color(light: 0xF5F5F2, dark: 0x101010)
  static let raised = Color(light: 0xFDFDFB, dark: 0x1A1A19)
  static let surface2 = Color(light: 0xEAEAE5, dark: 0x1C1C1B)
  static let text = Color(light: 0x121212, dark: 0xEDECE8)
  static let muted = Color(light: 0x66655F, dark: 0x96958F)
  static let border = Color(light: 0xD9D8D1, dark: 0x2C2C2A)
  static let borderStrong = Color(light: 0xA9A8A0, dark: 0x4A4A47)
  static let onPrimary = Color(light: 0xF5F5F2, dark: 0x101010)
  static let primarySoft = Color(light: 0xE4E4DE, dark: 0x252524)
  static let positive = Color(light: 0x0F6B3F, dark: 0x7FD19B)
  static let negative = Color(light: 0xB3261E, dark: 0xFF8A75)
  static let input = Color(light: 0xFDFDFB, dark: 0x161615)
  static let chartGrid = Color(light: 0xE2E1DA, dark: 0x262625)
  /// Rules between sections use the text colour, as in the web app.
  static let line = text
}

extension Color {
  init(light: UInt32, dark: UInt32) {
    self.init(
      uiColor: UIColor { traits in
        let hex = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
          red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
          blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
      })
  }
}

extension Font {
  /// Serif for headings, totals and metrics (New York stands in for Charter).
  static func ledgerSerif(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
    .system(style, design: .serif, weight: weight)
  }
}

/// A horizontal rule separating sections instead of boxed cards.
struct Rule: View {
  var weight: CGFloat = 1
  var body: some View {
    Rectangle().fill(Palette.line).frame(height: weight)
  }
}

/// Ledger buttons, 2pt corners: primary has the inverted fill, danger red
/// text, dangerSolid a red fill. Compact is for buttons inside rows.
struct LedgerButtonStyle: ButtonStyle {
  var primary = false
  var danger = false
  var dangerSolid = false
  var compact = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(compact ? .footnote.weight(.semibold) : .body.weight(.semibold))
      .padding(.horizontal, compact ? 10 : 16)
      .frame(minHeight: 44)
      .foregroundStyle(foreground)
      .background(background)
      .overlay(
        RoundedRectangle(cornerRadius: 2).stroke(
          danger ? Palette.negative : Palette.borderStrong, lineWidth: primary || dangerSolid ? 0 : 1)
      )
      .clipShape(RoundedRectangle(cornerRadius: 2))
      .contentShape(Rectangle())
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
  }

  private var foreground: Color {
    if dangerSolid { return .white }
    if primary { return Palette.onPrimary }
    return danger ? Palette.negative : Palette.text
  }

  private var background: Color {
    if dangerSolid { return Color(red: 0.70, green: 0.15, blue: 0.12) }
    return primary ? Palette.text : Color.clear
  }
}

/// Text input: input background, 1pt border, 2pt corners; red when invalid.
struct LedgerFieldStyle: ViewModifier {
  var invalid = false
  func body(content: Content) -> some View {
    content
      .padding(.horizontal, 10)
      .frame(minHeight: 44)
      .background(Palette.input)
      .overlay(
        RoundedRectangle(cornerRadius: 2).stroke(invalid ? Palette.negative : Palette.borderStrong, lineWidth: 1))
  }
}

extension View {
  func ledgerField(invalid: Bool = false) -> some View { modifier(LedgerFieldStyle(invalid: invalid)) }

  /// Small muted label above a group, like the web app's `.overline`.
  func overline() -> some View {
    font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
  }
}

/// A field label with its control below.
struct LabeledField<Content: View>: View {
  var label: LocalizedStringKey
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.subheadline.weight(.semibold))
      content
    }
  }
}
