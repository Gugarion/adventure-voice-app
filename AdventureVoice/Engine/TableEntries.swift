import Foundation

// MARK: The story as other phones see it (the rest of the table state is built in Multiplayer/NearbyTable.swift)

extension GameSession {
    /// How many of the latest turns go to other phones with each state.
    static let tableEntryCount = 40

    /// The latest turns as a joined phone or the shared screen shows them: the DM's text without its markers, the
    /// options (this phone's player's own ones, `keys`, in a round where each player has their own) and the
    /// speaker-tagged text for reading aloud on the latest DM turn only, a closed vote as its result, and the
    /// fate check drawn for a move, so every phone shows the same "Fate: ..." line as the host, and the DM's notes
    /// from Apply now. After Apply now the latest turn's options are already the new ones (rebuildEntries).
    /// Session zero isn't sent once the story has begun: other phones show the story from Chapter 1.
    /// Speakers outside `speakers` (names by key) go without their key: in the text read aloud they have the alias
    /// their voice is listed under (TableVoiceSet.addAliases).
    static func tableEntries(_ entries: [Entry], latest: Int?, keys: [String], speakers: [String: String], story: UUID) -> [TableEntry] {
        storyEntries(entries).suffix(tableEntryCount).map { e in
            TableEntry(id: e.id, dm: e.role == .dm, text: e.role == .dm ? (e.parsed?.body ?? e.text) : e.text,
                       options: e.id == latest ? (e.parsed?.options(for: keys) ?? []).map { TableOption(letter: $0.letter, text: $0.text) } : [],
                       spoken: e.id == latest ? readAloud(e, keys: keys, speakers: speakers, story: story) : nil,
                       result: e.result, fate: e.fate,
                       notes: e.notes.isEmpty ? nil : e.notes, speech: tableSpeech(e.parsed, speakers: speakers))
        }
    }

    private static func readAloud(_ e: Entry, keys: [String], speakers: [String: String], story: UUID) -> String {
        guard e.role == .dm else { return e.text }
        return SpeechMarks.hidingSpeakers(TurnParser.spoken(e.text, keys: keys), except: speakers, story: story)
    }

    /// Who says what in a turn as other phones get it; nil when nobody speaks.
    static func tableSpeech(_ turn: ParsedTurn?, speakers: [String: String]) -> [SpeechMark]? {
        guard let turn, !turn.speech.isEmpty else { return nil }
        return SpeechMarks.known(turn.speech, to: speakers)
    }

    /// The names story text may show beside a speaker's words, by key: only people a reader of these cards may know.
    func speakerNames(for cards: [WorldCard]) -> [String: String] { speakers(for: cards).names }

    /// Those names, and the sheet each one's face is cut from (a file in the story's art folder), by key.
    func speakers(for cards: [WorldCard]) -> (names: [String: String], sheets: [String: String]) {
        var names: [String: String] = [:], sheets: [String: String] = [:]
        for v in looks(for: cards) where !v.name.trimmingCharacters(in: .whitespaces).isEmpty {
            let key = v.key.lowercased()
            guard names[key] == nil else { continue }
            names[key] = v.name
            sheets[key] = v.faceSheet
        }
        return (names, sheets)
    }

    /// The names every phone may show: the whole table's, so the turns are the same for everyone.
    var tableSpeakers: [String: String] { speakerNames(for: worldCards(for: nil)) }

    /// The rows of the phone running the story, for its stage (SceneStageRules).
    static func stageRows(_ entries: [Entry]) -> [SceneStageRules.Row] {
        entries.map { e in
            SceneStageRules.Row(id: e.id, isDM: e.role == .dm, turn: e.dmTurn, hasWords: SceneStageRules.hasWords(e.parsed?.body ?? e.text))
        }
    }

    /// The move that answered each DM turn, by the turn's id. Not a vote's: its own card shows what went ahead.
    static func replies(_ entries: [Entry]) -> [Int: String] {
        replies(entries.map { (id: $0.id, dm: $0.role == .dm, text: $0.text, vote: $0.result != nil) })
    }

    static func replies(_ entries: [TableEntry]) -> [Int: String] {
        replies(entries.map { (id: $0.id, dm: $0.dm, text: $0.text, vote: $0.result != nil) })
    }

    private static func replies(_ rows: [(id: Int, dm: Bool, text: String, vote: Bool)]) -> [Int: String] {
        var out: [Int: String] = [:]
        var next: (text: String, vote: Bool)?
        for r in rows.reversed() {
            if !r.dm { next = (text: r.text, vote: r.vote) } else if let next, !next.vote { out[r.id] = next.text }
        }
        return out
    }

    /// The latest DM turn as one player gets it, when it has options written for each player: for their own sealed
    /// file in iCloud, since the table's file there is one for everyone.
    func ownLatestEntry(for p: PartyPlayer) -> TableEntry? {
        guard let turn = latestDMTurn, turn.parsed?.playerOptions.isEmpty == false else { return nil }
        return Self.tableEntries([turn], latest: turn.id, keys: p.optionKeys, speakers: tableSpeakers, story: story.id).last
    }

    /// The latest turns as the story told them to everyone, speaker tags included: without any player's own options
    /// or the scene line, which may name someone nobody has met. Worked out again only when a turn changes; the turn
    /// being written is added each time.
    func toldTexts() -> [String] {
        let raw = Self.storyEntries(entries).suffix(Self.tableEntryCount).map(\.text)
        if toldCache?.raw != raw { toldCache = (raw, raw.map { TurnParser.spoken($0, keys: []) }) }
        return (toldCache?.told ?? []) + (liveText.isEmpty ? [] : [TurnParser.spoken(liveText, keys: [])])
    }
}

extension VisualEntry {
    /// The sheet this character's face can be cut from. Not a kind's or a design's, nor a scene picked as the reference.
    /// Always the look they were first met with, so a face stays the same through a chapter's changes.
    var faceSheet: String? { kind == "character" && sheet == true ? referenceImage : nil }
}
