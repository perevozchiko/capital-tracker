import Foundation
import Testing

@testable import CapitalKit

/// Mirrors the income and expense editors of the web app.
struct EntryDraftTests {
  let month = YearMonth("2026-09")!

  func saved(_ json: String) -> EntryMonth { Fixture.decode(EntryMonth.self, json) }

  var expenses: EntryMonth {
    saved(
      """
      {"month":"2026-09","total_eur_minor":"0","complete":true,"ungrouped_total_eur_minor":"0",
       "entries":[
        {"month":"2026-09","name":"Rent","currency":"EUR","amount_minor":"80000","rate":"1"},
        {"month":"2026-09","name":"Phone","currency":"USD","amount_minor":"1100","rate":"1.1"},
        {"month":"2026-09","name":"Car","currency":"USD","amount_minor":"2200","rate":"1.2"}],
       "groups":[{"name":"Home","entry_positions":[0,2],"total_eur_minor":"1"}]}
      """)
  }

  @Test func groupsAndConflictingRatesFromTheServer() {
    let draft = EntryDraft(kind: .expenses, month: month, saved: expenses)
    #expect(draft.groups.map(\.name) == ["Home"])
    #expect(draft.groups[0].rows.map(\.name) == ["Rent", "Car"])
    #expect(draft.ungrouped.map(\.name) == ["Phone"])
    // Two different USD rates: the field starts empty and totals are unknown.
    #expect(draft.rates["USD"] == "")
    #expect(draft.totalMinor == nil)
    #expect(draft.eurMinor(draft.groups[0].rows[0]) == "80000")
  }

  @Test func incomeIgnoresGroupsAndSendsNone() throws {
    var draft = EntryDraft(kind: .incomes, month: month, saved: expenses)
    #expect(draft.groups.isEmpty)
    #expect(draft.ungrouped.count == 3)
    draft.rates["USD"] = "1,1"
    let update = try draft.update().get()
    #expect(update.groups == nil)
    let json = Fixture.encode(update)
    #expect(!json.contains("groups"))
    #expect(update.entries.map(\.rate) == ["1", "1.1", "1.1"])
  }

  @Test func exactTotalRoundsOnce() {
    var draft = EntryDraft(kind: .incomes, month: month, saved: nil)
    #expect(draft.totalMinor == "0")
    do {
      let result = draft.add(name: "A", amount: "1", currency: "USD", to: nil)
      #expect(result == nil)
    }
    do {
      let result = draft.add(name: "B", amount: "1", currency: "USD", to: nil)
      #expect(result == nil)
    }
    #expect(draft.totalMinor == nil)
    draft.rates["USD"] = "3"
    // 100/3 + 100/3 = 66.67 cents: one rounding, not 33 + 33.
    #expect(draft.totalMinor == "67")
    #expect(draft.eurMinor(draft.ungrouped[0]) == "33")
  }

  @Test func validationMatchesTheWebApp() {
    var draft = EntryDraft(kind: .incomes, month: month, saved: nil)
    do {
      let result = draft.add(name: " ", amount: "1", currency: "EUR", to: nil)
      #expect(result == .emptyName)
    }
    do {
      let result = draft.add(name: "A", amount: "-1", currency: "EUR", to: nil)
      #expect(result == .negativeAmount)
    }
    do {
      let result = draft.add(name: "A", amount: "", currency: "EUR", to: nil)
      #expect(result == .negativeAmount)
    }
    do {
      let result = draft.add(name: "A", amount: "1.001", currency: "EUR", to: nil)
      #expect(result == .invalidAmount)
    }
    do {
      let result = draft.add(name: "A", amount: "0", currency: "EUR", to: nil)
      #expect(result == nil)
    }
  }

  @Test func groupsSaveAsPositionsInDisplayOrder() throws {
    var draft = EntryDraft(kind: .expenses, month: month, saved: expenses)
    draft.rates["USD"] = "1.1"
    let created = try draft.createGroup("Travel").get()
    let duplicate = draft.createGroup("travel")
    #expect(duplicate == .failure(.duplicateGroup))
    let phone = draft.ungrouped[0].id
    draft.move(phone, to: created)
    #expect(draft.ungrouped.isEmpty)
    let stepped = draft.stepGroup(created, by: -1)
    #expect(stepped)
    let update = try draft.update().get()
    #expect(update.entries.map(\.name) == ["Phone", "Rent", "Car"])
    #expect(update.groups == [EntryGroup(name: "Travel", entryPositions: [0]), EntryGroup(name: "Home", entryPositions: [1, 2])])

    draft.deleteGroup(created)
    #expect(draft.ungrouped.map(\.name) == ["Phone"])
    let renamed = draft.renameGroup(draft.groups[0].id, to: "House")
    #expect(renamed == nil)
    #expect(draft.groups[0].name == "House")
  }

  @Test func removedCurrencyKeepsItsRate() {
    var draft = EntryDraft(kind: .incomes, month: month, saved: nil)
    _ = draft.add(name: "A", amount: "1", currency: "RSD", to: nil)
    draft.rates["RSD"] = "117"
    draft.remove(draft.ungrouped[0].id)
    #expect(draft.usedCurrencies.isEmpty)
    _ = draft.add(name: "B", amount: "1", currency: "RSD", to: nil)
    #expect(draft.rate(for: "RSD") == "117")
    let applied = draft.apply(["RSD": "117.5", "USD": "1.1"])
    #expect(applied == 1)
  }

  @Test func inheritedRecurringList() {
    let month = saved(
      """
      {"month":"2026-09","inherited_from":"2026-07","total_eur_minor":"100","complete":true,
       "entries":[{"month":"2026-07","name":"Rent","currency":"EUR","amount_minor":"100","rate":"1"}],"groups":[]}
      """)
    #expect(month.inheritedFrom == YearMonth("2026-07"))
    let draft = EntryDraft(kind: .recurringExpenses, month: self.month, saved: month)
    // Saving writes the list for the selected month.
    #expect(try! draft.update().get().entries[0].month == self.month)
  }
}
