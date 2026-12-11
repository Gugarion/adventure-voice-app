import Foundation

/// Which of a row's actions also go in its swipe (Views/RowActions.swift builds the row).
///
/// Every action is in the row's "…" menu, its long-press menu and its VoiceOver actions. The swipe is only a shortcut:
/// at most three, a destructive one always among them, and it sits at the outer edge, where a swipe ends.
enum RowActionRules {
    static let swipeLimit = 3

    struct Item: Equatable {
        var destructive = false
        var inSwipe = true          // false for actions that need a submenu or are rarely used
    }

    /// The indices of the actions to show in the swipe, in the order a `.swipeActions` builder takes them
    /// (the first one sits at the outer edge). Actions are listed destructive last, as in the menu.
    static func swipe(_ items: [Item]) -> [Int] {
        let offered = items.indices.filter { items[$0].inSwipe }
        let destructive = offered.filter { items[$0].destructive }
        let others = offered.filter { !items[$0].destructive }
        let keepDestructive = Array(destructive.prefix(swipeLimit))
        let keepOthers = Array(others.prefix(max(0, swipeLimit - keepDestructive.count)))
        // Menu order is others first, destructive last; the builder takes the outer edge first, so reverse it.
        return Array((keepOthers + keepDestructive).reversed())
    }
}
