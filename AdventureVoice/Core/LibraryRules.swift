import Foundation

/// Home's plain rules, kept here so they're under test.
enum LibraryRules {
    /// The table part of a story's second line: "2 friends", "1 move waiting", or nil when it's played alone.
    static func tableLine(friends: Int, movesWaiting: Int) -> String? {
        if movesWaiting > 0 { return movesWaiting == 1 ? "1 move waiting" : "\(movesWaiting) moves waiting" }
        guard friends > 0 else { return nil }
        return friends == 1 ? "1 friend" : "\(friends) friends"
    }

    /// A story's status on Home: "Chapter 3 · 2 friends · 1 move waiting", or that its lobby is still open.
    static func status(place: String, friends: Int, movesWaiting: Int, inLobby: Bool) -> String {
        if inLobby { return "Waiting for your friends" }
        return [place, tableLine(friends: friends, movesWaiting: 0), tableLine(friends: 0, movesWaiting: movesWaiting)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// "1 story", "4 stories".
    static func count(stories: Int) -> String { stories == 1 ? "1 story" : "\(stories) stories" }

    /// A universe or story name as typed: trimmed, and nil when nothing is left.
    static func cleanName(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(80))
    }
}
