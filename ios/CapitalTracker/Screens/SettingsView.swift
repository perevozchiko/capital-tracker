import CapitalKit
import SwiftUI

/// Server, appearance and version. Backups, import/export and the danger zone
/// follow in stage 5 (docs/IOS_SPEC.md).
struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var error: String?
  @State private var confirmSignOut = false
  @State private var savingTheme = false

  var body: some View {
    List {
      Section("Server") {
        LabeledContent("Address", value: model.origin?.absoluteString ?? "—")
        if let meta = model.meta {
          LabeledContent("Version", value: meta.version)
          if let label = meta.label {
            LabeledContent("Instance") { InstanceLabel(text: label) }
          }
        }
        if model.authEnabled {
          Button("Sign out", role: .destructive) { confirmSignOut = true }
        }
        Button("Change server") { model.changeServer() }
      }
      .listRowBackground(Palette.raised)

      Section {
        Picker(
          "Appearance",
          selection: Binding(
            get: { model.theme },
            set: { theme in
              savingTheme = true
              Task {
                defer { savingTheme = false }
                do {
                  try await model.setTheme(theme)
                  error = nil
                } catch {
                  self.error = Messages.text(for: error)
                }
              }
            })
        ) {
          ForEach(AppModel.Theme.allCases) { Text($0.label).tag($0) }
        }
        .disabled(savingTheme)
        if let error {
          Text(error).foregroundStyle(Palette.negative).font(.footnote)
        }
      } header: {
        Text("Preferences")
      } footer: {
        Text("Saved on the server and shared with the web app.")
      }
      .listRowBackground(Palette.raised)

      Section("About") {
        LabeledContent("App version", value: Self.appVersion)
        if let commit = model.meta?.commit, !commit.isEmpty {
          LabeledContent("Server commit", value: String(commit.prefix(12)))
        }
      }
      .listRowBackground(Palette.raised)
    }
    .scrollContentBackground(.hidden)
    .background(Palette.background)
    .screenChrome("Settings", showsMonth: false)
    .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
      Button("Sign out", role: .destructive) { Task { await model.signOut() } }
    } message: {
      Text("Device trust stays: next time you need only the password.")
    }
  }

  static var appVersion: String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(version) (\(build))"
  }
}
