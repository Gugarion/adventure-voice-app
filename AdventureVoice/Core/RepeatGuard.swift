import Foundation

/// Stops the same submission from going through twice within a short time: a choice tapped once that arrived
/// many times (a double tap, a resent message, or a move file iCloud still listed after it was taken).
/// Only the exact same thing from the same player counts as a repeat; anything different goes straight through.
struct RepeatGuard {
    var window: TimeInterval = 10
    private var last: [String: Date] = [:]

    init(window: TimeInterval = 10) { self.window = window }

    /// Whether `key` already went through within the window.
    func isRepeat(_ key: String, now: Date = Date()) -> Bool {
        guard let at = last[key] else { return false }
        return now.timeIntervalSince(at) < window
    }

    /// Remembers that `key` went through, and forgets anything older than the window.
    mutating func note(_ key: String, now: Date = Date()) {
        last = last.filter { now.timeIntervalSince($0.value) < window }
        last[key] = now
    }

    /// Checks and notes in one step: true when it may go through.
    mutating func allow(_ key: String, now: Date = Date()) -> Bool {
        guard !isRepeat(key, now: now) else { return false }
        note(key, now: now)
        return true
    }

    /// The key for one player's submission: what kind it is and exactly what it says.
    static func key(_ kind: String, player: UUID?, _ text: String) -> String {
        "\(kind)|\(player?.uuidString ?? "-")|\(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }
}
