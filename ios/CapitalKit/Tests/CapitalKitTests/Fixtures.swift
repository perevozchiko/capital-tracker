import Foundation

@testable import CapitalKit

/// Builds API values from JSON, as the server sends them.
enum Fixture {
  static func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T {
    try! APIClient.decoder.decode(T.self, from: Data(json.utf8))
  }

  static func account(
    _ id: Int64, currency: String = "EUR", group: Int64? = nil, archived: String? = nil, start: String = "2026-01"
  ) -> Account {
    decode(
      Account.self,
      """
      {"id":\(id),"name":"A\(id)","currency":"\(currency)","start_month":"\(start)",
       "archived_from_month":\(archived.map { "\"\($0)\"" } ?? "null"),"sort_order":\(id),
       "group_id":\(group.map(String.init) ?? "null"),"created_at":"x","updated_at":"x"}
      """)
  }

  static func encode(_ value: some Encodable) -> String {
    String(decoding: try! APIClient.encoder.encode(value), as: UTF8.self)
  }

  static func month(
    _ month: String, accounts: [Account], editable: [Account]? = nil, balances: [(Int64, String)] = [],
    rates: [(String, String)] = [], complete: Bool = false
  ) -> MonthData {
    return decode(
      MonthData.self,
      """
      {"month":"\(month)","exists":true,"accounts":\(encode(accounts)),"editable_accounts":\(encode(editable ?? accounts)),
       "balances":\(encode(balances.map { Balance(accountId: $0.0, amountMinor: $0.1) })),
       "rates":\(encode(rates.map { Rate(currency: $0.0, rate: $0.1) })),"complete":\(complete),"total_eur_minor":null,
       "missing_balances":[],"missing_rates":[]}
      """)
  }
}
