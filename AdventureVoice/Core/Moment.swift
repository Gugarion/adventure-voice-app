import Foundation

/// How the whole table answers one turn: they choose together, one player makes the call, or everyone acts.
/// It belongs to the turn; it isn't a mode that stays on.
struct Moment: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable { case choice, call, everyone }

    var turn: Int
    var kind: Kind
    /// Votes or moves show only when the round closes. Never for a call.
    var hidden = false
    /// Everyone acts over a stretch of story time ("the week before the feast").
    var span: String?
    /// Why this isn't what the storyteller wrote. Shown on the card and told to the storyteller once.
    var changed: String?
}

/// The table rule for hiding votes and moves until the round closes.
enum HiddenRule: String, Codable, CaseIterable { case never, storyteller, always }

/// A moment line as the storyteller wrote it: `[[moment: call | player: ben | quick]]`.
struct MomentLine: Hashable {
    /// Nil when the line names no kind the app knows.
    var kind: Moment.Kind?
    var players: [String] = []
    var quick = false
    var hidden = false
    var span: String?

    init(kind: Moment.Kind?, players: [String] = [], quick: Bool = false, hidden: Bool = false, span: String? = nil) {
        self.kind = kind
        self.players = players
        self.quick = quick
        self.hidden = hidden
        self.span = span
    }

    /// - Parameter text: the line from the word "moment" on.
    init(reading text: String) {
        let parts = AskLine.parts(String(text.prefix { $0 != "]" }), after: "moment")
        kind = Moment.Kind(rawValue: AskLine.key(parts.first ?? ""))
        for part in parts.dropFirst() {
            let word = part.lowercased()
            if word.hasPrefix("hidden") {
                hidden = kind != .call
            } else if word.hasPrefix("quick") {
                quick = kind == .call
            } else if kind == .call, let names = AskLine.value(of: part, "players") ?? AskLine.value(of: part, "player") {
                players = AskLine.keys(names)
            } else if kind == .everyone, let stretch = AskLine.value(of: part, "span"), !stretch.isEmpty {
                span = stretch
            }
        }
    }
}

enum MomentRules {
    struct Reading: Hashable {
        /// Nil when nobody has to answer as a table.
        var moment: Moment?
        /// Whose call it is.
        var player: UUID?
        /// Only their own tap counts; nobody else speaks up meanwhile.
        var quick = false
        /// What the storyteller's line got wrong, for the storyteller.
        var note: String?
    }

    static let unreadable = "That moment line couldn't be read, so the table voted."
    static let nothingShared = "There were no shared options to vote on, so everyone acted."
    static let noLine = "No moment line, so everyone acted."
    static let callNeedsOptions = "A call needs options."

    /// What a turn asks of the table. A line that can't be followed never stops the table: it falls back to what
    /// the turn's options allow.
    static func moment(for turn: ParsedTurn, at number: Int, party: Party) -> Reading {
        guard party.isMultiplayer else { return Reading() }
        guard let line = turn.moment else {
            let hidden = party.hides(false)
            if !turn.playerOptions.isEmpty { return made(.everyone, number, hidden: hidden, note: noLine) }
            return turn.options.isEmpty ? Reading() : made(.choice, number, hidden: hidden)
        }
        switch line.kind {
        case .everyone:
            var reading = made(.everyone, number, hidden: party.hides(line.hidden))
            reading.moment?.span = line.span
            return reading
        case .choice:
            return choice(turn, number, line, party, why: nil)
        case .call:
            let named = party.players.filter { !Set($0.optionKeys).isDisjoint(with: line.players) }
            guard named.count == 1, let player = named.first else { return choice(turn, number, line, party, why: unreadable) }
            let theirs = "so it wasn't \(player.name)'s call: the table voted."
            if player.ownTime { return choice(turn, number, line, party, why: "\(player.name) plays on their own time, " + theirs) }
            if !player.present { return choice(turn, number, line, party, why: "\(player.name) is away, " + theirs) }
            guard !turn.options(for: player.optionKeys).isEmpty else { return Reading(note: callNeedsOptions) }
            var reading = made(.call, number)
            reading.player = player.id
            reading.quick = line.quick
            return reading
        case nil:
            return choice(turn, number, line, party, why: unreadable)
        }
    }

    /// Whether a player's vote or move in a hidden moment shows to a reader: their own always, the others' once
    /// the round is closed.
    static func shows(moveOf mover: UUID, to reader: UUID?, in moment: Moment, closed: Bool) -> Bool {
        !moment.hidden || closed || mover == reader
    }

    /// The table votes on the shared options; without any, everyone acts with their own.
    private static func choice(_ turn: ParsedTurn, _ number: Int, _ line: MomentLine, _ party: Party, why: String?) -> Reading {
        let hidden = party.hides(line.hidden)
        if !turn.options.isEmpty { return made(.choice, number, hidden: hidden, note: why) }
        if !turn.playerOptions.isEmpty { return made(.everyone, number, hidden: hidden, note: nothingShared) }
        guard let why else { return Reading() }
        return Reading(note: why == unreadable ? "That moment line couldn't be read." : callNeedsOptions)
    }

    private static func made(_ kind: Moment.Kind, _ number: Int, hidden: Bool = false, note: String? = nil) -> Reading {
        Reading(moment: Moment(turn: number, kind: kind, hidden: hidden, changed: note), note: note)
    }
}

extension Party {
    /// The table's rule. A story from before it had only the switch for hidden votes.
    var whenHidden: HiddenRule { hiddenRule ?? (hiddenVotes ? .always : .storyteller) }

    /// Whether a choice or an "everyone acts" is hidden, when the storyteller did or didn't ask for it.
    func hides(_ asked: Bool) -> Bool {
        switch whenHidden {
        case .never: return false
        case .storyteller: return asked
        case .always: return true
        }
    }
}
