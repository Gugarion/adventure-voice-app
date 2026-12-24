import Foundation

/// One thing that happened at the table, kept for the end-of-chapter recap and the DM's sense of the table
/// (who voted against the party, whose idea won, what made everyone laugh). Stored on the host's phone with
/// the story, and read for the end-of-chapter Crawl (Crawl.swift). Secret moves are never logged.
struct TableEvent: Codable, Hashable {
    enum Kind: String, Codable {
        case options        // the DM's options for a turn: `text` holds them, one "A) ..." line each
        case move           // a player's move: `detail` is the option letter it picked, if it picked one
        case vote           // a vote: `text` is what was voted on ("skip", or an option's letter), `detail` the answer
        case reaction       // a reaction to another player's plan: `text` is the answer
        case undo           // the story stepped back: `text` is where to, `detail` the optional reason
        case added          // a player added an option to a Party choice: `text` is the option
        case stance         // how a player goes along if outvoted: `text` is the stance
        case meanwhile      // a player's private Meanwhile move: `text` is the move
        case yourCall       // a player answered a check-in: `text` is their answer
        case retouch        // "that's not what my character would do": `text` is the fix, `detail` telling or outcome
        case arc            // a player set or skipped their arc card
        case assist         // Help or Hinder during a Spotlight: `text` is the line, `detail` help or hinder
        case claim          // "this should be my call" or "let's all weigh in"
        case confessional   // what a character is really thinking, told to the DM alone
        case emoji          // an emoji reaction: `text` is the emoji, `detail` the option letter (or "turn" for the DM's turn)
        case decided        // a Party choice or Spotlight closed: `text` is what won, `detail` its letter; `player` the idea's author
    }
    var id = UUID()
    var at = Date()
    var chapter: Int
    var turn: Int                   // how many messages the chapter had when it happened
    var kind: Kind
    var player: UUID?
    var text: String
    var detail: String? = nil
}

enum TableLog {
    /// Events kept per story, so the file stays small over a long novel. Whole chapters go, the oldest first, and
    /// never the newest one: a chapter the log still has is all there (Crawl's awards count its events).
    static let kept = 5000

    /// Adds an event. A log that grew past `kept` loses its oldest chapters.
    static func appending(_ e: TableEvent, to log: [TableEvent]) -> [TableEvent] {
        var out = log + [e]
        while out.count > kept, let oldest = out.first?.chapter, oldest < e.chapter { out.removeAll { $0.chapter == oldest } }
        return out
    }

    /// The log after the story stepped back to `turn` messages into `chapter`: everything from that point on
    /// is gone, as the turns are. A full log from an older build may begin partway through a chapter: that chapter
    /// goes too, since nothing would tell it from a whole one once the log is shorter.
    static func steppedBack(_ log: [TableEvent], chapter: Int, turn: Int) -> [TableEvent] {
        let begun = log.count >= kept ? log.first?.chapter : nil
        return log.filter { ($0.chapter < chapter && $0.chapter != begun) || ($0.chapter == chapter && $0.turn < turn) }
    }

    /// The letter of the option a move picked ("B) Hide" or "b"), if any of `options` matches.
    static func optionLetter(_ move: String, options: [TurnOption]) -> String? {
        let t = move.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = t.firstMatch(of: #/^\(?([A-Ca-c])(?:[\)\.:]|$)/#) else { return nil }
        let letter = String(m.1).uppercased()
        return options.contains { $0.letter == letter } ? letter : nil
    }

    /// The options of a turn, one line each, as the log keeps them.
    static func optionsText(_ options: [TurnOption]) -> String {
        options.map { "\($0.letter)) \($0.text)" }.joined(separator: "\n")
    }
}
