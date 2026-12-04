import CapitalKit
import Foundation
import Security

/// Keeps each server's cookies (session and device trust) in the Keychain.
///
/// The password is never stored: only the cookies the server issued. Items are
/// readable after the first unlock and never leave this device.
nonisolated enum KeychainStore {
  private static let service = "net.anasko.capitaltracker.cookies"

  private static func query(_ origin: URL) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: origin.absoluteString,
    ]
  }

  static func cookies(for origin: URL) -> [StoredCookie] {
    var request = query(origin)
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
      let cookies = try? JSONDecoder().decode([StoredCookie].self, from: data)
    else { return [] }
    return cookies
  }

  static func save(_ cookies: [StoredCookie], for origin: URL) {
    guard !cookies.isEmpty else {
      SecItemDelete(query(origin) as CFDictionary)
      return
    }
    guard let data = try? JSONEncoder().encode(cookies) else { return }
    let attributes: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let status = SecItemUpdate(query(origin) as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      SecItemAdd(query(origin).merging(attributes) { _, new in new } as CFDictionary, nil)
    }
  }
}
