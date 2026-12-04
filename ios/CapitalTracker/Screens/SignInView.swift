import CapitalKit
import SwiftUI

/// Username and password, then an authenticator code when the server asks for
/// one. Texts and defaults follow web/login.html.
struct SignInView: View {
  @Environment(AppModel.self) private var model
  /// Shown over the current screen after the session ended.
  var expired = false

  @State private var username = ""
  @State private var password = ""
  @State private var code = ""
  @State private var remember = true
  @State private var trustDevice = true
  @State private var needsCode = false
  @State private var error: String?
  @State private var busy = false
  @FocusState private var focus: Field?

  private enum Field { case username, password, code }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if let label = model.meta?.label { InstanceLabel(text: label) }
        VStack(alignment: .leading, spacing: 6) {
          Text("Capital Tracker").font(.ledgerSerif(.largeTitle))
          Text("Sign in to your finances").foregroundStyle(Palette.muted)
        }
        Rule(weight: 2)
        if expired {
          Text("Your session expired. Please sign in again.").font(.callout)
        }
        LabeledField(label: "Username") {
          TextField("", text: $username)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.next)
            .focused($focus, equals: .username)
            .onSubmit { focus = .password }
            .ledgerField()
        }
        LabeledField(label: "Password") {
          SecureField("", text: $password)
            .textContentType(.password)
            .submitLabel(needsCode ? .next : .go)
            .focused($focus, equals: .password)
            .onSubmit {
              if needsCode { focus = .code } else { Task { await submit() } }
            }
            .ledgerField()
        }
        Toggle("Keep me signed in on this device", isOn: $remember)
        if needsCode {
          VStack(alignment: .leading, spacing: 10) {
            LabeledField(label: "Authenticator code") {
              Text("Enter the 6-digit code from Authy or your authenticator app to confirm this device.")
                .font(.footnote)
                .foregroundStyle(Palette.muted)
              TextField("", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .focused($focus, equals: .code)
                .onChange(of: code) { _, value in
                  let digits = String(value.filter(\.isASCIIDigit).prefix(6))
                  if digits != value { code = digits }
                }
                .ledgerField()
            }
            Toggle("Trust this device — skip codes for 180 days", isOn: $trustDevice)
            Text("Turn off both options on a shared device.")
              .font(.footnote)
              .foregroundStyle(Palette.muted)
          }
        }
        if let error {
          Text(error)
            .foregroundStyle(Palette.negative)
            .font(.callout)
            .accessibilityAddTraits(.updatesFrequently)
        }
        Button {
          Task { await submit() }
        } label: {
          Text(needsCode ? "Confirm and sign in" : "Sign in").frame(maxWidth: .infinity)
        }
        .buttonStyle(LedgerButtonStyle(primary: true))
        .disabled(busy || username.isEmpty || password.isEmpty || (needsCode && code.count != 6))

        if let origin = model.origin {
          Rule()
          HStack {
            Text(origin.host() ?? origin.absoluteString)
              .font(.footnote)
              .foregroundStyle(Palette.muted)
              .lineLimit(1)
            Spacer()
            Button("Change server") { model.changeServer() }
              .font(.footnote.weight(.semibold))
              .disabled(busy)
          }
        }
      }
      .toggleStyle(.switch)
      .padding(24)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .background(Palette.background)
    .foregroundStyle(Palette.text)
    .onAppear { focus = .username }
    .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
  }

  private func submit() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    error = nil
    // `trust_device` is sent only with a code: sending false on the first
    // step would delete this device's existing trust on the server.
    let request = LoginRequest(
      username: username, password: password, remember: remember, code: needsCode ? code : nil,
      trustDevice: needsCode ? trustDevice : true)
    do {
      try await model.signIn(request)
    } catch {
      guard let server = error.serverError else {
        self.error = Messages.text(for: error)
        return
      }
      if server.needsTwoFactorCode {
        let wasAsking = needsCode
        needsCode = true
        code = ""
        focus = .code
        if server.code == "invalid_two_factor_code" || wasAsking { self.error = Messages.text(for: server) }
        return
      }
      self.error =
        server.status == 401
        ? String(localized: "Incorrect username or password.")
        : server.status == 429
          ? String(localized: "Too many sign-in attempts. Try again in a minute.")
          : String(localized: "Unable to sign in. Please try again.")
    }
  }
}

extension Character {
  var isASCIIDigit: Bool { isASCII && isNumber }
}
