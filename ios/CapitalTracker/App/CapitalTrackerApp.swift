import SwiftUI

@main
struct CapitalTrackerApp: App {
  @State private var model = AppModel()

  var body: some Scene {
    WindowGroup {
      RootView()
        // The lock reads the model, so it sits inside .environment(model).
        .privacyLock()
        .environment(model)
        .preferredColorScheme(model.colorScheme)
        .tint(Palette.text)
    }
  }
}

/// Chooses between the address screen, sign-in and the tabs.
struct RootView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    Group {
      switch model.phase {
      case .launching:
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Palette.background)
      case .server:
        ServerView()
      case .signIn:
        SignInView()
      case .unreachable(let message):
        UnreachableView(message: message)
      case .ready:
        MainView()
          .toastOverlay()
          .fullScreenCover(isPresented: $model.sessionExpired) {
            SignInView(expired: true)
          }
      }
    }
    .task { await model.start() }
  }
}
