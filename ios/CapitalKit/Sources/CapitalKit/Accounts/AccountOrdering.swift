import Foundation

/// Group membership and order of accounts, as sent to
/// `PUT /api/accounts/assignments` (web/js/account-actions.js).
///
/// The list always contains every account, archived ones included, ordered by
/// group (in group order, Ungrouped last) and by position inside the group.
public enum AccountOrdering {
  /// The current assignment list. `accounts` must be in server order.
  public static func assignments(accounts: [Account], groupOrder: [Int64]) -> [AccountAssignment] {
    let known = Set(groupOrder)
    let order: [Int64?] = groupOrder.map(Optional.some) + [nil]
    return order.flatMap { group in
      accounts
        .filter { normalized($0.groupId, known) == group }
        .map { AccountAssignment(id: $0.id, groupId: group) }
    }
  }

  /// Moves an account to the end of another group.
  public static func move(
    _ id: Int64, toGroup target: Int64?, in items: [AccountAssignment], groupOrder: [Int64]
  ) -> [AccountAssignment] {
    var items = items
    guard let index = items.firstIndex(where: { $0.id == id }) else { return items }
    var item = items.remove(at: index)
    item.groupId = target
    var insert = (items.lastIndex { $0.groupId == target }).map { $0 + 1 }
    if insert == nil {
      // An empty group: before the first account of any later group.
      let order: [Int64?] = groupOrder.map(Optional.some) + [nil]
      let later = order.drop { $0 != target }.dropFirst()
      insert = items.firstIndex { later.contains($0.groupId) } ?? items.count
    }
    items.insert(item, at: insert!)
    return items
  }

  /// Swaps an account with its neighbour inside its group; `nil` at the edge.
  public static func step(_ id: Int64, by offset: Int, in items: [AccountAssignment]) -> [AccountAssignment]? {
    guard let item = items.first(where: { $0.id == id }) else { return nil }
    let members = items.indices.filter { items[$0].groupId == item.groupId }
    guard let position = members.firstIndex(where: { items[$0].id == id }) else { return nil }
    let target = position + offset
    guard members.indices.contains(target) else { return nil }
    var items = items
    items.swapAt(members[position], members[target])
    return items
  }

  /// Applies a drag inside one group (`List.onMove` offsets of that group).
  public static func reorder(
    group: Int64?, from source: IndexSet, to destination: Int, in items: [AccountAssignment],
    members: [Int64]
  ) -> [AccountAssignment] {
    var reordered = members
    let moving = source.sorted().map { reordered[$0] }
    let before = source.filter { $0 < destination }.count
    reordered.removeAll { moving.contains($0) }
    reordered.insert(contentsOf: moving, at: destination - before)
    // Replace the visible members in place, keeping hidden (e.g. archived)
    // accounts of the same group where they were.
    var queue = reordered[...]
    let visible = Set(members)
    return items.map { item in
      guard item.groupId == group, visible.contains(item.id), let next = queue.popFirst() else { return item }
      return AccountAssignment(id: next, groupId: group)
    }
  }

  /// Swaps a group with its neighbour; `nil` at the edge.
  public static func stepGroup(_ id: Int64, by offset: Int, in order: [Int64]) -> [Int64]? {
    guard let index = order.firstIndex(of: id), order.indices.contains(index + offset) else { return nil }
    var order = order
    order.swapAt(index, index + offset)
    return order
  }

  private static func normalized(_ group: Int64?, _ known: Set<Int64>) -> Int64? {
    guard let group, known.contains(group) else { return nil }
    return group
  }
}
