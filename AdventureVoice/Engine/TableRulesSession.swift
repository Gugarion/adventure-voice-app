import Foundation

// MARK: The story's table rules (the record is Core/TableRules.swift; the DM side is Core/TableRulesDM.swift)

extension GameSession {
    /// Read from the story's folder each time, so the wizard, the DM's tool and a synced copy all agree.
    var tableRules: TableRules? { store.tableRules(for: story) }

    /// The host saved the wizard. The DM plays by the new rules from the next message on; once the story has begun,
    /// changed rules also count as waiting for the DM, so the host can send them at once with Apply now.
    func saveTableRules(_ r: TableRules) {
        let r = r.asChosen
        let changed = tableRules != r
        store.saveTableRules(r, for: story)
        if changed && latestDMTurn != nil { rulesWaiting = true }
        objectWillChange.send()      // the store isn't observed: screens showing the rules read them again
    }

    /// The rules for the DM, sent with each turn as its standing block (never kept in the chapter); nothing
    /// while the story has none.
    func tableRulesNote() -> [DMPart] { TableRules.turnNote(tableRules) }

    /// A failed turn takes back what the DM's save_table_rules did during it.
    func putBackTableRules(_ r: TableRules?, for s: StoryMeta) {
        guard store.tableRules(for: s) != r else { return }
        if let r { store.saveTableRules(r, for: s) } else { store.removeTableRules(for: s) }
    }
}
