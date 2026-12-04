import CapitalKit
import SwiftUI

/// First screen: the address of the user's Capital Tracker server.
struct ServerView: View {
  @Environment(AppModel.self) private var model
  @State private var address = ""
  @State private var error: String?
  @State private var busy = false
  @FocusState private var focused: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Capital Tracker").font(.ledgerSerif(.largeTitle))
          Text("A clear view of your family money").foregroundStyle(Palette.muted)
        }
        Rule(weight: 2)
        LabeledField(label: "Server address") {
          TextField("https://fin.example.net", text: $address)
            .accessibilityIdentifier("server.address")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .textContentType(.URL)
            .submitLabel(.continue)
            .focused($focused)
            .onSubmit { Task { await connect(address) } }
            .ledgerField(invalid: error != nil)
        }
        Text("Use the exact address you open in the browser. The app keeps only its sign-in cookies on this iPhone.")
          .font(.footnote)
          .foregroundStyle(Palette.muted)
        if let error {
          Text(error).foregroundStyle(Palette.negative).font(.callout)
        }
        Button {
          Task { await connect(address) }
        } label: {
          Text(busy ? "Connecting…" : "Continue").frame(maxWidth: .infinity)
        }
        .buttonStyle(LedgerButtonStyle(primary: true))
        .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)

        if !model.recentServers.isEmpty {
          VStack(alignment: .leading, spacing: 0) {
            Text("Recent servers").overline().padding(.bottom, 6)
            Rule()
            ForEach(model.recentServers, id: \.self) { server in
              Button {
                address = server
                Task { await connect(server) }
              } label: {
                HStack {
                  Text(server).lineLimit(1).truncationMode(.middle)
                  Spacer()
                  Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .disabled(busy)
              Rectangle().fill(Palette.border).frame(height: 1)
            }
          }
        }
      }
      .padding(24)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .background(Palette.background)
    .foregroundStyle(Palette.text)
    .onAppear { focused = model.recentServers.isEmpty }
  }

  private func connect(_ text: String) async {
    guard !busy else { return }
    guard let origin = APIClient.normalizedOrigin(text) else {
      error = String(localized: "Enter an https:// address, for example https://fin.example.net.")
      return
    }
    busy = true
    defer { busy = false }
    do {
      try await model.connect(origin)
      error = nil
    } catch {
      self.error = Messages.text(for: error)
    }
  }
}

/// The saved server did not answer at launch.
struct UnreachableView: View {
  @Environment(AppModel.self) private var model
  var message: String
  @State private var busy = false

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Capital Tracker").font(.ledgerSerif(.largeTitle))
      Rule(weight: 2)
      Text(message).foregroundStyle(Palette.negative)
      if let origin = model.savedOrigin {
        Text(origin).font(.footnote).foregroundStyle(Palette.muted)
      }
      HStack(spacing: 12) {
        Button(busy ? "Connecting…" : "Retry") {
          busy = true
          Task {
            await model.start()
            busy = false
          }
        }
        .buttonStyle(LedgerButtonStyle(primary: true))
        .disabled(busy)
        Button("Change server") { model.changeServer() }
          .buttonStyle(LedgerButtonStyle())
          .disabled(busy)
      }
      Spacer()
    }
    .padding(24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.background)
    .foregroundStyle(Palette.text)
  }
}
