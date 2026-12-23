import Foundation

/// A move a player makes from their own phone, however it arrives (nearby or over iCloud).
enum TableMove: Equatable {
    case say(String)
    case secret(String)
    case react(String)
    case skip
    case skipVote(Bool)
    case readInbox
    case ask(question: String, term: String?)
    case present(Bool)
    case limits(dials: [String: Int], hardLines: String, autopilot: String)
    case objectUndo                             // "don't step the story back"
    case agreeUndo                              // "yes, step back past my turn"
    case characterPhoto(Data)                   // a photo to draw their character from
    case characterLook(String, changed: Bool)   // their character's look changed in the story, or needs a fix
    case choice(ChoiceAction)                   // a vote, reaction, added option, stance or Meanwhile move
    case retouch(entry: Int, fix: String, outcome: Bool)   // "that's not what my character would do"
    case arc(ArcCard?)                          // their character's arc card (nil: skipped for now)
    case confess(String)                        // a Confessional, for the DM alone
    case interview(String)                      // an answer in their private character interview
    case mood(String)                           // an emoji on the DM's latest turn (table mood)
    case reactOption(turn: Int, letter: String, emoji: String)   // an emoji on one of a turn's options, vote or no vote, live or not
    case proposeStyle(String)                   // a table style to vote on
    case styleVote(Bool)                        // their vote on a proposed table style
    case face(FaceRecipe?)                      // how their reaction faces are drawn (nil: back to the automatic one)
    case faceSource(ofPlayer: Bool, about: String)   // whose face their reactions show (themself or their character), and how they describe themself
    case takeBack                               // take back their last move (the undo consent flow asks the others)
    case wantPicture(Int)                       // ask the host's phone to paint this turn (TableEntry id)
    case pronounce(String)                      // how their character's name is said
    case correct(String)                        // "That's not right" on the Story so far page
}

/// What the host's phone does with a move.
enum TableAction: Equatable {
    case none
    case act(UUID, String)                      // live: the move goes to the DM (waits while the DM is busy)
    case secret(UUID, String)                   // live: a secret move (waits while the DM is busy)
    case ownTimeMove(UUID, String)              // on their own time: kept for the round
    case ownTimeSecret(UUID, String)
    case react(UUID, String)
    case requestSkip(UUID)
    case ownTimeSkip(UUID)
    case voteSkip(UUID, Bool)
    case ownTimeSkipVote(UUID, Bool)
    case markRead(UUID)
    case ask(UUID, question: String, term: String?)
    case setPresent(UUID, Bool)
    case setOwnTime(UUID, Bool)                 // on their own time: back, or taking a break
    case limits(UUID, dials: [String: Int], hardLines: String, autopilot: String)
    case objectUndo(UUID)
    case agreeUndo(UUID)
    case characterPhoto(UUID, Data)
    case characterLook(UUID, String, changed: Bool)
    case choice(UUID, ChoiceAction)
    case retouch(UUID, entry: Int, fix: String, outcome: Bool)
    case arc(UUID, ArcCard?)
    case confess(UUID, String)
    case interview(UUID, String)
    case mood(UUID, String)
    case reactOption(UUID, turn: Int, letter: String, emoji: String)
    case proposeStyle(UUID, TableStyle)
    case styleVote(UUID, Bool)
    case face(UUID, FaceRecipe?)
    case faceSource(UUID, Bool, String)
    case takeBack(UUID)
    case wantPicture(UUID, Int)
    case pronounce(UUID, String)
    case correct(UUID, String)                  // "That's not right" on the Story so far page, for the DM's next turn
    case late(UUID, String)                    // words for a vote that has closed: their player gets them back
    case tooLong(UUID)                          // a move over the length limit (an older app): the host is told, nothing is cut

    /// The player the action came from.
    var player: UUID? {
        switch self {
        case .none: return nil
        case .act(let id, _), .secret(let id, _), .ownTimeMove(let id, _), .ownTimeSecret(let id, _), .react(let id, _),
             .voteSkip(let id, _), .ownTimeSkipVote(let id, _), .ask(let id, _, _), .setPresent(let id, _),
             .setOwnTime(let id, _), .limits(let id, _, _, _), .characterPhoto(let id, _),
             .characterLook(let id, _, _), .choice(let id, _), .retouch(let id, _, _, _), .arc(let id, _),
             .confess(let id, _), .interview(let id, _), .mood(let id, _),
             .proposeStyle(let id, _), .styleVote(let id, _), .face(let id, _), .wantPicture(let id, _), .pronounce(let id, _),
             .faceSource(let id, _, _), .reactOption(let id, _, _, _), .correct(let id, _):
            return id
        case .requestSkip(let id), .ownTimeSkip(let id), .markRead(let id), .objectUndo(let id), .agreeUndo(let id), .takeBack(let id),
             .tooLong(let id), .late(let id, _):
            return id
        }
    }

    /// A secret move, for the "still busy" message.
    var isSecret: Bool { if case .secret = self { return true }; return false }
}

/// The table's rules for moves from other phones, the same for every way of joining. The transports only
/// work out which seat a move came from (a nearby phone's connection, or a signed move over iCloud)
/// and deliver it.
enum TableMoveRules {
    static let maxPronunciationLength = 60

    /// What the host's phone answers to a move that came while the DM was busy. The phone that sent it knows it by
    /// these words and gives its player the move back, so they stay as they are (older versions send them too).
    static let busy = "The DM is still busy. Try again in a moment."
    static let secretBusy = "The DM is still busy. Try your secret move again in a moment."

    /// The action for a move from the phone playing `player` (nil: it hasn't picked a character yet).
    static func action(for typed: TableMove, player: UUID?, live: Bool, party: Party) -> TableAction {
        guard let id = player else { return .none }
        let move = typed.cleaned
        if move.isOverLimit { return .tooLong(id) }
        switch move {
        case .say(let text): return live ? .act(id, text) : .ownTimeMove(id, text)
        case .secret(let text): return live ? .secret(id, text) : .ownTimeSecret(id, text)
        case .react(let answer): return .react(id, answer)
        case .skip:
            if live { return .requestSkip(id) }
            return party.ownTimeSkips.contains(id.uuidString) ? .none : .ownTimeSkip(id)
        case .skipVote(let yes): return live ? .voteSkip(id, yes) : .ownTimeSkipVote(id, yes)
        case .readInbox: return .markRead(id)
        case .ask(let q, let term): return .ask(id, question: q, term: term)
        case .correct(let raw): return StorySoFar.cleanCorrection(raw).map { .correct(id, $0) } ?? .none
        case .present(let here): return live ? .setPresent(id, here) : .setOwnTime(id, here)
        case .limits(let dials, let hardLines, let autopilot):
            return .limits(id, dials: dials, hardLines: hardLines, autopilot: autopilot)
        case .objectUndo: return .objectUndo(id)
        case .agreeUndo: return .agreeUndo(id)
        case .characterPhoto(let data): return CharacterPhotoRules.acceptable(byteCount: data.count) ? .characterPhoto(id, data) : .none
        case .characterLook(let text, let changed):
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .none : .characterLook(id, t, changed: changed)
        case .choice(let a):
            // Party choice is for the players here live; on their own time, moves ride along with the round.
            if live && party.choice != nil { return .choice(id, a) }
            switch a {                           // the vote closed first: what they wrote goes back to them
            case .add(let raw), .meanwhile(let raw), .assist(_, let raw):
                let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? .none : .late(id, t)
            default: return .none
            }
        case .retouch(let entry, let fix, let outcome):
            let t = fix.trimmingCharacters(in: .whitespacesAndNewlines)
            return party.yourCall && !t.isEmpty ? .retouch(id, entry: entry, fix: t, outcome: outcome) : .none
        case .arc(let card):
            return .arc(id, card)
        case .confess(let text):
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .none : .confess(id, t)
        case .proposeStyle(let name):
            return TableStyle.named(name).map { .proposeStyle(id, $0) } ?? .none
        case .styleVote(let yes):
            return party.styleVote != nil ? .styleVote(id, yes) : .none
        case .takeBack: return .takeBack(id)
        case .wantPicture(let entry): return .wantPicture(id, entry)
        case .pronounce(let raw):
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .none : .pronounce(id, t)
        case .face(let recipe):
            return .face(id, recipe?.normalized())
        case .faceSource(let ofPlayer, let about):
            return .faceSource(id, ofPlayer, ReactionFaceRules.cleanAboutMe(about))
        case .reactOption(let turn, let letter, let emoji):
            // Not only for players here live: it waits with the turn for whoever opens the story next.
            let e = emoji.trimmingCharacters(in: .whitespaces)
            return party.isMultiplayer && !e.isEmpty && e.count <= 2 && !letter.isEmpty && letter.count <= 4
                ? .reactOption(id, turn: turn, letter: letter, emoji: e) : .none
        case .mood(let emoji):
            let e = emoji.trimmingCharacters(in: .whitespaces)
            return party.tableMood && !e.isEmpty && e.count <= 2 ? .mood(id, e) : .none
        case .interview(let text):
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .none : .interview(id, t)       // with no interview running, its player is told
        }
    }

    /// Moves that go to the DM and wait while it's busy (or while a check-in, a clash or a Snap waits on
    /// someone else). Only these keep their place in line: a vote, a reaction or anything else from the same
    /// phone never waits behind them. One waiting move used to hold up every move after it, from every phone.
    static func waitsForDM(_ move: TableMove) -> Bool {
        switch move {
        case .say, .secret: return true
        default: return false
        }
    }

    /// Whether a phone may take a player's seat: the player exists, isn't the host, and no other phone has it.
    static func canClaim(_ id: UUID, party: Party, heldByAnotherPhone: Bool) -> Bool {
        party.player(id) != nil && id != party.hostID && !heldByAnotherPhone
    }

    /// Present players who haven't given their move yet in an encounter or a planning round.
    static func waitingFor(_ party: Party, declared: Set<UUID>) -> [PartyPlayer] {
        party.present.filter { !declared.contains($0.id) }
    }

    /// Everyone here has given their move, so the round can go to the DM.
    static func roundReady(_ party: Party, declared: Set<UUID>) -> Bool {
        !declared.isEmpty && waitingFor(party, declared: declared).isEmpty
    }

    /// The message that sends a round's moves to the DM. A planning round also carries the shared-clock rule.
    static func roundMessage(_ party: Party, moves: [UUID: String]) -> String {
        let lines = party.players.compactMap { p in moves[p.id].map { "\(p.label): \($0)" } }
        let missing = waitingFor(party, declared: Set(moves.keys)).map(\.name)
        if party.mode == .montage {
            let span = party.planSpan ?? "the time that passes"
            var text = "Montage lines for \(span):\n" + lines.joined(separator: "\n")
            if !missing.isEmpty { text += "\n(\(missing.joined(separator: ", ")) gave no line: give their characters something fitting.)" }
            text += "\n[Tell this span as a short montage, a beat for each character woven together, then stop at the next real choice.]"
            return text
        }
        guard party.mode == .plan else {
            var text = "Moves this round:\n" + lines.joined(separator: "\n")
            if !missing.isEmpty { text += "\n(\(missing.joined(separator: ", ")) held back this round.)" }
            return text
        }
        let span = party.planSpan ?? "the next stretch of story time"
        var text = "Plans for \(span):\n" + lines.joined(separator: "\n")
        if !missing.isEmpty {
            text += "\n(\(missing.joined(separator: ", ")) didn't give a plan in time: play their characters the way their profile and what they were doing suggest.)"
        }
        text += "\n[Play these out together, interleaved, for that span only. Move the clock no further than it, then stop where a player has a real choice. Record what each character is busy with using update_party activities.]"
        return text
    }

    /// The player already called exactly this (ignoring case), so a new player can't take the name.
    static func nameTaken(_ name: String, in party: Party) -> PartyPlayer? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard let existing = party.find(n), existing.name.lowercased() == n.lowercased() else { return nil }
        return existing
    }
}

/// How a player at the table is shown in the Players list.
enum TableSeatRules {
    static func status(present: Bool, ownTime: Bool) -> String {
        if ownTime { return "Playing on their own time" }
        return present ? "Here" : "Away, on autopilot"
    }
}

/// How long a round lasts for players on their own time.
enum TableRoundRules {
    static let choices = [4, 12, 24, 48, 168]

    static func label(_ hours: Int) -> String {
        switch hours {
        case 168: return "1 week"
        case let h where h % 24 == 0: return h == 24 ? "1 day" : "\(h / 24) days"
        default: return hours == 1 ? "1 hour" : "\(hours) hours"
        }
    }
}

// MARK: Typed text from other phones (TypedText)

extension TableMove {
    /// The move with every word a person typed or said cleaned (TypedText.clean), so nothing from another phone
    /// can pass for one of the app's own [[notes]] to the DM.
    var cleaned: TableMove {
        let c = TypedText.clean
        switch self {
        case .say(let t): return .say(c(t))
        case .secret(let t): return .secret(c(t))
        case .react(let t): return .react(c(t))
        case .ask(let q, let term): return .ask(question: c(q), term: term.map(c))
        case .limits(let d, let h, let a): return .limits(dials: d, hardLines: c(h), autopilot: c(a))
        case .characterLook(let t, let changed): return .characterLook(c(t), changed: changed)
        case .choice(let a): return .choice(a.cleaned)
        case .retouch(let e, let fix, let o): return .retouch(entry: e, fix: c(fix), outcome: o)
        case .arc(let card?):
            var a = card
            a.want = c(a.want); a.flaw = c(a.flaw); a.line = c(a.line)
            a.bonds = a.bonds.mapValues(c)
            return .arc(a)
        case .confess(let t): return .confess(c(t))
        case .interview(let t): return .interview(c(t))
        case .faceSource(let ofPlayer, let about): return .faceSource(ofPlayer: ofPlayer, about: c(about))
        case .pronounce(let t): return .pronounce(c(t))
        default: return self
        }
    }

    /// Words longer than the app takes. The text box on every phone holds them back, so only an older app sends
    /// them; they are refused whole rather than cut.
    var isOverLimit: Bool {
        let over = { (t: String) in TypedText.isOverLimit(t) }
        switch self {
        case .say(let t), .secret(let t), .correct(let t), .confess(let t), .interview(let t): return over(t)
        case .characterLook(let t, _): return over(t)
        case .retouch(_, let fix, _): return over(fix)
        case .limits(_, let hardLines, let autopilot): return over(hardLines) || over(autopilot)
        case .choice(let a): return a.isOverLimit
        case .arc(let card?): return [card.want, card.flaw, card.line].contains(where: over) || card.bonds.values.contains(where: over)
        case .ask(let q, _): return TypedText.isOverLimit(q, limit: TypedText.limit + AskRequest.passageRoom)
        case .pronounce(let t): return TypedText.isOverLimit(t, limit: TableMoveRules.maxPronunciationLength)
        case .faceSource(_, let about): return TypedText.isOverLimit(about, limit: ReactionFaceRules.maxAboutMe)
        default: return false
        }
    }
}

extension ChoiceAction {
    /// An added option, a Meanwhile move or a Help or Hinder line longer than the app takes.
    var isOverLimit: Bool {
        switch self {
        case .add(let t), .meanwhile(let t), .assist(_, let t): return TypedText.isOverLimit(t)
        default: return false
        }
    }

    /// The action with a player's own words cleaned (TypedText.clean): an added option, a Meanwhile move, a
    /// Help or Hinder line.
    var cleaned: ChoiceAction {
        switch self {
        case .add(let t): return .add(TypedText.clean(t))
        case .meanwhile(let t): return .meanwhile(TypedText.clean(t))
        case .assist(let help, let t): return .assist(help: help, text: TypedText.clean(t))
        default: return self
        }
    }
}
