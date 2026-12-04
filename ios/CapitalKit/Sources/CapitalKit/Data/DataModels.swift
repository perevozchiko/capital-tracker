import Foundation

/// A managed SQLite copy from `GET /api/backups`.
public struct BackupInfo: Codable, Sendable, Equatable, Identifiable, Hashable {
  public var id: String
  /// RFC 3339 time from the server.
  public var createdAt: String
  /// `automatic`, `manual` or `before-restore`.
  public var kind: String
  public var size: Int64

  public var created: Date? { BackupInfo.parse(createdAt) }

  /// RFC 3339 with any number of fractional digits (Go writes up to nine).
  static func parse(_ text: String) -> Date? {
    guard let dot = text.firstIndex(of: "."), let end = text[dot...].firstIndex(where: { !$0.isNumber && $0 != "." })
    else { return ISO8601DateFormatter().date(from: text) }
    let whole = ISO8601DateFormatter().date(from: String(text[..<dot]) + String(text[end...]))
    let fraction = Double("0" + text[dot..<end]) ?? 0
    return whole.map { $0.addingTimeInterval(fraction) }
  }
}

public struct BackupStatus: Codable, Sendable, Equatable {
  public var backups: [BackupInfo]
  public var limit: Int
  public var nextAt: String?
  public var lastError: String?

  public var next: Date? { nextAt.flatMap(BackupInfo.parse) }
}

/// The host updater's state (`/api/update/status|check|start`, docs/UPDATES.md).
public struct UpdateStatus: Codable, Sendable, Equatable {
  public struct Release: Codable, Sendable, Equatable {
    public var version: String
    public var url: String?
  }
  public struct Operation: Codable, Sendable, Equatable {
    public var id: String?
    public var requestId: String?
    /// `running`, `succeeded`, `rolled_back`, `failed` or `recovery_required`.
    public var status: String
    public var stage: String?
    public var stages: [String]?
    public var targetVersion: String?
  }
  public var enabled: Bool
  public var release: Release?
  public var operation: Operation?

  public var isRunning: Bool { operation?.status == "running" }
  public var isBlocked: Bool { operation?.status == "recovery_required" }

  /// Whether the release is newer than `current` (canUpdate in web/js/updates.js):
  /// a pre-release of the same version also counts as older.
  public func canUpdate(from current: String) -> Bool {
    guard let target = release?.version, !current.isEmpty else { return false }
    let a = target.split(separator: ".").map { Int($0) ?? 0 }
    let core = current.split(separator: "-", maxSplits: 1).first.map(String.init) ?? current
    let b = core.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<3 {
      let x = i < a.count ? a[i] : 0
      let y = i < b.count ? b[i] : 0
      if x != y { return x > y }
    }
    return current.contains("-")
  }
}

/// Checks a JSON export before it replaces all data (importJSON in
/// web/js/data-actions.js). The server validates again.
public enum ImportFile {
  public static let maxBytes = 8 * 1024 * 1024

  public enum Problem: Error, Equatable, Sendable {
    case tooLarge
    case notCapitalTracker
  }

  public struct Summary: Equatable, Sendable {
    public var accounts: Int
    public var months: Int
  }

  public static func check(_ data: Data) -> Result<Summary, Problem> {
    guard data.count <= maxBytes else { return .failure(.tooLarge) }
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      object["format"] as? String == "capital-tracker",
      let version = object["schema_version"] as? NSNumber, CFGetTypeID(version) == CFNumberGetTypeID(),
      (1...9).contains(version.doubleValue), version.doubleValue.rounded() == version.doubleValue,
      let accounts = object["accounts"] as? [Any], let months = object["months"] as? [Any]
    else { return .failure(.notCapitalTracker) }
    return .success(Summary(accounts: accounts.count, months: months.count))
  }
}
