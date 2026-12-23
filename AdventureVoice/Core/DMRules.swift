import Foundation

/// Which of the app's rules the DM reads. They come in parts (Resources/dm-*.md and framework.md), and a turn
/// carries only the ones its story needs: a solo story sends no rules for a table that isn't there.
///
/// A new rule goes in the part that needs it: `dm-core` for every story, `dm-setup` for session zero, `dm-table`
/// for two or more players, `dm-universe` for a story in a universe.
enum DMRules {
    /// What decides the parts.
    struct Situation: Hashable {
        /// Two or more players, as the turn began.
        var table = false
        /// The bible sent with this chapter is blank, so the story is still to be set up.
        var setup = false
        /// The story belongs to a universe, even one with nothing written yet.
        var universe = false
    }

    static let framework = "framework"

    /// The parts for a story, in the order they're sent. What every story reads comes first.
    static func parts(for s: Situation) -> [String] {
        ["dm-core", framework] + (s.setup ? ["dm-setup"] : []) + (s.table ? ["dm-table"] : [])
            + (s.universe ? ["dm-universe"] : [])
    }

    /// The rules as one text, with the framework notes the player added in the app right after the framework.
    /// Throws if a part is missing or empty: a DM without its rules would write turns the app can't read.
    static func text(for s: Situation, frameworkNotes: String, load: (String) -> String?) throws -> String {
        try parts(for: s).map { name in
            let text = (load(name) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw DMError(message: missing) }
            guard name == framework, !frameworkNotes.isEmpty else { return text }
            return text + "\n\n## Framework notes added in the app\n"
                + frameworkNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        }.joined(separator: "\n\n")
    }

    static let missing = "Part of the DM's rules is missing from this copy of the app. Install the app again, then retry."
}
