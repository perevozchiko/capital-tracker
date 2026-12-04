import SwiftUI

/// The shared navigation bar of every tab: the instance label, the month
/// switcher (or the screen title) and the eye button that hides amounts.
struct ScreenChrome: ViewModifier {
  @Environment(AppModel.self) private var model
  var title: LocalizedStringKey
  var showsMonth: Bool

  func body(content: Content) -> some View {
    @Bindable var model = model
    content
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if showsMonth {
          ToolbarItem(placement: .principal) { MonthSwitcher() }
        }
        if let label = model.meta?.label {
          ToolbarItem(placement: .topBarLeading) { InstanceLabel(text: label) }
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            model.amountsHidden.toggle()
          } label: {
            Image(systemName: model.amountsHidden ? "eye.slash" : "eye")
          }
          .accessibilityLabel(model.amountsHidden ? "Show amounts" : "Hide amounts")
        }
      }
      .toolbarBackground(Palette.background, for: .navigationBar)
  }
}

extension View {
  func screenChrome(_ title: LocalizedStringKey, showsMonth: Bool = true) -> some View {
    modifier(ScreenChrome(title: title, showsMonth: showsMonth))
  }
}
