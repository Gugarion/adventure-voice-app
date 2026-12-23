import Foundation

/// A turn that was sent and hasn't landed yet: how the story stood, and everything the turn took along. It's saved
/// before anything is cleared for the turn, so a turn that fails, and one the app was closed in, are put back from
/// the same record. The heavy half (the bibles, the world, the pictures) is the restore point with the same id.
struct TurnOnItsWay: Codable, Equatable {
    var id: UUID                            // its restore point's too
    /// The conversation before the turn.
    var chapter: Int
    var count: Int
    var last: String?                       // the fingerprint of the message before the turn, if there is one
    var opening: String                     // the fingerprint of the turn's own first message
    /// Players can step back to before this turn once it landed (not to before the story's first words).
    var listed = true
    /// What it changes as it goes.
    var story: StoryMeta
    var party: Party
    var frameworkNotes: String?
    /// What it took along.
    var hostNotes: [String] = []
    var typedNotes: [String] = []
    var rulesWaiting = false
    var move: UnsentMove?                   // the player's own words
    var round: [String: String] = [:]       // a round's moves, by player
    var roundPlayers: [String] = []
    var votes: [String: String] = [:]       // written into the vote this turn closed
    var votesSent = false                   // the turn is that vote's own message
    var fromClash: [String: String] = [:]   // answers to a clash that a skip or a secret move leaves behind
    var carriesWaiting = false              // it carries a round, a vote or the like (`settleWaiting`)
    var held = false                        // what waited was held as the turn began: if it fails, it still is
    var applyNow = false
    /// The fingerprints of the two texts other stories share, as this turn's tools left them. Each goes back only
    /// if nobody else changed it since.
    var savedUniverse: String?
    var savedFramework: String?
    /// What its tools changed in the story, so that only that is undone.
    var changes = DMChanges()

    /// Where the saved conversation says the turn got to.
    enum Outcome: Equatable {
        case landed         // the DM's answer is saved: only the clearing up is left
        case onItsWay       // it goes back
        case elsewhere      // the story went on without it: only the words go back
    }

    /// `messages` is the saved conversation of `current`, the chapter the story is in.
    func outcome(_ messages: [DMMessage], chapter current: Int) -> Outcome {
        guard current == chapter, messages.count >= count,
              (count == 0 ? nil : RewindRules.digest(messages[count - 1])) == last else { return .elsewhere }
        guard messages.count > count else { return .onItsWay }
        guard RewindRules.digest(messages[count]) == opening else { return .elsewhere }
        // A DM message that still asks for a tool isn't the end of a turn.
        guard let end = messages.last, end.role == .dm, end.toolCalls.isEmpty else { return .onItsWay }
        return .landed
    }

    static func keyed(_ words: [UUID: String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: words.map { ($0.key.uuidString, $0.value) })
    }

    static func byPlayer(_ words: [String: String]) -> [UUID: String] {
        var out: [UUID: String] = [:]
        for (key, text) in words { if let id = UUID(uuidString: key) { out[id] = text } }
        return out
    }

    var roundMoves: [UUID: String] { Self.byPlayer(round) }
    var wordsInVote: [UUID: String] { Self.byPlayer(votes) }
    var leftFromClash: [UUID: String] { Self.byPlayer(fromClash) }
    var roundOf: Set<UUID> { Set(roundPlayers.compactMap(UUID.init(uuidString:))) }
}
