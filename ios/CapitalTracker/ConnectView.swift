import CapitalKit
import SwiftUI

/// Stage 1 scaffold: checks that a server answers. Sign-in and the real
/// screens follow in the next stages (docs/IOS_SPEC.md).
struct ConnectView: View {
  @State private var address = "https://fin.anasko.net"
  @State private var status: String?
  @State private var failed = false
  @State private var busy = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text("Capital Tracker")
          .font(.ledgerSerif(.largeTitle))
        Text("A clear view of your capital")
          .foregroundStyle(Palette.muted)
        Rule(weight: 2)
        VStack(alignment: .leading, spacing: 6) {
          Text("Server address")
            .font(.caption)
            .foregroundStyle(Palette.muted)
          TextField("https://example.net", text: $address)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .textContentType(.URL)
            .padding(10)
            .background(Palette.input)
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(Palette.borderStrong, lineWidth: 1))
        }
        Button(busy ? "Checking…" : "Check connection") { Task { await check() } }
          .buttonStyle(LedgerButtonStyle(primary: true))
          .disabled(busy)
        if let status {
          Text(status)
            .foregroundStyle(failed ? Palette.negative : Palette.text)
        }
      }
      .padding(24)
    }
    .background(Palette.background)
    .foregroundStyle(Palette.text)
  }

  private func check() async {
    busy = true
    defer { busy = false }
    guard let origin = APIClient.normalizedOrigin(address) else {
      failed = true
      status = "Enter an https:// address."
      return
    }
    let api = APIClient(origin: origin)
    do {
      let meta = try await api.meta()
      let auth = try await api.authStatus()
      failed = false
      status = "Connected: version \(meta.version)\(meta.label.map { " · \($0)" } ?? "")"
        + (auth.enabled ? " · sign-in required" : "")
    } catch {
      failed = true
      status = "Unable to connect. Check the address and your connection."
    }
  }
}
