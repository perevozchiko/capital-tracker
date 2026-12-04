import SwiftUI

/// The toast above the tab bar, with haptic feedback.
struct ToastOverlay: ViewModifier {
  @Environment(AppModel.self) private var model

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .bottom) {
        if let toast = model.toast {
          Text(toast.message)
            .accessibilityIdentifier("toast")
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.leading)
            .foregroundStyle(toast.isError ? Color.white : Palette.onPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: 520, alignment: .leading)
            .background(
              toast.isError ? Color(red: 0.70, green: 0.15, blue: 0.12) : Palette.text,
              in: RoundedRectangle(cornerRadius: 2)
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 64)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onTapGesture { model.dismissToast() }
            .accessibilityAddTraits(.isStaticText)
            .id(toast.id)
        }
      }
      .animation(.snappy, value: model.toast)
      .sensoryFeedback(trigger: model.toast) { _, new in
        guard let new else { return nil }
        return new.isError ? .error : .success
      }
  }
}

extension View {
  func toastOverlay() -> some View { modifier(ToastOverlay()) }
}
