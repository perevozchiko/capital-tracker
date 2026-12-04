import Foundation
import Testing

@testable import CapitalKit

/// Mirrors orderedAssignments and moveAccountIn in web/js/account-actions.js.
struct AccountOrderingTests {
  let accounts = [
    Fixture.account(1, group: 10), Fixture.account(2, group: 20), Fixture.account(3),
    Fixture.account(4, group: 10, archived: "2026-05"), Fixture.account(5, group: 10),
  ]
  let groups: [Int64] = [10, 20]

  var items: [AccountAssignment] { AccountOrdering.assignments(accounts: accounts, groupOrder: groups) }

  @Test func listsEveryAccountByGroupOrder() {
    #expect(items.map(\.id) == [1, 4, 5, 2, 3])
    #expect(items.map(\.groupId) == [10, 10, 10, 20, nil])
  }

  @Test func unknownGroupsBecomeUngrouped() {
    let result = AccountOrdering.assignments(accounts: [Fixture.account(7, group: 99)], groupOrder: groups)
    #expect(result == [AccountAssignment(id: 7, groupId: nil)])
  }

  @Test func movesToTheEndOfAGroup() {
    let moved = AccountOrdering.move(3, toGroup: 10, in: items, groupOrder: groups)
    #expect(moved.map(\.id) == [1, 4, 5, 3, 2])
    #expect(moved[3].groupId == 10)
  }

  @Test func movesIntoAnEmptyGroupBeforeLaterGroups() {
    let withEmpty: [Int64] = [10, 30, 20]
    let start = AccountOrdering.assignments(accounts: accounts, groupOrder: withEmpty)
    let moved = AccountOrdering.move(1, toGroup: 30, in: start, groupOrder: withEmpty)
    #expect(moved.map(\.id) == [4, 5, 1, 2, 3])
    #expect(moved[2].groupId == 30)
  }

  @Test func stepsInsideTheGroupOnly() {
    #expect(AccountOrdering.step(5, by: -1, in: items)?.map(\.id) == [1, 5, 4, 2, 3])
    #expect(AccountOrdering.step(1, by: -1, in: items) == nil)
    #expect(AccountOrdering.step(2, by: 1, in: items) == nil)
  }

  @Test func dragKeepsHiddenArchivedAccountsInPlace() {
    // Visible members of group 10 are 1 and 5; 4 is archived.
    let result = AccountOrdering.reorder(group: 10, from: IndexSet([1]), to: 0, in: items, members: [1, 5])
    #expect(result.map(\.id) == [5, 4, 1, 2, 3])
  }

  @Test func stepsGroups() {
    #expect(AccountOrdering.stepGroup(20, by: -1, in: [10, 20]) == [20, 10])
    #expect(AccountOrdering.stepGroup(10, by: -1, in: [10, 20]) == nil)
  }

  @Test func encodesUngroupedAsExplicitNull() throws {
    let json = String(decoding: try APIClient.encoder.encode(AccountAssignment(id: 3, groupId: nil)), as: UTF8.self)
    #expect(json.contains("\"group_id\":null"))
  }
}
