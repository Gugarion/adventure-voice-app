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
    /// Moves on their way to the DM, or waiting for "Try again". The app may close before the turn ends.
    var moves: [UnsentMove] = []
    /// How long the conversation was before the turn that carries the last of `moves`: if the app closed in the
    /// middle of it, what the turn had added goes, so the words aren't in the story as well.
    var turnStart: Int?
    private var secrets: [String: String] = [:]
    private var confessionals: [String: String] = [:]      // "" is the solo player

    init() {}

    init(draft: String, secrets: [UUID: String], confessions: [UUID?: String], moves: [UnsentMove] = [],
         turnStart: Int? = nil) {
        self.draft = draft
        self.moves = moves
        self.turnStart = turnStart
        for (id, text) in secrets where !text.isEmpty { self.secrets[id.uuidString] = text }
        for (id, text) in confessions where !text.isEmpty { confessionals[id?.uuidString ?? ""] = text }
    }

    var isEmpty: Bool { draft.isEmpty && moves.isEmpty && secrets.isEmpty && confessionals.isEmpty }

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
