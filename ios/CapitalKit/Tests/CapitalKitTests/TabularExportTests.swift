import CryptoKit
import Foundation
import Testing

@testable import CapitalKit

/// The spreadsheets must match web/js/tabular-export.js byte for byte. The
/// hashes come from running that module on the same snapshot.
struct TabularExportTests {
  static let snapshot = #"""
{"format":"capital-tracker","schema_version":9,
 "accounts":[{"id":1,"name":"Main \"Bank\"","currency":"EUR","group_id":7},
             {"id":2,"name":"=SUM(A1)","currency":"USD","group_id":null},
             {"id":3,"name":"Dinar & <Co>","currency":"RSD","group_id":7}],
 "groups":[{"id":7,"name":"Savings"}],
 "balances":[{"account_id":1,"month":"2026-01","amount_minor":"123456"},
             {"account_id":2,"month":"2026-01","amount_minor":"-1000"},
             {"account_id":3,"month":"2026-01","amount_minor":"5000000"},
             {"account_id":2,"month":"2026-02","amount_minor":"333"}],
 "rates":[{"month":"2026-01","currency":"USD","rate_scaled":"110000000"},
          {"month":"2026-02","currency":"USD","rate_scaled":"300000000"}]}
"""#

  func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  @Test func csvMatchesTheWebApp() throws {
    let data = try TabularExport.csv(try TabularExport.Snapshot.decode(Data(Self.snapshot.utf8)))
    let text = String(decoding: data, as: UTF8.self)
    #expect(text.contains("\"'=SUM(A1)\""))
    #expect(text.contains(",-10.00,1.10000000,-9.09\r\n"))
    #expect(sha256(data) == "7a473ad835a926f6693ad8671e6c007047fced32262ff1a2e7bf57a7e55a46a3")
  }

  @Test func excelMatchesTheWebApp() throws {
    let data = try TabularExport.excel(try TabularExport.Snapshot.decode(Data(Self.snapshot.utf8)))
    #expect(data.count == 8902)
    #expect(sha256(data) == "8a506e15da33648ad930835311498dcfd09427c73dfee9fd724458c5f217ffc2")
  }

  @Test func unknownAccountsAreRejected() {
    let json = #"{"accounts":[],"balances":[{"account_id":9,"month":"2026-01","amount_minor":"1"}],"rates":[]}"#
    #expect(throws: TabularExport.ExportError.unknownAccount) {
      try TabularExport.csv(try TabularExport.Snapshot.decode(Data(json.utf8)))
    }
  }
}
