import Foundation
import Testing

@testable import CapitalKit

@Suite struct YearMonthTests {
  @Test func parsesOnlyTheSupportedRange() {
    #expect(YearMonth("2026-09")?.description == "2026-09")
    #expect(YearMonth("1900-01") == .first)
    #expect(YearMonth("2200-12") == .last)
    for invalid in ["1899-12", "2201-01", "2026-13", "2026-00", "2026-9", "2026/09", "２０２６-09", ""] {
      #expect(YearMonth(invalid) == nil, "\(invalid)")
    }
  }

  @Test func movesAcrossYearsAndStopsAtBounds() {
    #expect(YearMonth("2026-01")?.previous == YearMonth("2025-12"))
    #expect(YearMonth("2026-12")?.next == YearMonth("2027-01"))
    #expect(YearMonth("2026-03")?.adding(months: -27) == YearMonth("2023-12"))
    #expect(YearMonth.first.previous == nil)
    #expect(YearMonth.last.next == nil)
  }

  @Test func labelsMatchTheWebApp() {
    #expect(YearMonth("2026-09")?.label() == "September 2026")
    #expect(YearMonth("2026-09")?.label(short: true) == "Sep 2026")
  }

  @Test func currentUsesTheGivenCalendar() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!
    let date = Date(timeIntervalSince1970: 1_798_718_400)  // 2026-12-31T12:00:00Z
    #expect(YearMonth.current(now: date, calendar: calendar) == YearMonth("2027-01"))
  }

  @Test func codesAsPlainText() throws {
    let data = try JSONEncoder().encode([YearMonth("2026-09")!])
    #expect(String(decoding: data, as: UTF8.self) == #"["2026-09"]"#)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode([YearMonth].self, from: Data(#"["2026-9"]"#.utf8)) }
  }
}
