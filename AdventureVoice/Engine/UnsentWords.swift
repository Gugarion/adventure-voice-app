import Foundation

/// A player's own words on their way to the DM. They go back to that player if they don't arrive: a secret move to
/// its private screen, a move from another phone (`away`) to that player's messages, the rest to the text box.
struct UnsentMove: Codable, Equatable {
    var player: UUID?                   // nil: the solo player
    var words: String
    var secret: Bool
    var away: Bool
}

/// Words written in a story but not sent yet: the reply box, secret moves and confessionals, each player's own.
/// They're saved with the story, so leaving it, or the app closing, loses none of them.
struct UnsentWords: Codable, Equatable {
    var draft = ""
    /// Moves that failed and wait for "Try again".
    var moves: [UnsentMove] = []
    /// The turn on its way to the DM, with everything it took along. The app may close before it ends.
    var turn: TurnOnItsWay?
    /// This round's moves that wait for the others, by player, and who was at the table for them.
    private var round: [String: String]?
    private var roundPlayers: [String]?
    /// A turn that carried what waits (this round, a vote, reactions) failed or was cancelled: opening the story
    /// again doesn't send it.
    private var held: Bool?
    /// The same for the moves of players on their own time.
    private var ownTimeHeld: Bool?
    /// The DM hasn't opened the chapter yet: opening the story again doesn't ask by itself.
    private var openingHeld: Bool?
    /// Interview answers from other phones that came while the DM was writing.
    private var interviews: [String: [String]]?
    /// The changes waiting for the DM that a person wrote, not the app.
    private var typedNotes: [String]?
    private var secrets: [String: String] = [:]
    private var confessionals: [String: String] = [:]      // "" is the solo player

    init() {}

    init(draft: String, secrets: [UUID: String], confessions: [UUID?: String], moves: [UnsentMove] = [],
         turn: TurnOnItsWay? = nil, round: [UUID: String] = [:], roundPlayers: Set<UUID> = [],
         held: Bool = false, ownTimeHeld: Bool = false,
         typedNotes: [String] = [], openingHeld: Bool = false, interviews: [UUID: [String]] = [:]) {
        self.draft = draft
        self.moves = moves
        self.turn = turn
        self.held = held ? true : nil
        self.ownTimeHeld = ownTimeHeld ? true : nil
        self.openingHeld = openingHeld ? true : nil
        if !interviews.isEmpty {
            self.interviews = Dictionary(uniqueKeysWithValues: interviews.map { ($0.key.uuidString, $0.value) })
        }
        self.typedNotes = typedNotes.isEmpty ? nil : typedNotes
        if !round.isEmpty {
            self.round = Dictionary(uniqueKeysWithValues: round.map { ($0.key.uuidString, $0.value) })
            self.roundPlayers = roundPlayers.map(\.uuidString).sorted()
        }
        for (id, text) in secrets where !text.isEmpty { self.secrets[id.uuidString] = text }
        for (id, text) in confessions where !text.isEmpty { confessionals[id?.uuidString ?? ""] = text }
    }

    var isEmpty: Bool {
        turn == nil && draft.isEmpty && moves.isEmpty && secrets.isEmpty && confessionals.isEmpty && (round ?? [:]).isEmpty
            && !isHeld && !ownTimeIsHeld && notesTyped.isEmpty && !openingIsHeld && (interviews ?? [:]).isEmpty
    }

    var isHeld: Bool { held ?? false }
    var ownTimeIsHeld: Bool { ownTimeHeld ?? false }
    var openingIsHeld: Bool { openingHeld ?? false }
    var interviewAnswers: [UUID: [String]] {
        var out: [UUID: [String]] = [:]
        for (key, texts) in interviews ?? [:] { if let id = UUID(uuidString: key) { out[id] = texts } }
        return out
    }
    var notesTyped: [String] { typedNotes ?? [] }

    var roundMoves: [UUID: String] {
        var out: [UUID: String] = [:]
        for (key, text) in round ?? [:] { if let id = UUID(uuidString: key) { out[id] = text } }
        return out
    }

    var roundOf: Set<UUID> { Set((roundPlayers ?? []).compactMap(UUID.init(uuidString:))) }

    var secretMoves: [UUID: String] {
        var out: [UUID: String] = [:]
        for (key, text) in secrets { if let id = UUID(uuidString: key) { out[id] = text } }
        return out
    }

    var confessions: [UUID?: String] {
        var out: [UUID?: String] = [:]
        for (key, text) in confessionals {
            if key.isEmpty { out[UUID?.none] = text } else if let id = UUID(uuidString: key) { out[id] = text }
        }
        return out
    }
}
