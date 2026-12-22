import Foundation

// MARK: The story as other phones see it (the rest of the table state is built in Multiplayer/NearbyTable.swift)

extension GameSession {
    /// How many of the latest turns go to other phones with each state.
    static let tableEntryCount = 40

    /// The latest turns as a joined phone or the shared screen shows them: the DM's text without its markers, the
    /// options (this phone's player's own ones, `keys`, in a round where each player has their own) and the
    /// speaker-tagged text for reading aloud on the latest DM turn only, a closed vote as its result, and the
    /// fate check drawn for a move, so every phone shows the same "Fate: ..." line as the host, and the DM's notes
    /// from Apply now. After Apply now the latest turn's options are already the new ones (rebuildEntries).
    /// Session zero isn't sent once the story has begun: other phones show the story from Chapter 1.
    static func tableEntries(_ entries: [Entry], latest: Int?, keys: [String]) -> [TableEntry] {
        storyEntries(entries).suffix(tableEntryCount).map { e in
            TableEntry(id: e.id, dm: e.role == .dm, text: e.role == .dm ? (e.parsed?.body ?? e.text) : e.text,
                       options: e.id == latest ? (e.parsed?.options(for: keys) ?? []).map { TableOption(letter: $0.letter, text: $0.text) } : [],
                       spoken: e.id == latest ? (e.role == .dm ? TurnParser.spoken(e.text, keys: keys) : e.text) : nil, result: e.result, fate: e.fate,
                       notes: e.notes.isEmpty ? nil : e.notes)
        }
    }
}
