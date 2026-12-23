#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// The host stepping the story back past turns other players took from their own phones. Those players are
/// asked, with no clock: it goes ahead once they all agree, and anyone saying no keeps the story as it is.
/// Stepping back only over the host's own turns (or turns played on the host's phone) asks nobody.
struct UndoProposal: Codable, Hashable {
    var pointID: UUID
    var label: String              // "before Sam's move"
    var redo = false               // the DM's reply is made again rather than the move given back
    var reason: String? = nil      // why, if the host said: the DM learns from it
    var by: UUID? = nil            // a player taking back their own move (nil: the host stepped back)
    var asking: [UUID] = []        // the players whose turns it takes back
    var agreed: [UUID] = []
    var waitingOn: [UUID] { asking.filter { !agreed.contains($0) } }
}

/// Plain rules for stepping a story back to before a move: always linear, no branches, no redo.
enum RewindRules {
    /// Who to ask before stepping back over turns taken by `actors` (each turn's speaker and anyone acting in
    /// it, oldest first): players on their own phones, not the host, each once.
    static func playersToAsk(_ actors: [[UUID]], host: UUID?, onOwnPhone: Set<UUID>) -> [UUID] {
        var out: [UUID] = []
        for id in actors.joined() where id != host && onOwnPhone.contains(id) && !out.contains(id) { out.append(id) }
        return out
    }

    /// The note the DM gets when the host says why they stepped back, so it doesn't make the same misstep.
    static func reasonNote(_ reason: String, label: String, redo: Bool) -> String {
        let what = redo ? "asked for a new reply to \(label)" : "stepped the story back to before \(label)"
        return "The host \(what), because: \(reason). Take this as feedback on how you're playing the story and its characters, and carry it forward; if it says something about how a player wants their character played, update their profile with update_party."
    }

    /// Restore points kept per story (the newest ones).
    static let kept = 50

    /// A short fingerprint of a saved message, to check a chapter's conversation still starts the same way.
    static func digest(_ message: DMMessage) -> String { digest(encoded: message) }

    /// The fingerprint of a message as chapters were saved before 2.0 (restore points made then hold these).
    static func digest(_ message: JSON) -> String { digest(encoded: message) }

    private static func digest<T: Encodable>(encoded value: T) -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        let data = (try? e.encode(value)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// A fingerprint of a text (a bible), so identical versions are stored once.
    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether `messages` still holds the conversation a restore point was taken from: at least `count`
    /// messages, the last of which is the one it fingerprinted. A point made before 2.0 fingerprinted the
    /// message in the chapter's older file (`older`, read back by `read`): it still matches when that message
    /// is the one the conversation holds now.
    static func matches(_ messages: [DMMessage], count: Int, lastDigest: String?,
                        older: [JSON]? = nil, read: (JSON) -> DMMessage? = { _ in nil }) -> Bool {
        guard count >= 0, messages.count >= count else { return false }
        guard count > 0, let lastDigest else { return true }
        if digest(messages[count - 1]) == lastDigest { return true }
        guard let older, older.count >= count, digest(older[count - 1]) == lastDigest else { return false }
        return read(older[count - 1]) == messages[count - 1]
    }

    /// The newest `keep` items stay; the rest go (oldest first in the list).
    static func prune<T>(_ list: [T], keep: Int = kept) -> (kept: [T], dropped: [T]) {
        guard list.count > keep else { return (list, []) }
        return (Array(list.suffix(keep)), Array(list.prefix(list.count - keep)))
    }

    /// What a restore point is called when its move isn't everyone's to read.
    static let neutralLabel = "the last turn"

    /// A saved label as the list and the other phones show it: stories played before secret moves were kept out of
    /// the labels may still hold one.
    static func shown(_ label: String) -> String { label.contains("[[") ? neutralLabel : label }

    /// What a restore point is called in the list: who moved and the first line of what they did. A secret move
    /// ("[[secret from Name]] ...") names neither: the players asked to agree read the label.
    static func label(_ text: String, speaker: String?) -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[[") else { return neutralLabel }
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
        p.turnHours = current.turnHours
        p.voicesLocked = current.voicesLocked
        p.screenSound = current.screenSound
        p.voteLimit = current.voteLimit
        p.hiddenVotes = current.hiddenVotes
        p.yourCall = current.yourCall
        p.tableMood = current.tableMood
        p.style = current.style
        p.styleVote = current.styleVote
        p.proposedStyle = current.proposedStyle
        p.mood = [:]
        p.removedPhones = current.removedPhones
        p.cloudShareURL = current.cloudShareURL
        p.skipVote = nil
        p.choice = nil
        p.interviews = current.interviews           // private interviews carry on; they aren't story turns
        p.interviewsStart = current.interviewsStart
        if saved.interviewsStart && !current.interviewsStart {
            // The turn that took the finished characters to the DM is undone: they wait to be sent again.
            p.interviews = saved.interviews.merging(current.interviews) { _, now in now }
            p.interviewsStart = true
        }
        p.players = current.players.map { now in
            guard var then = saved.player(now.id) else { return now }
            then.name = now.name
            then.present = now.present
            then.ownTime = now.ownTime
            then.deviceID = now.deviceID
            then.dials = now.dials
            then.hardLines = now.hardLines
            then.autopilot = now.autopilot
            then.arc = now.arc
            then.arcOffered = now.arcOffered
            then.inbox += now.inbox.filter { b in b.returned == true && !then.inbox.contains { $0.id == b.id } }
            return then
        }
        if p.mode.isOneShot { p.mode = .narrative }
        if !p.mode.isOneShot { p.planSpan = nil }
        // A goodbye since then is about the turns being undone; whoever left is worked out again below.
        p.notes = saved.notes + current.notes.filter { !saved.notes.contains($0) && !Party.isGoodbye($0) }
        for gone in saved.players where current.player(gone.id) == nil && !p.dropArrival(of: gone.name) {
            p.notes.append(Party.goodbye(gone))
        }
        p.corrections = saved.corrections + current.corrections.filter { c in !saved.corrections.contains { $0.id == c.id } }
        if p.player(p.activeID)?.present != true { p.activeID = p.present.first?.id ?? p.players.first?.id }
        return p
    }
}
