import Foundation

/// A story's table rules, kept as table-rules.json in the story's own folder: so they go when the story is
/// deleted, travel in its backup and sync with it, like every other file there.
extension StoryStore {
    func tableRulesURL(for s: StoryMeta) -> URL { dir(s).appendingPathComponent("table-rules.json") }

    /// Nil until someone sets them (the wizard or the DM's session zero), so a story without rules sends none.
    func tableRules(for s: StoryMeta) -> TableRules? {
        load(TableRules.self, tableRulesURL(for: s))
    }

    func saveTableRules(_ r: TableRules, for s: StoryMeta) {
        store(r, tableRulesURL(for: s))
    }

    /// Back to no rules at all, for a turn that failed after the DM set the first ones.
    func removeTableRules(for s: StoryMeta) {
        try? FileManager.default.removeItem(at: tableRulesURL(for: s))
    }
}
