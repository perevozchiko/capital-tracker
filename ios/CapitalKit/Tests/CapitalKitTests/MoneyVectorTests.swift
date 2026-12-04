import Foundation
import Testing

@testable import CapitalKit

/// tests/fixtures/money-vectors.json is shared with the Go server and the web app.
struct SharedVectors: Decodable {
  struct ParseMoney: Decodable { var input: String; var minor: String?; var error: Bool? }
  struct ParseRate: Decodable { var input: String; var rate: String?; var error: Bool? }
  struct FormatMoney: Decodable { var minor: String?; var currency: String; var text: String }
  struct MinorToInput: Decodable { var minor: String?; var text: String }
  struct Percent: Decodable { var bp: String?; var text: String }
  struct Total: Decodable {
    struct Entry: Decodable { var amount_minor: String; var rate: String }
    var entries: [Entry]
    var total_minor: String
  }
  struct Change: Decodable { var current: String; var previous: String; var bp: String? }

  var parse_money: [ParseMoney]
  var parse_rate: [ParseRate]
  var format_money: [FormatMoney]
  var minor_to_input: [MinorToInput]
  var format_percent_bp: [Percent]
  var total_eur_minor: [Total]
  var change_percent_bp: [Change]

  static let shared: SharedVectors = {
    let url = URL(filePath: #filePath)
      .deletingLastPathComponent()  // CapitalKitTests
      .deletingLastPathComponent()  // Tests
      .deletingLastPathComponent()  // CapitalKit
      .deletingLastPathComponent()  // ios
      .deletingLastPathComponent()  // repository root
      .appending(path: "tests/fixtures/money-vectors.json")
    return try! JSONDecoder().decode(SharedVectors.self, from: Data(contentsOf: url))
  }()
}

@Suite struct MoneyVectorTests {
  let vectors = SharedVectors.shared

  @Test func parsesAmountsLikeTheWebApp() {
    #expect(vectors.parse_money.count > 10)
    for vector in vectors.parse_money {
      if vector.error == true {
        #expect(throws: Money.ParseError.invalidAmount, "\(vector.input)") { try Money.parseAmount(vector.input) }
      } else {
        #expect((try? Money.parseAmount(vector.input)) == vector.minor, "\(vector.input)")
      }
    }
  }

  @Test func parsesRatesLikeTheWebApp() {
    for vector in vectors.parse_rate {
      if vector.error == true {
        #expect(throws: Money.ParseError.invalidRate, "\(vector.input)") { try Money.parseRate(vector.input) }
      } else {
        #expect((try? Money.parseRate(vector.input)) == vector.rate, "\(vector.input)")
      }
    }
  }

  @Test func formatsLikeTheWebApp() {
    for vector in vectors.format_money {
      #expect(Money.format(vector.minor, currency: vector.currency) == vector.text)
    }
    for vector in vectors.minor_to_input {
      #expect(Money.inputText(vector.minor) == vector.text)
    }
    for vector in vectors.format_percent_bp {
      #expect(Money.percent(basisPoints: vector.bp) == vector.text)
    }
  }

  @Test func totalsMatchTheServer() {
    for vector in vectors.total_eur_minor {
      let entries = vector.entries.map { Money.Entry(amountMinor: $0.amount_minor, rate: $0.rate) }
      #expect(Money.totalEURMinor(entries)?.description == vector.total_minor)
    }
  }

  @Test func changePercentMatchesTheServer() {
    for vector in vectors.change_percent_bp {
      #expect(Money.changePercentBasisPoints(current: vector.current, previous: vector.previous) == vector.bp)
    }
  }
}

@Suite struct MoneyTests {
  @Test func signedFormatAndDifference() {
    #expect(Money.format("1200", signed: true) == "+€12.00")
    #expect(Money.format("0", signed: true) == "€0.00")
    #expect(Money.format("-5", currency: "USD", signed: true) == "-$0.05")
    #expect(Money.difference("100", "-50") == "150")
    #expect(Money.difference(nil, "1") == nil)
  }

  @Test func totalRejectsMissingRates() {
    #expect(Money.totalEURMinor([Money.Entry(amountMinor: "100", rate: "")]) == nil)
    #expect(Money.totalEURMinor([Money.Entry(amountMinor: "100", rate: "0")]) == nil)
    #expect(Money.totalEURMinor([Money.Entry(amountMinor: "x", rate: "1")]) == nil)
  }

  @Test func scaledRateAcceptsOnlyCanonicalText() {
    #expect(Money.scaledRate("117.2") == BigInt(11_720_000_000))
    #expect(Money.scaledRate("1") == BigInt(100_000_000))
    #expect(Money.scaledRate("1,5") == nil)
    #expect(Money.scaledRate("1.") == nil)
    #expect(Money.scaledRate("1.123456789") == nil)
  }

  @Test func currencyMarks() {
    #expect(Money.currencies.map(Money.mark(for:)) == ["€", "$", "R", "₽", "₺"])
  }
}

@Suite struct BigIntTests {
  @Test func roundTripsDecimalText() {
    for text in ["0", "1", "-1", "4294967296", "-18446744073709551617", "900000000000000000000000", "1000000000"] {
      #expect(BigInt(text)?.description == text)
    }
    #expect(BigInt("-0")?.description == "0")
    for invalid in ["", "-", "+1", "1.0", " 1", "١"] { #expect(BigInt(invalid) == nil) }
  }

  @Test func arithmeticMatchesInt64() {
    let values: [Int64] = [0, 1, -1, 7, -7, 4_294_967_295, -4_294_967_296, 9_000_000_000_000_000, -123_456_789_012]
    for a in values {
      for b in values {
        #expect((BigInt(a) + BigInt(b)).description == String(a + b))
        #expect((BigInt(a) - BigInt(b)).description == String(a - b))
        if a.magnitude < 3_037_000_499, b.magnitude < 3_037_000_499 {
          #expect((BigInt(a) * BigInt(b)).description == String(a * b))
        }
        #expect((BigInt(a) < BigInt(b)) == (a < b))
        if b != 0 {
          let (q, r) = BigInt(a).quotientAndRemainder(dividingBy: BigInt(b))
          #expect(q.description == String(a / b))
          #expect(r.description == String(a % b))
        }
      }
    }
  }

  @Test func roundsHalfAwayFromZero() {
    #expect(BigInt(5).dividedRoundingHalfAwayFromZero(by: BigInt(2)) == BigInt(3))
    #expect(BigInt(-5).dividedRoundingHalfAwayFromZero(by: BigInt(2)) == BigInt(-3))
    #expect(BigInt(5).dividedRoundingHalfAwayFromZero(by: BigInt(-2)) == BigInt(-3))
    #expect(BigInt(4).dividedRoundingHalfAwayFromZero(by: BigInt(3)) == BigInt(1))
    #expect(BigInt(-4).dividedRoundingHalfAwayFromZero(by: BigInt(3)) == BigInt(-1))
  }

  @Test func int64Bounds() {
    #expect(BigInt(Int64.max).int64Value == Int64.max)
    #expect(BigInt(Int64.min).int64Value == Int64.min)
    #expect((BigInt(Int64.max) + BigInt(1)).int64Value == nil)
    #expect((BigInt(Int64.min) - BigInt(1)).int64Value == nil)
  }
}
