import CryptoKit
import Foundation

/// The host asking every phone at the table before stepping the story back. Anyone may object within the
/// time; silence lets it go ahead.
struct UndoProposal: Codable, Hashable {
    static let seconds: TimeInterval = 15
    var pointID: UUID
    var label: String              // "before Sam's move"
    var redo = false               // the DM's reply is made again rather than the move given back
    var started = Date()
    var ends: Date { started.addingTimeInterval(Self.seconds) }
}

/// Plain rules for stepping a story back to before a move: always linear, no branches, no redo.
enum RewindRules {
    /// Restore points kept per story (the newest ones).
    static let kept = 50

    /// A short fingerprint of a saved message, to check a chapter's conversation still starts the same way.
    static func digest(_ message: JSON) -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        let data = (try? e.encode(message)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// A fingerprint of a text (a bible), so identical versions are stored once.
    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether `messages` still holds the conversation a restore point was taken from: at least `count`
    /// messages, the last of which is the one it fingerprinted.
    static func matches(_ messages: [JSON], count: Int, lastDigest: String?) -> Bool {
        guard count >= 0, messages.count >= count else { return false }
        guard count > 0 else { return true }
        return lastDigest == nil || digest(messages[count - 1]) == lastDigest
    }

    /// The newest `keep` items stay; the rest go (oldest first in the list).
    static func prune<T>(_ list: [T], keep: Int = kept) -> (kept: [T], dropped: [T]) {
        guard list.count > keep else { return (list, []) }
        return (Array(list.suffix(keep)), Array(list.prefix(list.count - keep)))
    }

    /// What a restore point is called in the list: who moved and the first line of what they did.
    static func label(_ text: String, speaker: String?) -> String {
        let first = text.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        let short = first.count > 80 ? String(first.prefix(77)) + "..." : first
        return speaker.map { "\($0): \(short)" } ?? short
    }

    /// The party as it was before a move, for the story: characters, profiles, held decisions, turns, private
    /// messages, activities, mode and this round's moves go back. What isn't story stays as it is now: who is
    /// at the table and on which phone, each player's own limits, the host's settings and connections.
    /// Anyone who joined since stays at the table. An open skip vote, planning round or encounter is cleared.
    static func mergeParty(current: Party, saved: Party) -> Party {
        var p = saved
        p.ceiling = current.ceiling
        p.folderBookmark = current.folderBookmark
        p.turnHours = current.turnHours
        p.relayAddress = current.relayAddress
        p.relayCode = current.relayCode
        p.voicesLocked = current.voicesLocked
        p.planSeconds = current.planSeconds
        p.removedPhones = current.removedPhones
        p.cloudShareURL = current.cloudShareURL
        p.skipVote = nil
        p.players = current.players.map { now in
            guard var then = saved.player(now.id) else { return now }
            then.name = now.name
            then.present = now.present
            then.ownTime = now.ownTime
            then.deviceID = now.deviceID
            then.alertTopic = now.alertTopic
            then.dials = now.dials
            then.hardLines = now.hardLines
            then.autopilot = now.autopilot
            return then
        }
        if p.mode == .plan { p.mode = .narrative }
        if p.mode != .plan { p.planSpan = nil }
        p.notes = saved.notes + current.notes.filter { !saved.notes.contains($0) }
        if p.player(p.activeID)?.present != true { p.activeID = p.present.first?.id ?? p.players.first?.id }
        return p
    }
}
