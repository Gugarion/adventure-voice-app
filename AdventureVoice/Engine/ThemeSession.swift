import Foundation

// MARK: The story's theme on the host's phone (the record is Core/ThemeChoice.swift, the file Engine/ThemeStore.swift)

extension GameSession {
    /// Read from the story's folder each time, so the host's screen, a synced copy and the table all agree.
    var tableTheme: TableTheme? { store.tableTheme(for: story) }

    /// The host set the story's theme, or how it's shared (Off, Suggest, Lock). Every phone at the table gets it
    /// with the next update, which the change starts.
    func saveTableTheme(_ t: TableTheme?) {
        store.saveTableTheme(t, for: story)
        objectWillChange.send()
    }
}
