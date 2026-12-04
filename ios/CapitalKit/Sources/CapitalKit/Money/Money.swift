/// Exact money rules shared with the Go server and the web app.
///
/// Amounts are integer minor units carried as decimal strings, as in the API.
/// Exchange rates mean "1 EUR = X foreign" and are scaled by 10^8.
public enum Money {
  public static let maxAbsMinor = BigInt(9_000_000_000_000_000)
  public static let rateScale = BigInt(100_000_000)
  public static let maxRateScaled = BigInt(10_000_000_000_000_000)
  public static let currencies = ["EUR", "USD", "RSD", "RUB", "TRY"]

  public enum ParseError: Error, Equatable, Sendable {
    case invalidAmount
    case invalidRate
  }

  // MARK: Input

  /// Parses a balance or amount typed by the user (`parseMoney` in web/js/format.js).
  ///
  /// Returns `nil` for empty input: an empty field means "unknown", while `0`
  /// is a real zero. `.` and `,` are both decimal separators with at most two
  /// decimals; spaces are allowed only as correct thousands groups.
  public static func parseAmount(_ input: String) throws(ParseError) -> String? {
    var text = normalizedSpaces(input)
    if text.isEmpty { return nil }
    var negative = false
    if text.first == "-" {
      negative = true
      text.removeFirst()
    }
    guard let (whole, fraction) = splitDecimal(text, maxFractionDigits: 2) else { throw .invalidAmount }
    let padded = fraction + String(repeating: "0", count: 2 - fraction.count)
    var minor = BigInt(whole)! * BigInt(100) + BigInt(padded)!
    if negative { minor = -minor }
    guard minor.magnitude <= maxAbsMinor else { throw .invalidAmount }
    return minor.description
  }

  /// Parses an exchange rate typed by the user (`parseRateDecimal` in web/js/numbers.js).
  ///
  /// Returns the canonical dot-separated text (as the API expects), or `nil`
  /// for empty input. The value must be above 0 and at most 10^8.
  public static func parseRate(_ input: String) throws(ParseError) -> String? {
    let text = normalizedSpaces(input)
    if text.isEmpty { return nil }
    guard let (whole, fraction) = splitDecimal(text, maxFractionDigits: 8),
      let scaled = scaledRate(whole: whole, fraction: fraction),
      scaled > .zero, scaled <= maxRateScaled
    else { throw .invalidRate }
    return fraction.isEmpty ? whole : whole + "." + fraction
  }

  /// Empty or a valid amount.
  public static func isValidAmount(_ input: String) -> Bool {
    do {
      _ = try parseAmount(input)
      return true
    } catch { return false }
  }

  /// Empty or a valid rate.
  public static func isValidRate(_ input: String) -> Bool {
    do {
      _ = try parseRate(input)
      return true
    } catch { return false }
  }

  /// `"117.2"` → 11720000000. Accepts only the canonical API form.
  public static func scaledRate(_ rate: String) -> BigInt? {
    let parts = rate.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count <= 2, let whole = parts.first, isDigits(whole) else { return nil }
    let fraction = parts.count == 2 ? parts[1] : ""
    guard fraction.count <= 8, parts.count == 1 || isDigits(fraction) else { return nil }
    return scaledRate(whole: String(whole), fraction: String(fraction))
  }

  private static func scaledRate(whole: String, fraction: String) -> BigInt? {
    guard let major = BigInt(whole) else { return nil }
    let padded = fraction + String(repeating: "0", count: 8 - fraction.count)
    return major * rateScale + BigInt(padded)!
  }

  private static func normalizedSpaces(_ input: String) -> String {
    let replaced = input.map { $0 == "\u{00A0}" || $0 == "\u{202F}" ? " " : $0 }
    return String(replaced).trimmingWhitespace()
  }

  /// Splits `1 234,56` into `("1234", "56")`, validating grouping and digits.
  private static func splitDecimal(_ text: String, maxFractionDigits: Int) -> (String, String)? {
    var body = Substring(text)
    var fraction: Substring = ""
    if let separator = body.lastIndex(where: { $0 == "." || $0 == "," }) {
      fraction = body[body.index(after: separator)...]
      body = body[..<separator]
      guard !fraction.isEmpty, fraction.count <= maxFractionDigits, isDigits(fraction) else { return nil }
    }
    if body.contains(" ") {
      let groups = body.split(separator: " ", omittingEmptySubsequences: false)
      guard groups.count >= 2, (1...3).contains(groups[0].count),
        groups.dropFirst().allSatisfy({ $0.count == 3 }), groups.allSatisfy(isDigits)
      else { return nil }
      body = Substring(groups.joined())
    }
    guard isDigits(body) else { return nil }
    return (String(body), String(fraction))
  }

  private static func isDigits(_ text: some StringProtocol) -> Bool {
    !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber }
  }

  // MARK: Display

  /// Formats minor units like the web app: en-US currency symbols, exactly two
  /// decimals, thousands grouped with U+202F and the minus before the symbol.
  /// `nil` is shown as an em dash.
  public static func format(_ minor: String?, currency: String = "EUR", signed: Bool = false) -> String {
    guard let minor, let value = BigInt(minor) else { return "—" }
    let (whole, cents) = value.magnitude.quotientAndRemainder(dividingBy: BigInt(100))
    let number = grouped(whole.description) + "." + twoDigits(cents)
    let sign = value.isNegative ? "-" : (signed && !value.isZero ? "+" : "")
    return sign + symbol(for: currency) + number
  }

  /// The prefix Intl.NumberFormat("en-US") uses: a symbol, or the ISO code and a no-break space.
  public static func symbol(for currency: String) -> String {
    switch currency {
    case "EUR": "€"
    case "USD": "$"
    default: currency + "\u{00A0}"
    }
  }

  /// The short mark shown next to account names.
  public static func mark(for currency: String) -> String {
    switch currency {
    case "EUR": "€"
    case "USD": "$"
    case "RUB": "₽"
    case "TRY": "₺"
    case "RSD": "R"
    default: currency
    }
  }

  /// Text for editing an existing amount: `-123.45`, or empty when unknown.
  public static func inputText(_ minor: String?) -> String {
    guard let minor, let value = BigInt(minor) else { return "" }
    let (whole, cents) = value.magnitude.quotientAndRemainder(dividingBy: BigInt(100))
    return (value.isNegative ? "-" : "") + whole.description + "." + twoDigits(cents)
  }

  /// Basis points as a percentage with two decimals: `"-123"` → `"-1.23%"`.
  public static func percent(basisPoints: String?) -> String {
    guard let basisPoints, let value = BigInt(basisPoints) else { return "—" }
    let (whole, fraction) = value.magnitude.quotientAndRemainder(dividingBy: BigInt(100))
    return (value.isNegative ? "-" : "") + whole.description + "." + twoDigits(fraction) + "%"
  }

  /// Exact difference of two amounts, or `nil` when either is unknown.
  public static func difference(_ current: String?, _ previous: String?) -> String? {
    guard let current, let previous, let a = BigInt(current), let b = BigInt(previous) else { return nil }
    return (a - b).description
  }

  private static func grouped(_ digits: String) -> String {
    var result = ""
    for (index, character) in digits.enumerated() {
      if index > 0, (digits.count - index) % 3 == 0 { result.append("\u{202F}") }
      result.append(character)
    }
    return result
  }

  private static func twoDigits(_ value: BigInt) -> String {
    let text = value.description
    return text.count == 1 ? "0" + text : text
  }

  // MARK: Totals

  public struct Entry: Sendable, Hashable {
    public var amountMinor: String
    /// Canonical decimal rate text; `"1"` for EUR.
    public var rate: String
    public init(amountMinor: String, rate: String) {
      self.amountMinor = amountMinor
      self.rate = rate
    }
  }

  /// Sums exact EUR equivalents (`amount·10^8/rate`) and rounds once to the
  /// cent, ties away from zero, like `finance.TotalEURMinor` on the server.
  /// Returns `nil` if any amount or rate is missing or invalid.
  public static func totalEURMinor(_ entries: [Entry]) -> BigInt? {
    // Group by rate so the common denominator stays small.
    var sums: [BigInt: BigInt] = [:]
    for entry in entries {
      guard let amount = BigInt(entry.amountMinor), let rate = scaledRate(entry.rate), rate > .zero else {
        return nil
      }
      sums[rate, default: .zero] = sums[rate, default: .zero] + amount
    }
    var numerator = BigInt.zero
    var denominator = BigInt(1)
    for (rate, amount) in sums {
      numerator = numerator * rate + amount * rateScale * denominator
      denominator = denominator * rate
    }
    return numerator.dividedRoundingHalfAwayFromZero(by: denominator)
  }

  /// Month-on-month change in basis points, rounded half away from zero, or
  /// `nil` when the previous value is zero (`ChangePercentBasisPointsString`).
  public static func changePercentBasisPoints(current: String, previous: String) -> String? {
    guard let a = BigInt(current), let b = BigInt(previous), !b.isZero else { return nil }
    return ((a - b) * BigInt(10_000)).dividedRoundingHalfAwayFromZero(by: b.magnitude).description
  }
}

extension String {
  func trimmingWhitespace() -> String {
    var view = Substring(self)
    while let first = view.first, first.isWhitespace { view.removeFirst() }
    while let last = view.last, last.isWhitespace { view.removeLast() }
    return String(view)
  }
}
