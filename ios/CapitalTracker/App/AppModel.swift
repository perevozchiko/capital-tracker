import CapitalKit
import Foundation
import SwiftUI

/// App-wide state: which server, whether we are signed in, the selected month
/// and tab, appearance and amount hiding. Screens load their own data through
/// `call`, which turns an expired session into the sign-in screen.
@Observable
final class AppModel {
  enum Phase: Equatable {
    case launching
    /// Ask for the server address.
    case server
    case signIn
    /// The saved server did not answer.
    case unreachable(String)
    case ready
  }

  enum Tab: Hashable { case home, balances, income, expenses, more }

  enum MoreDestination: Hashable {
    case accounts, recurringExpenses, fxRates, settings
    case accountHistory(Int64)
  }

  enum Theme: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: LocalizedStringKey {
      switch self {
      case .system: "System"
      case .light: "Light"
      case .dark: "Dark"
      }
    }
  }

  private(set) var phase: Phase = .launching
  private(set) var api: APIClient?
  private(set) var meta: Meta?
  private(set) var authEnabled = false
  private(set) var settings: Settings?
  /// Applied immediately; the server copy is the source of truth after load.
  private(set) var theme: Theme

  /// Amounts start hidden on every launch and the choice is never saved.
  var amountsHidden = true
  /// Always the device's current month at launch, like the web app.
  private(set) var month = YearMonth.current()
  private(set) var tab: Tab = .home
  var morePath: [MoreDestination] = []

  /// The session ended while the app was open: sign in over the current screen.
  var sessionExpired = false
  /// Bumped after signing in again so open screens reload.
  private(set) var reloadToken = 0

  /// The message over the tab bar; cleared after 3.5 seconds.
  private(set) var toast: Toast?
  /// Groups folded on Accounts and Monthly balances (shared, like the web app).
  private(set) var collapsedGroups: Set<String>

  struct Toast: Equatable, Identifiable {
    let id = UUID()
    var message: String
    var isError: Bool
  }

  /// The backup being viewed read-only, or `nil` for current data.
  private(set) var snapshot: BackupInfo?
  /// Set while screens show cached answers because the server is out of reach.
  private(set) var offlineSince: Date?

  /// Why changes are not possible right now (backup preview, offline), or `nil`.
  var readOnlyReason: String? {
    if snapshot != nil {
      return String(localized: "This archive is read only. Return to current data to make changes.")
    }
    if offlineSince != nil {
      return String(localized: "You are offline. Changes are unavailable until the server can be reached.")
    }
    return nil
  }

  /// Local only: ask for Face ID (or the passcode) when the app opens.
  var requireFaceID: Bool {
    didSet { defaults.set(requireFaceID, forKey: AppModel.faceIDKey) }
  }
  /// The app is covered until the user authenticates.
  var isLocked: Bool
  /// When the app last went to the background, for refreshing stale screens.
  private var backgroundSince: Date?

  /// Set by screens with a draft; navigation then asks before discarding it.
  var hasUnsavedChanges = false
  /// Bumped when the user discards a draft: screens reset their edits.
  private(set) var discardToken = 0
  /// A navigation waiting for "Discard changes".
  private(set) var pendingNavigation: (() -> Void)?

  private let defaults = UserDefaults.standard
  private static let originKey = "server.origin"
  private static let recentKey = "server.recent"
  private static let themeKey = "appearance.theme"

  private static let collapsedKey = "groups.collapsed"
  private static let faceIDKey = "security.faceID"

  init() {
    let faceID = UserDefaults.standard.bool(forKey: AppModel.faceIDKey)
    requireFaceID = faceID
    isLocked = faceID
    theme = Theme(rawValue: UserDefaults.standard.string(forKey: AppModel.themeKey) ?? "") ?? .dark
    collapsedGroups = Set(UserDefaults.standard.stringArray(forKey: AppModel.collapsedKey) ?? [])
  }

  // MARK: Feedback

  func notify(_ message: String, error: Bool = false) {
    let toast = Toast(message: message, isError: error)
    self.toast = toast
    AccessibilityNotification.Announcement(message).post()
    Task {
      try? await Task.sleep(for: .seconds(3.5))
      if self.toast?.id == toast.id { self.toast = nil }
    }
  }

  func dismissToast() { toast = nil }

  func notify(_ error: APIError) { notify(Messages.text(for: error), error: true) }

  func isCollapsed(_ key: String) -> Bool { collapsedGroups.contains(key) }

  func setCollapsed(_ keys: [String], _ collapsed: Bool) {
    for key in keys {
      if collapsed { collapsedGroups.insert(key) } else { collapsedGroups.remove(key) }
    }
    defaults.set(collapsedGroups.sorted(), forKey: AppModel.collapsedKey)
  }

  var colorScheme: ColorScheme? {
    switch theme {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }

  var origin: URL? { api?.origin }

  /// The remembered address, also while it is unreachable.
  var savedOrigin: String? { defaults.string(forKey: AppModel.originKey) }

  var recentServers: [String] { defaults.stringArray(forKey: AppModel.recentKey) ?? [] }

  // MARK: Server and session

  func start() async {
    guard phase == .launching || phase.isUnreachable else { return }
    guard let saved = defaults.string(forKey: AppModel.originKey), let origin = URL(string: saved) else {
      phase = .server
      return
    }
    do { try await connect(origin) } catch { phase = .unreachable(Messages.text(for: error)) }
    #if DEBUG
      applyDebugLaunchArguments()
    #endif
  }

  #if DEBUG
    /// Screenshots and manual checks: `-debug.tab balances`,
    /// `-debug.more settings`, `-debug.month 2026-09`, `-debug.showAmounts YES`. Debug builds only.
    private func applyDebugLaunchArguments() {
      let tabs: [String: Tab] = [
        "home": .home, "balances": .balances, "income": .income, "expenses": .expenses, "more": .more,
      ]
      let more: [String: MoreDestination] = [
        "accounts": .accounts, "recurringExpenses": .recurringExpenses, "fxRates": .fxRates, "settings": .settings,
      ]
      if let tab = defaults.string(forKey: "debug.tab").flatMap({ tabs[$0] }) { self.tab = tab }
      if let destination = defaults.string(forKey: "debug.more").flatMap({ more[$0] }) {
        tab = .more
        morePath = [destination]
      }
      if defaults.bool(forKey: "debug.showAmounts") { amountsHidden = false }
      if let month = defaults.string(forKey: "debug.month").flatMap(YearMonth.init) { self.month = month }
    }
  #endif

  /// Checks the server and decides between signing in and the main screens.
  /// Remembers the address only once the server has answered.
  func connect(_ origin: URL) async throws(APIError) {
    let client = APIClient(
      origin: origin,
      cookies: CookieJar(cookies: KeychainStore.cookies(for: origin)) { cookies in
        KeychainStore.save(cookies, for: origin)
      },
      cache: try? ResponseCache.standard())
    await client.setConnectivityHandler { [weak self] date in
      Task { @MainActor in self?.offlineSince = date }
    }
    let meta = try await client.meta()
    guard meta.app == "capital-tracker" else { throw .invalidResponse(status: 200) }
    let status = try await client.authStatus()
    api = client
    self.meta = meta
    authEnabled = status.enabled
    remember(origin)
    if status.enabled && !status.authenticated {
      phase = .signIn
    } else {
      await enter()
    }
  }

  func signIn(_ request: LoginRequest) async throws(APIError) {
    guard let api else { return }
    try await api.login(request)
    if sessionExpired {
      sessionExpired = false
      reloadToken += 1
    } else {
      await enter()
    }
  }

  /// Ends the session on the server; device trust stays.
  func signOut() async {
    guard let api else { return }
    try? await api.logout()
    await api.clearCache()
    resetSession()
    phase = .signIn
  }

  /// Back to the address screen. Each server keeps its own cookies.
  func changeServer() {
    defaults.removeObject(forKey: AppModel.originKey)
    if let api { Task { await api.clearCache() } }
    api = nil
    meta = nil
    resetSession()
    phase = .server
  }

  private func enter() async {
    month = .current()
    tab = .home
    morePath = []
    if let settings = try? await call({ api throws(APIError) in try await api.settings() }) {
      self.settings = settings
      if let theme = Theme(rawValue: settings.theme) { apply(theme) }
    }
    phase = .ready
  }

  private func resetSession() {
    settings = nil
    snapshot = nil
    offlineSince = nil
    sessionExpired = false
    hasUnsavedChanges = false
    pendingNavigation = nil
    amountsHidden = true
  }

  private func remember(_ origin: URL) {
    let address = origin.absoluteString
    defaults.set(address, forKey: AppModel.originKey)
    defaults.set(Array(([address] + recentServers.filter { $0 != address }).prefix(5)), forKey: AppModel.recentKey)
  }

  /// Runs a request; a 401 shows the sign-in screen over the current one.
  func call<T>(_ operation: (APIClient) async throws(APIError) -> T) async throws(APIError) -> T {
    guard let api else { throw .transport("No server") }
    do { return try await operation(api) } catch {
      report(error)
      throw error
    }
  }

  /// Every failed request passes through here: an expired session asks the
  /// user to sign in again without leaving the screen.
  func report(_ error: APIError) {
    if error.serverError?.isUnauthorized == true, authEnabled { sessionExpired = true }
  }

  /// An amount as text, masked while amounts are hidden. Unknown stays "—".
  func display(_ minor: String?, currency: String = "EUR", signed: Bool = false) -> String {
    guard minor != nil else { return "—" }
    return amountsHidden ? "••••" : Money.format(minor, currency: currency, signed: signed)
  }

  // MARK: Preferences

  /// Applies the appearance at once and saves it on the server with the
  /// current language, because the server requires both fields.
  func setTheme(_ theme: Theme) async throws(APIError) {
    let previous = self.theme
    apply(theme)
    do {
      let language = settings?.language ?? "en"
      settings = try await call { api throws(APIError) in
        try await api.updateSettings(Settings.Update(language: language, theme: theme.rawValue))
      }
    } catch {
      apply(previous)
      throw error
    }
  }

  private func apply(_ theme: Theme) {
    self.theme = theme
    defaults.set(theme.rawValue, forKey: AppModel.themeKey)
  }

  // MARK: Navigation with the unsaved-changes guard

  func navigate(_ action: @escaping () -> Void) {
    if hasUnsavedChanges { pendingNavigation = action } else { action() }
  }

  func discardAndContinue() {
    let action = pendingNavigation
    pendingNavigation = nil
    hasUnsavedChanges = false
    discardToken += 1
    action?()
  }

  func keepEditing() { pendingNavigation = nil }

  func select(_ tab: Tab) {
    guard tab != self.tab else { return }
    navigate { self.tab = tab }
  }

  func select(_ month: YearMonth) {
    guard month != self.month else { return }
    navigate { self.month = month }
  }

  /// Opens a dashboard section, switching tabs as the web app switches pages.
  func open(_ section: DashboardOverview.Section) {
    switch section {
    case .monthly: select(.balances)
    case .incomes: select(.income)
    case .expenses: select(.expenses)
    case .recurringExpenses: open(MoreDestination.recurringExpenses)
    }
  }

  func open(_ destination: MoreDestination) {
    navigate {
      self.tab = .more
      self.morePath = [destination]
    }
  }
}

extension AppModel {
  // MARK: Backup preview

  /// Shows a backup read-only: every GET reads that copy until returning.
  func view(_ backup: BackupInfo) {
    navigate {
      Task {
        await self.api?.setSnapshot(backup.id)
        self.snapshot = backup
        self.month = .current()
        self.tab = .home
        self.morePath = []
        self.reloadToken += 1
      }
    }
  }

  func returnToCurrentData() {
    Task {
      await api?.setSnapshot(nil)
      snapshot = nil
      reloadToken += 1
    }
  }

  /// After import, restore or deleting all data: settings, groups and the
  /// month start over and every screen reloads.
  func dataReplaced() async {
    hasUnsavedChanges = false
    collapsedGroups = []
    defaults.removeObject(forKey: AppModel.collapsedKey)
    if let settings = try? await call({ api throws(APIError) in try await api.settings() }) {
      self.settings = settings
      if let theme = Theme(rawValue: settings.theme) { apply(theme) }
    }
    month = .current()
    reloadToken += 1
  }

  /// Fresh `/api/meta`, e.g. after a server update.
  func reloadMeta() async -> Meta? {
    guard let meta = try? await call({ api throws(APIError) in try await api.meta() }) else { return nil }
    self.meta = meta
    return meta
  }

  // MARK: Lifecycle

  func enteredBackground() {
    backgroundSince = Date()
    if requireFaceID { isLocked = true }
  }

  /// Back after more than five minutes: reload, unless a draft is open.
  func becameActive() {
    defer { backgroundSince = nil }
    guard let since = backgroundSince, Date().timeIntervalSince(since) > 300, phase == .ready, !hasUnsavedChanges
    else { return }
    reloadToken += 1
  }
}

extension AppModel.Phase {
  var isUnreachable: Bool {
    if case .unreachable = self { return true }
    return false
  }
}
