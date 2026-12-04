import Foundation

/// "Your turn" alerts for players at an iCloud table. The host's phone works out who is up after each change
/// and leaves each of them a nudge record that iCloud turns into a visible notification, which reaches a
/// phone even when the app was swiped away (a silent push doesn't). Plain rules, so they're under test.
enum NudgeRules {
    struct Nudge: Equatable {
        var phone: String               // the player's phone id (TableIdentity.phoneID)
        var key: String                 // the turn it's about, so each turn is told once
        var body: String
    }

    /// The turn a status belongs to: a new DM entry, a new chapter or a different phase is a new turn. The
    /// entry's text counts too, so a turn that was undone and told again differently is told again.
    static func key(chapter: Int, lastEntry: Int?, text: String, phase: TableActivityStatus.Phase) -> String {
        "\(chapter):\(lastEntry ?? 0):\(fingerprint(text)):\(phase.rawValue)"
    }

    /// A short hash that stays the same from launch to launch (Swift's own hashValue doesn't).
    static func fingerprint(_ text: String) -> String {
        var h: UInt32 = 2_166_136_261
        for b in text.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return String(h, radix: 36)
    }

    /// The nudges to send: phones whose player is up (their move, or a vote they haven't cast) and haven't been
    /// told about this turn. When anyone can act (narrative mode), a new DM turn is everyone's opening, so the
    /// others hear that the story moved on. Never the host's own phone, and nothing while the DM is telling.
    static func due(statuses: [String: TableActivityStatus], chapter: Int, lastEntry: Int?, text: String, anyoneCanAct: Bool,
                    sent: [String: String], host: String) -> [Nudge] {
        statuses.keys.sorted().compactMap { phone in
            guard phone != host, let status = statuses[phone] else { return nil }
            let body: String
            switch status.phase {
            case .yourTurn: body = "Your turn"
            case .vote: body = "A vote is open"
            case .waiting where anyoneCanAct: body = "The story moved on"
            default: return nil
            }
            let k = key(chapter: chapter, lastEntry: lastEntry, text: text, phase: status.phase)
            guard sent[phone] != k else { return nil }
            return Nudge(phone: phone, key: k, body: body)
        }
    }

    /// Players the host is asking before an undo takes back their turn: told once per undo, ahead of any turn nudge.
    static func withUndoAsks(_ due: [Nudge], asked: [String], undo: UUID, sent: [String: String]) -> [Nudge] {
        let k = "undo:\(undo.uuidString)"
        let asks = asked.sorted().filter { sent[$0] != k }.map { Nudge(phone: $0, key: k, body: "The host wants to undo your turn") }
        return asks + due.filter { n in !asked.contains(n.phone) }
    }

    /// The newest unread private thing on a player's phone: a message from the DM, or the DM's answer to
    /// their question.
    struct Unread: Equatable {
        var phone: String
        var newest: UUID
        var answer: Bool
    }

    /// The newest unread item of an inbox, or nil when everything is read.
    static func unread(phone: String, inbox: [(id: UUID, created: Date, answer: Bool, read: Bool)]) -> Unread? {
        guard let newest = inbox.filter({ !$0.read }).max(by: { $0.created < $1.created }) else { return nil }
        return Unread(phone: phone, newest: newest.id, answer: newest.answer)
    }

    /// Private nudges: each phone hears once about its newest unread message or answer. They have their own
    /// record, so they never replace a "Your turn". Generic words only: the public database is readable.
    static func privateDue(_ unread: [Unread], sent: [String: String], host: String) -> [Nudge] {
        unread.sorted { $0.phone < $1.phone }.compactMap { u in
            guard u.phone != host else { return nil }
            let k = "inbox:\(u.newest.uuidString)"
            guard sent[u.phone] != k else { return nil }
            return Nudge(phone: u.phone, key: k, body: u.answer ? "The DM answered your question" : "A private message for you")
        }
    }

    /// The private nudge's record name: one per player per table, beside the turn nudge.
    static func privateRecordName(story: String, phone: String) -> String { recordName(story: story, phone: phone) + "-inbox" }

    /// The nudge record's name in the public database: one per player per table, overwritten each turn, so
    /// nothing piles up.
    static func recordName(story: String, phone: String) -> String { "nudge-\(story)-\(phone)" }
}
