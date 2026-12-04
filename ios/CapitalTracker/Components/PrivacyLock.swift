import LocalAuthentication
import SwiftUI

/// Covers the app while it is in the background or locked, and asks for
/// Face ID (or the passcode) when "Require Face ID" is on.
struct PrivacyLock: ViewModifier {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase
  @State private var authenticating = false
  @State private var failed = false

  func body(content: Content) -> some View {
    content
      .overlay {
        if model.isLocked || (model.requireFaceID && scenePhase != .active) {
          cover
        }
      }
      .onChange(of: scenePhase) { _, phase in
        switch phase {
        case .background: model.enteredBackground()
        case .active:
          model.becameActive()
          if model.isLocked { Task { await unlock() } }
        default: break
        }
      }
      .task { if model.isLocked { await unlock() } }
  }

  private var cover: some View {
    VStack(spacing: 18) {
      Text("Capital Tracker").font(.ledgerSerif(.largeTitle))
      if model.isLocked && scenePhase == .active {
        Button {
          Task { await unlock() }
        } label: {
          Label("Unlock", systemImage: "faceid")
        }
        .buttonStyle(LedgerButtonStyle(primary: true))
        .disabled(authenticating)
        if failed {
          Text("Authentication failed. Try again.").font(.footnote).foregroundStyle(Palette.muted)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.background)
    .foregroundStyle(Palette.text)
  }

  private func unlock() async {
    guard !authenticating else { return }
    authenticating = true
    defer { authenticating = false }
    if await Biometrics.authenticate(reason: String(localized: "Unlock Capital Tracker")) {
      model.isLocked = false
      failed = false
    } else {
      failed = true
    }
  }
}

enum Biometrics {
  /// Face ID, Touch ID or the device passcode.
  static func authenticate(reason: String) async -> Bool {
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
    return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
  }

  static var isAvailable: Bool {
    LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
  }
}

extension View {
  func privacyLock() -> some View { modifier(PrivacyLock()) }
}
