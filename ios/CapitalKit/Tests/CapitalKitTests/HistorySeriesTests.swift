import Testing

@testable import CapitalKit

struct HistorySeriesTests {
  let series = HistorySeries([
    (YearMonth("2026-01")!, "1000"), (YearMonth("2026-02")!, nil), (YearMonth("2026-03")!, "900"),
    (YearMonth("2026-04")!, "950"), (YearMonth("2026-05")!, nil),
  ])

  @Test func skipsIncompleteMonthsAndMarksDecreases() {
    #expect(series.points.map(\.month.description) == ["2026-01", "2026-03", "2026-04"])
    #expect(series.points.map(\.decreased) == [false, true, false])
  }

  @Test func periodsEndAtTheLastMonth() {
    #expect(series.range(.months(3)) == YearMonth("2026-03")!...YearMonth("2026-05")!)
    #expect(series.range(.all) == YearMonth("2026-01")!...YearMonth("2026-05")!)
    let custom = series.range(.custom(from: YearMonth("2026-04")!, to: YearMonth("2026-02")!))
    #expect(custom == YearMonth("2026-02")!...YearMonth("2026-04")!)
    #expect(series.visible(in: custom).count == 2)
  }

  @Test func axisHasFiveRoundLines() {
    let axis = HistorySeries.axis(for: [10_000, 25_000])
    #expect(axis.min <= 10_000 && axis.max >= 25_000)
    #expect(((axis.max - axis.min) / axis.step).rounded() == 4)
    #expect(HistorySeries.niceStep(3.2) == 5)
    #expect(HistorySeries.niceStep(2.1) == 2.5)
  }
}
