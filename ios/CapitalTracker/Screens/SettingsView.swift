import CapitalKit
import SwiftUI
import UniformTypeIdentifiers

/// Server, preferences, backups, exports, import, deleting all data and the
/// server update panel (web/js/settings.js, backups.js, data-actions.js).
struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var themeError: String?
  @State private var confirmSignOut = false
  @State private var savingTheme = false
  @State private var backups: BackupStatus?
  @State private var backupError: String?
  @State private var backupBusy = false
  @State private var restore: BackupInfo?
  @State private var share: SharedFile?
  @State private var exporting = false
  @State private var importing = false
  @State private var pendingImport: PendingImport?
  @State private var clearing = false

  struct PendingImport: Identifiable {
    let id = UUID()
    var data: Data
    var summary: ImportFile.Summary
  }

  private var preview: Bool { model.snapshot != nil }
  /// Cached answers only: every change waits until the server answers again.
  private var offline: Bool { model.offlineSince != nil }

  var body: some View {
    List {
      serverSection
      preferencesSection
      backupSection
      exportSection
      if !preview { dangerSection }
      aboutSection
    }
    .scrollContentBackground(.hidden)
    .background(Palette.background)
    .screenChrome("Settings", showsMonth: false)
    .task(id: model.reloadToken) { await loadBackups() }
    .refreshable { await loadBackups() }
    .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
      Button("Sign out", role: .destructive) { Task { await model.signOut() } }
    } message: {
      Text("Device trust stays: next time you need only the password.")
    }
    .confirmationDialog(
      "Restore", isPresented: Binding(get: { restore != nil }, set: { if !$0 { restore = nil } }),
      titleVisibility: .visible, presenting: restore
    ) { backup in
      Button("Restore", role: .destructive) { Task { await restoreBackup(backup) } }
    } message: { backup in
      Text(
        "Replace current data with the copy from \(dateLabel(backup.created)) ? The app will first save your current data as a recovery copy. To undo this restore, restore that recovery copy from Settings → Backups."
      )
    }
    .confirmationDialog(
      "Replace all local data?", isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
      titleVisibility: .visible, presenting: pendingImport
    ) { pending in
      Button("Import JSON", role: .destructive) { Task { await importData(pending.data) } }
    } message: { pending in
      Text(
        "The selected file contains \(pending.summary.accounts) accounts and \(pending.summary.months) months. Importing will permanently REPLACE all current accounts, history, income notes, major expenses, recurring expenses, rates and settings. Export a backup first. Continue?"
      )
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
      Task { await readImport(result) }
    }
    .sheet(item: $share) { file in ShareSheet(url: file.url).ignoresSafeArea() }
    .sheet(isPresented: $clearing) {
      ClearDataSheet { await clearAllData() }
    }
  }

  // MARK: Sections

  private var serverSection: some View {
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
  }

  private var preferencesSection: some View {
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
                themeError = nil
              } catch {
                themeError = Messages.text(for: error)
              }
            }
          })
      ) {
        ForEach(AppModel.Theme.allCases) { Text($0.label).tag($0) }
      }
      .disabled(savingTheme || preview || offline)
      if let themeError {
        Text(themeError).foregroundStyle(Palette.negative).font(.footnote)
      }
      Toggle(
        "Require Face ID",
        isOn: Binding(
          get: { model.requireFaceID },
          set: { on in
            Task {
              // Confirm the person can unlock before turning the lock on.
              if !on {
                model.requireFaceID = false
              } else if await Biometrics.authenticate(reason: String(localized: "Turn on Require Face ID")) {
                model.requireFaceID = true
              }
            }
          })
      )
      .disabled(!Biometrics.isAvailable)
    } header: {
      Text("Preferences")
    } footer: {
      Text(
        "Appearance is saved on the server and shared with the web app. Face ID applies to this iPhone only and hides the app while it is in the background."
      )
    }
    .listRowBackground(Palette.raised)
  }

  @ViewBuilder
  private var backupSection: some View {
    Section {
      if let backups {
        LabeledContent("Next automatic backup") {
          Text(backups.next.map { dateLabel($0) } ?? String(localized: "On this launch"))
        }
        if backups.lastError != nil {
          Text(
            "The last backup could not be completed. Check free disk space and access to the data folder, then try Back up now."
          )
          .foregroundStyle(Palette.negative)
          .font(.footnote)
        }
        HStack {
          Button(backupBusy ? String(localized: "Saving…") : String(localized: "Back up now")) {
            Task { await createBackup() }
          }
          .buttonStyle(LedgerButtonStyle(primary: true, compact: true))
          .disabled(backupBusy || preview || offline)
          Spacer()
          Button("Refresh list") { Task { await loadBackups() } }
            .buttonStyle(LedgerButtonStyle(compact: true))
        }
        .listRowSeparator(.hidden)
        if preview {
          Text("To restore a copy permanently, return to current data and open Settings → Backups.")
            .font(.footnote)
            .foregroundStyle(Palette.muted)
        }
        if backups.backups.isEmpty {
          Text("No backups yet. The first automatic copy is created when the app starts.")
            .font(.footnote)
            .foregroundStyle(Palette.muted)
        }
        ForEach(backups.backups) { backup in backupRow(backup) }
      } else if let backupError {
        Text(backupError).foregroundStyle(Palette.negative)
        Button("Retry") { Task { await loadBackups() } }
      } else {
        ProgressView()
      }
    } header: {
      HStack {
        Text("Backups")
        Spacer()
        if let backups { Text(verbatim: "\(backups.backups.count) / \(backups.limit)").monospacedDigit() }
      }
    } footer: {
      Text(
        "Automatic backup every 7 days. Keeps the 50 newest copies, including manual and recovery copies. The oldest is removed after a new copy is saved. If the app is closed when a backup is due, it runs on the next launch. Copies are stored with your app data."
      )
    }
    .listRowBackground(Palette.raised)
  }

  private func backupRow(_ backup: BackupInfo) -> some View {
    let viewing = model.snapshot?.id == backup.id
    return VStack(alignment: .leading, spacing: 6) {
      Text(dateLabel(backup.created)).font(.body.weight(.semibold))
      Text(verbatim: kindLabel(backup.kind) + " · " + sizeLabel(backup.size) + (viewing ? " · " + String(localized: "Viewing now") : ""))
        .font(.caption)
        .foregroundStyle(Palette.muted)
      HStack(spacing: 10) {
        Button("View") { model.view(backup) }
          .buttonStyle(LedgerButtonStyle(compact: true))
          .disabled(viewing || backupBusy || offline)
        if !preview {
          Button("Restore") { restore = backup }
            .buttonStyle(LedgerButtonStyle(danger: true, compact: true))
            .disabled(backupBusy || offline)
        }
      }
    }
    .padding(.vertical, 4)
  }

  private var exportSection: some View {
    Group {
      Section {
        Button("Export Excel") { Task { await export(.excel) } }
        Button("Export CSV") { Task { await export(.csv) } }
      } header: {
        Text("Spreadsheet export")
      } footer: {
        Text(
          "Export monthly balances to CSV or Excel. Excel includes a separate Rates sheet with your saved historical exchange rates, referenced by the EUR formulas. These files are for reporting; use JSON to back up and restore data."
        )
      }
      .listRowBackground(Palette.raised)
      Section {
        Button("Export JSON") { Task { await export(.json) } }
        if !preview {
          Button("Import JSON") { importing = true }.disabled(offline)
        }
      } header: {
        Text("JSON import and export")
      } footer: {
        Text(
          "Download a portable JSON copy of your accounts, activity periods, monthly balances, income notes, major expenses, recurring expenses, exchange rates and settings. Import replaces your entire current data. Export your current records before importing another file."
        )
      }
      .listRowBackground(Palette.raised)
    }
    .disabled(exporting)
  }

  private var dangerSection: some View {
    Section {
      Button("Delete all data", role: .destructive) { clearing = true }.disabled(offline)
    } header: {
      Text("Danger zone")
    } footer: {
      Text(
        "This permanently deletes EVERY account, monthly balance, income note, major expense, recurring expense, exchange rate and account history. Language and appearance settings will reset. This cannot be undone. Export a JSON backup before continuing. Previously saved backup files are not deleted."
      )
    }
    .listRowBackground(Palette.raised)
  }

  private var aboutSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        Text("Capital Tracker").font(.ledgerSerif(.headline))
        Text("Monthly net worth, without tracking every transaction.").font(.footnote).foregroundStyle(Palette.muted)
      }
      LabeledContent("App version", value: Self.appVersion)
      if let meta = model.meta {
        LabeledContent("Server version", value: "v" + meta.version)
        LabeledContent("Commit", value: String((meta.commit ?? "unknown").prefix(12)))
      }
      if !preview { UpdatePanel().disabled(offline) }
    } header: {
      Text("About")
    }
    .listRowBackground(Palette.raised)
  }

  // MARK: Backups

  private func loadBackups() async {
    do {
      backups = try await model.call { api throws(APIError) in try await api.backups() }
      backupError = nil
    } catch {
      backupError = Messages.text(for: error)
    }
  }

  private func createBackup() async {
    backupBusy = true
    defer { backupBusy = false }
    do {
      _ = try await model.call { api throws(APIError) in try await api.createBackup() }
      model.notify(String(localized: "Backup created."))
    } catch {
      model.notify(error)
    }
    await loadBackups()
  }

  private func restoreBackup(_ backup: BackupInfo) async {
    backupBusy = true
    defer { backupBusy = false }
    do {
      try await model.call { api throws(APIError) in try await api.restoreBackup(backup.id) }
      await model.dataReplaced()
      model.notify(
        String(localized: "Backup restored. Your previous data is saved in Settings → Backups as a recovery copy."))
    } catch {
      model.notify(error)
    }
    await loadBackups()
  }

  // MARK: Export and import

  enum ExportFormat { case json, csv, excel }

  private func export(_ format: ExportFormat) async {
    exporting = true
    defer { exporting = false }
    do {
      let json = try await model.call { api throws(APIError) in try await api.exportData() }
      let (data, ext): (Data, String)
      switch format {
      case .json: (data, ext) = (json, "json")
      case .csv: (data, ext) = (try TabularExport.csv(try TabularExport.Snapshot.decode(json)), "csv")
      case .excel: (data, ext) = (try TabularExport.excel(try TabularExport.Snapshot.decode(json)), "xlsx")
      }
      let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
      let url = FileManager.default.temporaryDirectory.appending(path: "capital-tracker-\(stamp).\(ext)")
      try data.write(to: url, options: [.atomic, .completeFileProtection])
      share = SharedFile(url: url)
    } catch {
      model.notify(Messages.text(for: error), error: true)
    }
  }

  private func readImport(_ result: Result<URL, Error>) async {
    guard case .success(let url) = result else { return }
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= ImportFile.maxBytes else {
      model.notify(String(localized: "The JSON file exceeds the 8 MiB limit."), error: true)
      return
    }
    guard let data = try? Data(contentsOf: url) else {
      model.notify(String(localized: "This is not a supported Capital Tracker JSON file."), error: true)
      return
    }
    switch ImportFile.check(data) {
    case .success(let summary):
      model.navigate { pendingImport = PendingImport(data: data, summary: summary) }
    case .failure(.tooLarge):
      model.notify(String(localized: "The JSON file exceeds the 8 MiB limit."), error: true)
    case .failure(.notCapitalTracker):
      model.notify(String(localized: "This is not a supported Capital Tracker JSON file."), error: true)
    }
  }

  private func importData(_ data: Data) async {
    do {
      try await model.call { api throws(APIError) in try await api.importData(data) }
      await model.dataReplaced()
      model.notify(String(localized: "JSON data imported successfully."))
    } catch {
      model.notify(error)
    }
  }

  private func clearAllData() async -> String? {
    do {
      try await model.call { api throws(APIError) in try await api.clearAllData() }
      await model.dataReplaced()
      model.notify(String(localized: "All application data has been deleted."))
      return nil
    } catch {
      return Messages.text(for: error)
    }
  }

  // MARK: Labels

  private func dateLabel(_ date: Date?) -> String {
    date?.formatted(date: .abbreviated, time: .shortened) ?? "—"
  }

  private func kindLabel(_ kind: String) -> String {
    switch kind {
    case "automatic": String(localized: "Automatic")
    case "manual": String(localized: "Manual")
    case "before-restore": String(localized: "Current data saved before restore")
    default: kind
    }
  }

  /// "12 KiB", rounded up like the web app.
  private func sizeLabel(_ bytes: Int64) -> String {
    let kib = max(1, (bytes + 1023) / 1024)
    return kib.formatted(.number.locale(Locale(identifier: "en_US"))) + " KiB"
  }

  static var appVersion: String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(version) (\(build))"
  }
}

struct SharedFile: Identifiable {
  let id = UUID()
  var url: URL
}

/// The system share sheet for an exported file.
struct ShareSheet: UIViewControllerRepresentable {
  var url: URL
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [url], applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// "Delete all data": type DELETE to confirm.
private struct ClearDataSheet: View {
  var submit: () async -> String?
  @State private var phrase = ""

  var body: some View {
    FormSheet(
      title: String(localized: "Permanently delete all data?"),
      help:
        "This permanently deletes EVERY account, monthly balance, income note, major expense, recurring expense, exchange rate and account history. Language and appearance settings will reset. This cannot be undone. Export a JSON backup before continuing. Previously saved backup files are not deleted.",
      confirmLabel: "Delete all data",
      canSubmit: phrase == "DELETE"
    ) {
      await submit()
    } fields: {
      Text("Type DELETE to confirm the permanent deletion:")
      TextField(text: $phrase) { Text(verbatim: "DELETE") }
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
    }
  }
}

/// Server updates through the host agent (web/js/updates.js). Updates start
/// only on an explicit tap; progress is followed through the status.
private struct UpdatePanel: View {
  @Environment(AppModel.self) private var model
  @State private var status: UpdateStatus?
  @State private var message = ""
  @State private var busy = false
  @State private var disconnected = false
  @State private var confirmStart = false

  private static let pendingKey = "update.pending"
  private static let stages: [String: String.LocalizationValue] = [
    "queued": "Queued", "build": "Building release", "test": "Running tests", "backup": "Creating backup",
    "sqlite_check": "Checking SQLite", "switch": "Switching application",
    "health_check": "Checking application health", "rollback": "Restoring previous version and database",
  ]
  private static let results: [String: String.LocalizationValue] = [
    "succeeded": "Update completed.",
    "rolled_back": "Update failed. The previous version and database were restored.",
    "failed": "Update failed before switching the application.",
    "recovery_required": "The update result could not be verified. Check the host updater before trying again.",
  ]

  private var current: String { model.meta?.version ?? "" }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(verbatim: String(localized: "Available stable version") + ": "
        + (status?.release.map { "v" + $0.version } ?? String(localized: "Not checked")))
        .font(.subheadline)
      Text("Updates start only when you tap Update.").font(.caption).foregroundStyle(Palette.muted)
      if status?.enabled == false {
        Text("Host update agent is not configured. Updates are unavailable.")
          .font(.caption)
          .foregroundStyle(Palette.muted)
      }
      HStack(spacing: 10) {
        Button("Check for updates") { Task { await check() } }
          .buttonStyle(LedgerButtonStyle(compact: true))
          .disabled(!(status?.enabled ?? false) || busy || status?.isRunning == true || status?.isBlocked == true)
        Button("Update") { confirmStart = true }
          .buttonStyle(LedgerButtonStyle(primary: true, compact: true))
          .disabled(
            !(status?.enabled ?? false) || busy || status?.isRunning == true || status?.isBlocked == true
              || !(status?.canUpdate(from: current) ?? false))
      }
      let detail = detailText
      if !detail.isEmpty {
        Text(detail).font(.footnote).accessibilityAddTraits(.updatesFrequently)
      }
      if let stages = status?.operation?.stages, !stages.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          ForEach(Array(stages.enumerated()), id: \.offset) { index, stage in
            Text(verbatim: "\(index + 1). " + (Self.stages[stage].map { String(localized: $0) } ?? stage))
              .font(.caption)
              .foregroundStyle(Palette.muted)
          }
        }
      }
    }
    .padding(.vertical, 4)
    .task { await monitor() }
    .confirmationDialog("Update", isPresented: $confirmStart, titleVisibility: .visible) {
      Button("Update to v\(status?.release?.version ?? "")") { Task { await start() } }
    } message: {
      Text("The server installs the release, checks it and restores the previous version if anything fails.")
    }
  }

  private var pending: (id: String, since: Date)? {
    guard let value = UserDefaults.standard.dictionary(forKey: Self.pendingKey), let id = value["id"] as? String,
      let since = value["since"] as? Date
    else { return nil }
    return (id, since)
  }

  private func remember(_ id: String?) {
    if let id {
      if pending?.id != id { UserDefaults.standard.set(["id": id, "since": Date()], forKey: Self.pendingKey) }
    } else {
      UserDefaults.standard.removeObject(forKey: Self.pendingKey)
    }
  }

  private var detailText: String {
    if disconnected {
      return pending != nil
        ? String(localized: "Reconnecting to the application. The host update continues.")
        : String(localized: "The host update agent is unavailable. Ordinary application features remain available.")
    }
    if !message.isEmpty { return message }
    guard let operation = status?.operation else { return "" }
    if operation.status == "running" {
      return operation.stage.flatMap { Self.stages[$0] }.map { String(localized: $0) }
        ?? String(localized: "Updating application")
    }
    if operation.status == "succeeded", let target = operation.targetVersion, target == current {
      return String(localized: "Update completed. Version v\(target) confirmed.")
    }
    return Self.results[operation.status].map { String(localized: $0) } ?? ""
  }

  /// Follows a running update every two seconds until it settles.
  private func monitor() async {
    while !Task.isCancelled {
      do {
        let status = try await model.call { api throws(APIError) in try await api.updateStatus() }
        self.status = status
        disconnected = false
        if let operation = status.operation {
          if operation.status == "running" { remember(operation.id) }
          if ["running", "succeeded", "rolled_back"].contains(operation.status), let previous = model.meta {
            if let meta = await model.reloadMeta(), meta.version != previous.version || meta.commit != previous.commit {
              message = ""
              model.notify(String(localized: "The server was updated to v\(meta.version)."))
            }
          }
          if operation.status != "running" { remember(nil) }
        } else if let pending, Date().timeIntervalSince(pending.since) > 60 {
          remember(nil)
          if message.isEmpty {
            message = String(localized: "No host update operation was accepted. Check the agent and try again.")
          }
        }
        guard status.isRunning || (pending != nil && status.operation == nil) else { return }
      } catch {
        disconnected = true
        guard pending != nil || status?.isRunning == true else { return }
      }
      try? await Task.sleep(for: .seconds(2))
    }
  }

  private func check() async {
    busy = true
    defer { busy = false }
    message = String(localized: "Checking the latest stable GitHub Release…")
    do {
      let status = try await model.call { api throws(APIError) in try await api.checkForUpdate() }
      self.status = status
      message = status.canUpdate(from: current)
        ? "" : String(localized: "You are using the latest stable version or a newer version.")
      if status.isRunning { await monitor() }
    } catch {
      message = Messages.text(for: error)
    }
  }

  private func start() async {
    guard let version = status?.release?.version, status?.canUpdate(from: current) == true else { return }
    busy = true
    // Recorded before sending: a lost answer is recovered from the status,
    // never by repeating the start request.
    let requestID = UUID().uuidString.lowercased()
    remember(requestID)
    message = String(localized: "Starting update…")
    do {
      status = try await model.call { api throws(APIError) in try await api.startUpdate(to: version, requestID: requestID) }
      message = ""
    } catch {
      message = Messages.text(for: error)
      if let server = error.serverError, [400, 409].contains(server.status) { remember(nil) }
    }
    busy = false
    await monitor()
  }
}
