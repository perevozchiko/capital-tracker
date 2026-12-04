import Foundation

/// CSV and Excel files built from the JSON export, byte for byte like
/// web/js/tabular-export.js. Read-only reports; JSON stays the backup format.
public enum TabularExport {
  /// The parts of `GET /api/data/export` the spreadsheets use.
  public struct Snapshot: Decodable, Sendable {
    public struct Account: Decodable, Sendable {
      public var id: Int64
      public var name: String
      public var currency: String
      public var groupId: Int64?
    }
    public struct Group: Decodable, Sendable {
      public var id: Int64
      public var name: String
    }
    public struct Balance: Decodable, Sendable {
      public var accountId: Int64
      public var month: String
      public var amountMinor: String
    }
    public struct Rate: Decodable, Sendable {
      public var month: String
      public var currency: String
      public var rateScaled: String
    }
    public var accounts: [Account]
    public var groups: [Group]?
    public var balances: [Balance]
    public var rates: [Rate]

    public static func decode(_ data: Data) throws -> Snapshot {
      try APIClient.decoder.decode(Snapshot.self, from: data)
    }
  }

  public enum ExportError: Error, Equatable {
    case unknownAccount
    case tooLarge
  }

  struct BalanceRow {
    var month: String
    var accountID: Int64
    var account: String
    var group: String
    var currency: String
    var amount: String
    var rate: String
    var eur: String
  }

  static let rateScale = BigInt(100_000_000)

  static func decimal(_ value: BigInt, places: Int) -> String {
    var factor = BigInt(1)
    for _ in 0..<places { factor = factor * BigInt(10) }
    let (whole, fraction) = value.magnitude.quotientAndRemainder(dividingBy: factor)
    var digits = fraction.description
    while digits.count < places { digits = "0" + digits }
    return (value.isNegative ? "-" : "") + whole.description + (places > 0 ? "." + digits : "")
  }

  static func rows(_ snapshot: Snapshot) throws -> (balances: [BalanceRow], rates: [(String, String, String)]) {
    let accounts = Dictionary(snapshot.accounts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let groups = Dictionary((snapshot.groups ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    let rates = Dictionary(
      snapshot.rates.map { ($0.month + "|" + $0.currency, $0.rateScaled) }, uniquingKeysWith: { _, last in last })
    let balances = try snapshot.balances.map { balance -> BalanceRow in
      guard let account = accounts[balance.accountId] else { throw ExportError.unknownAccount }
      let rate = account.currency == "EUR" ? rateScale.description : rates[balance.month + "|" + account.currency]
      var eur = ""
      if let rate, let scaled = BigInt(rate), scaled > .zero, let amount = BigInt(balance.amountMinor) {
        eur = decimal((amount * rateScale).dividedRoundingHalfAwayFromZero(by: scaled), places: 2)
      }
      return BalanceRow(
        month: balance.month, accountID: account.id, account: account.name,
        group: account.groupId.flatMap { groups[$0] } ?? "", currency: account.currency,
        amount: decimal(BigInt(balance.amountMinor) ?? .zero, places: 2),
        rate: rate.flatMap { BigInt($0) }.map { decimal($0, places: 8) } ?? "", eur: eur)
    }
    let rateRows = snapshot.rates.map { ($0.month, $0.currency, decimal(BigInt($0.rateScaled) ?? .zero, places: 8)) }
    return (balances, rateRows)
  }

  // MARK: CSV

  /// Text cells are quoted; formula triggers get an apostrophe so viewers do
  /// not run account or group names as formulas.
  static func csvText(_ value: String) -> String {
    var text = value
    let trimmed = text.drop { $0.isWhitespace }
    if let first = trimmed.first, "=+-@".contains(first) { text = "'" + text }
    else if let first = text.first, "\t\r\n".contains(first) { text = "'" + text }
    return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
  }

  public static func csv(_ snapshot: Snapshot) throws -> Data {
    var lines = ["month,account_id,account,group,currency,balance,rate_per_eur,eur_equivalent"]
    for row in try rows(snapshot).balances {
      lines.append(
        [
          csvText(row.month), String(row.accountID), csvText(row.account), csvText(row.group), csvText(row.currency),
          row.amount, row.rate, row.eur,
        ].joined(separator: ","))
    }
    return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
  }

  // MARK: Excel

  enum Cell {
    case text(String, style: Int? = nil)
    case number(String, style: Int)
    case formula(String, cached: String?, style: Int)
  }

  static func xml(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&apos;")
  }

  static func columnName(_ column: Int) -> String {
    var out = ""
    var n = column
    while n > 0 {
      out = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + out
      n = (n - 1) / 26
    }
    return out
  }

  static func cell(_ reference: String, _ entry: Cell) -> String {
    func style(_ value: Int?) -> String { value.map { " s=\"\($0)\"" } ?? "" }
    switch entry {
    case .formula(let formula, let cached, let s):
      return "<c r=\"\(reference)\"\(style(s))><f>\(xml(formula))</f><v>\(xml(cached ?? ""))</v></c>"
    case .number(let number, let s):
      return "<c r=\"\(reference)\"\(style(s))><v>\(xml(number))</v></c>"
    case .text(let text, let s):
      return "<c r=\"\(reference)\"\(style(s)) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(text))</t></is></c>"
    }
  }

  static func worksheet(_ headers: [String], _ rows: [[Cell]], widths: [Int]) throws -> String {
    guard rows.count < 1_048_576 else { throw ExportError.tooLarge }
    var result =
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
      + "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
      + "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>"
      + "<cols>"
      + widths.enumerated().map {
        "<col min=\"\($0.offset + 1)\" max=\"\($0.offset + 1)\" width=\"\($0.element)\" customWidth=\"1\"/>"
      }.joined()
      + "</cols><sheetData><row r=\"1\">"
      + headers.enumerated().map { cell(columnName($0.offset + 1) + "1", .text($0.element, style: 1)) }.joined()
      + "</row>"
    for (index, entries) in rows.enumerated() {
      let number = index + 2
      result += "<row r=\"\(number)\">"
      for (column, entry) in entries.enumerated() { result += cell(columnName(column + 1) + String(number), entry) }
      result += "</row>"
    }
    result += "</sheetData><autoFilter ref=\"A1:\(columnName(headers.count))\(rows.count + 1)\"/></worksheet>"
    return result
  }

  /// JavaScript's `Number(a) / Number(b)` as text, for cached formula values.
  static func jsQuotient(_ amount: String, _ rate: String) -> String {
    let value = (Double(amount) ?? 0) / (Double(rate) ?? 1)
    if value == value.rounded(), abs(value) < 1e21 { return String(format: "%.0f", value) }
    return "\(value)"
  }

  public static func excel(_ snapshot: Snapshot) throws -> Data {
    let (balances, rateRows) = try rows(snapshot)
    let rateEnd = max(2, rateRows.count + 1)
    func range(_ column: String) -> String { "Rates!$\(column)$2:$\(column)$\(rateEnd)" }
    let entries: [[Cell]] = balances.enumerated().map { index, entry in
      let row = index + 2
      let rate =
        "IF(D\(row)=\"EUR\",1,IF(COUNTIFS(\(range("A")),A\(row),\(range("B")),D\(row))=0,\"\",SUMIFS(\(range("C")),\(range("A")),A\(row),\(range("B")),D\(row))))"
      let eur = "IF(F\(row)=\"\",\"\",E\(row)/F\(row))"
      return [
        .text(entry.month), .text(entry.account), .text(entry.group), .text(entry.currency),
        .number(entry.amount, style: 2),
        .formula(rate, cached: entry.rate.isEmpty ? nil : entry.rate, style: 3),
        .formula(eur, cached: entry.rate.isEmpty ? nil : jsQuotient(entry.amount, entry.rate), style: 2),
      ]
    }
    let rateEntries: [[Cell]] = rateRows.map { [.text($0.0), .text($0.1), .number($0.2, style: 3)] }
    let files: [(String, String)] = [
      (
        "[Content_Types].xml",
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
          + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
          + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
          + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
          + "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>"
          + "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
          + "<Override PartName=\"/xl/worksheets/sheet2.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
          + "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>"
          + "</Types>"
      ),
      (
        "_rels/.rels",
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
          + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
          + "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>"
          + "</Relationships>"
      ),
      (
        "xl/workbook.xml",
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
          + "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" "
          + "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">"
          + "<sheets><sheet name=\"Balances\" sheetId=\"1\" r:id=\"rId1\"/>"
          + "<sheet name=\"Rates\" sheetId=\"2\" r:id=\"rId2\"/></sheets>"
          + "<calcPr calcId=\"0\" fullCalcOnLoad=\"1\" forceFullCalc=\"1\"/></workbook>"
      ),
      (
        "xl/_rels/workbook.xml.rels",
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
          + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
          + "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/>"
          + "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet2.xml\"/>"
          + "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
          + "</Relationships>"
      ),
      (
        "xl/styles.xml",
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
          + "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
          + "<numFmts count=\"2\"><numFmt numFmtId=\"164\" formatCode=\"#,##0.00\"/>"
          + "<numFmt numFmtId=\"165\" formatCode=\"0.00000000\"/></numFmts>"
          + "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Aptos\"/></font>"
          + "<font><b/><sz val=\"11\"/><color rgb=\"FFFFFFFF\"/><name val=\"Aptos\"/></font></fonts>"
          + "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill>"
          + "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF263647\"/><bgColor indexed=\"64\"/></patternFill></fill></fills>"
          + "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"
          + "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
          + "<cellXfs count=\"4\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/>"
          + "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"1\" borderId=\"0\" applyFill=\"1\" applyFont=\"1\"/>"
          + "<xf numFmtId=\"164\" fontId=\"0\" fillId=\"0\" borderId=\"0\" applyNumberFormat=\"1\"/>"
          + "<xf numFmtId=\"165\" fontId=\"0\" fillId=\"0\" borderId=\"0\" applyNumberFormat=\"1\"/></cellXfs>"
          + "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>"
      ),
      (
        "xl/worksheets/sheet1.xml",
        try worksheet(
          ["Month", "Account", "Group", "Currency", "Balance", "Rate per EUR", "EUR equivalent"], entries,
          widths: [14, 30, 24, 13, 20, 20, 22])
      ),
      (
        "xl/worksheets/sheet2.xml",
        try worksheet(["Month", "Currency", "Currency per 1 EUR"], rateEntries, widths: [16, 16, 25])
      ),
    ]
    return try zip(files)
  }

  // MARK: ZIP (store, no compression)

  static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
    var c = UInt32(n)
    for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    return c
  }

  static func crc32(_ bytes: Data) -> UInt32 {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in bytes { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
    return crc ^ 0xFFFF_FFFF
  }

  static func zip(_ files: [(String, String)]) throws -> Data {
    var output = Data()
    var central = Data()
    func le16(_ value: Int, into data: inout Data) {
      data.append(UInt8(value & 0xFF))
      data.append(UInt8((value >> 8) & 0xFF))
    }
    func le32(_ value: UInt32, into data: inout Data) {
      for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((value >> UInt32(shift)) & 0xFF)) }
    }
    for (filename, contents) in files {
      let name = Data(filename.utf8)
      let payload = Data(contents.utf8)
      guard payload.count <= 0xFFFF_FFFF, output.count <= 0xFFFF_FFFF else { throw ExportError.tooLarge }
      let checksum = crc32(payload)
      let offset = UInt32(output.count)
      le32(0x0403_4B50, into: &output)
      le16(20, into: &output)
      le16(0x0800, into: &output)
      le16(0, into: &output)
      le16(0, into: &output)
      le16(0, into: &output)
      le32(checksum, into: &output)
      le32(UInt32(payload.count), into: &output)
      le32(UInt32(payload.count), into: &output)
      le16(name.count, into: &output)
      le16(0, into: &output)
      output.append(name)
      output.append(payload)

      le32(0x0201_4B50, into: &central)
      le16(20, into: &central)
      le16(20, into: &central)
      le16(0x0800, into: &central)
      le16(0, into: &central)
      le16(0, into: &central)
      le16(0, into: &central)
      le32(checksum, into: &central)
      le32(UInt32(payload.count), into: &central)
      le32(UInt32(payload.count), into: &central)
      le16(name.count, into: &central)
      for _ in 0..<12 { central.append(0) }
      le32(offset, into: &central)
      central.append(name)
    }
    guard output.count + central.count <= 0xFFFF_FFFF, files.count <= 65535 else { throw ExportError.tooLarge }
    let directoryOffset = UInt32(output.count)
    output.append(central)
    le32(0x0605_4B50, into: &output)
    le16(0, into: &output)
    le16(0, into: &output)
    le16(files.count, into: &output)
    le16(files.count, into: &output)
    le32(UInt32(central.count), into: &output)
    le32(directoryOffset, into: &output)
    le16(0, into: &output)
    return output
  }
}
