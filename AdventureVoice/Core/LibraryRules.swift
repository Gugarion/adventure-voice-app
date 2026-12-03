import Foundation

/// The Library's plain rules, kept here so they're under test.
enum LibraryRules {
    /// "Chapter 3" or "Chapter 3 complete".
    static func chapterLine(_ chapter: Int, complete: Bool) -> String {
        "Chapter \(chapter)" + (complete ? " complete" : "")
    }

    /// The table part of a story's second line: "2 friends", "1 move waiting", or nil when it's played alone.
    static func tableLine(friends: Int, movesWaiting: Int) -> String? {
        if movesWaiting > 0 { return movesWaiting == 1 ? "1 move waiting" : "\(movesWaiting) moves waiting" }
        guard friends > 0 else { return nil }
        return friends == 1 ? "1 friend" : "\(friends) friends"
    }

    /// A universe or story name as typed: trimmed, and nil when nothing is left.
    static func cleanName(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(80))
    }
}
