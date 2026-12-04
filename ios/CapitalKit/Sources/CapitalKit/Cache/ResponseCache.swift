import CryptoKit
import Foundation

/// Last successful GET answers, for read-only display while offline.
///
/// Files are written with complete data protection, so they are unreadable
/// while the device is locked. Nothing here is ever sent back to the server.
public actor ResponseCache {
  public struct Entry: Sendable {
    public var data: Data
    public var received: Date
  }

  private let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// `Application Support/ResponseCache`, excluded from backups.
  public static func standard() throws -> ResponseCache {
    var url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appending(path: "ResponseCache", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
    return ResponseCache(directory: url)
  }

  private func file(for key: String) -> URL {
    let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appending(path: digest + ".json")
  }

  public func store(_ data: Data, key: String) {
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try? data.write(to: file(for: key), options: [.atomic, .completeFileProtection])
  }

  public func load(key: String) -> Entry? {
    let url = file(for: key)
    guard let data = try? Data(contentsOf: url),
      let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    else { return nil }
    return Entry(data: data, received: date)
  }

  /// Called on sign-out and when switching servers.
  public func removeAll() {
    try? FileManager.default.removeItem(at: directory)
  }
}
