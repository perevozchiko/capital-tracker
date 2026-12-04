import Foundation
import Testing

@testable import CapitalKit

/// Mirrors saveMonth and loadRates in web/js/monthly-actions.js.
struct MonthlyDraftTests {
  let eur = Fixture.account(1)
  let usd = Fixture.account(2, currency: "USD")
  let rsd = Fixture.account(3, currency: "RSD")

  @Test func emptyFieldsAreUnknownAndLeftOut() throws {
    let month = Fixture.month("2026-09", accounts: [eur, usd], balances: [(1, "12345")])
    var draft = MonthlyDraft(month: month, previous: nil)
    #expect(draft.balances[1] == "123.45")
    draft.balances[2] = ""
    let update = try draft.update().get()
    #expect(update.balances == [Balance(accountId: 1, amountMinor: "12345")])
  }

  @Test func invalidFieldsBlockSaving() {
    var draft = MonthlyDraft(month: Fixture.month("2026-09", accounts: [eur, usd]), previous: nil)
    draft.balances[1] = "1,000.00"
    draft.rates["USD"] = "0"
    guard case .failure(let failure) = draft.update() else {
      Issue.record("expected invalid fields")
      return
    }
    #expect(failure.fields == [.balance(1), .rate("USD")])
  }

  @Test func ratesAreSentOnlyForNeededCurrencies() throws {
    // USD is active this month; RSD is only editable and has no balance.
    let month = Fixture.month("2026-09", accounts: [eur, usd], editable: [eur, usd, rsd])
    var draft = MonthlyDraft(month: month, previous: nil)
    #expect(draft.currencies == ["RSD", "USD"])
    draft.rates["USD"] = "1,1"
    draft.rates["RSD"] = "117.2"
    #expect(try draft.update().get().rates == [Rate(currency: "USD", rate: "1.1")])
    draft.balances[3] = "100"
    #expect(try draft.update().get().rates.map(\.currency) == ["RSD", "USD"])
  }

  @Test func savedRatesStayAndLoadingSkipsThem() {
    let month = Fixture.month("2026-09", accounts: [usd, rsd], rates: [("USD", "1.1")])
    var draft = MonthlyDraft(month: month, previous: nil)
    #expect(draft.isSaved("USD"))
    #expect(draft.canLoadRates)
    #expect(draft.apply(["USD": "1.2", "RSD": "117.1"]) == 1)
    #expect(draft.rates == ["USD": "1.1", "RSD": "117.1"])
  }

  @Test func changeAndUsePrevious() {
    let previous = Fixture.month("2026-08", accounts: [eur], balances: [(1, "10000")])
    var draft = MonthlyDraft(month: Fixture.month("2026-09", accounts: [eur]), previous: previous)
    #expect(draft.change(for: 1) == nil)
    draft.balances[1] = "90"
    #expect(draft.change(for: 1) == "-1000")
    draft.usePrevious(1)
    #expect(draft.balances[1] == "100.00")
    #expect(draft.change(for: 1) == "0")
  }
}
