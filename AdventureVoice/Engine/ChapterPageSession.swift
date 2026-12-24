import Foundation

/// A chapter's words, choices and highlights, read from the story's files or taken from the open story (Core/ChapterPages.swift).
extension ChapterPages {
    /// Reads a chapter's conversation and its share of the event log. A long chapter takes a moment: call it off the
    /// main thread. `names` are the speakers this phone may name; anyone else stays nameless, as in play.
    static func read(_ number: Int, of s: StoryMeta, store: StoryStore, names: [String: String], maySee: MaySee) -> Reading {
        let messages = store.messages(for: s, chapter: number)
        let zero = SessionZero.state(chapter: number, messages: messages, bibleWasEmpty: store.bibleWasEmpty(atStartOf: number, in: s))
        let turns = GameSession.entries(of: messages, chapter: number, zero: zero, results: [:])
        return Reading(chapter: number, words: words(turns, chapter: number, names: names, maySee: maySee),
                       choices: choices(turns, chapter: number, maySee: maySee),
                       highlights: highlights(number, party: store.party(for: s), log: store.events(for: s), zero: zero))
    }

    /// How the table played a chapter. None in solo play, since they compare the players with each other, and none for
    /// a chapter the log has partly dropped, which would be told wrong. The log never holds a secret move (TableLog),
    /// so there's nothing in it for MaySee to hold back.
    static func highlights(_ number: Int, party: Party, log: [TableEvent], zero: SessionZero.State) -> [String] {
        guard party.isMultiplayer, Crawl.holds(log, chapter: number) else { return [] }
        return Crawl.awards(SessionZero.chapterEvents(log, chapter: number, state: zero), chapter: number) { party.player($0)?.name }
    }

    /// The words of each turn of the story, by turn. The setup's talk isn't the story, so its turns have none here.
    static func words(_ turns: [GameSession.Entry], chapter: Int, names: [String: String], maySee: MaySee) -> [Int: Words] {
        var out: [Int: Words] = [:]
        for e in turns where e.role == .dm && !e.setup {
            guard let n = e.dmTurn, maySee(Turn(chapter: chapter, turn: n)) else { continue }
            let turn = e.parsed ?? TurnParser.parse(e.text)
            guard SceneStageRules.hasWords(turn.body) else { continue }
            out[n] = Words(body: turn.body, speech: SpeechMarks.known(turn.speech, to: names))
        }
        return out
    }

    /// The choices the whole table was given and answered in the open, in story order. A turn with options for one
    /// player isn't here, nor one answered in secret, in a round where everyone made their own move, or by asking to
    /// skip the moment. Read from the conversation alone, never from the event log.
    static func choices(_ turns: [GameSession.Entry], chapter: Int, maySee: MaySee) -> [Choice] {
        var out: [Choice] = []
        var offered: Choice?, answered: Choice?
        for e in turns where !e.setup {
            if e.role == .player {
                if e.text == GameSession.skippedMoment { offered = nil; answered = nil }
                if answered == nil { answered = offered.flatMap { $0.answered(by: e) } }
            } else if ChapterHandover.isOutOfCharacter(e.text) {
                answered = nil                    // a question about the game, answered: the options still stand,
                if !TurnParser.parse(e.text).options.isEmpty { offered = nil }     // unless it asked something back
            } else {
                if let answered { out.append(answered) }
                offered = nil
                answered = nil
                let turn = e.parsed ?? TurnParser.parse(e.text)
                guard turn.offersTheTable, SceneStageRules.hasWords(turn.body), let n = e.dmTurn,
                      maySee(Turn(chapter: chapter, turn: n)) else { continue }
                offered = Choice(turn: Turn(chapter: chapter, turn: n), words: turn.body, options: turn.options)
            }
        }
        if let answered { out.append(answered) }
        return out
    }

    /// A chapter's page and its speakers for Home, where the story isn't open: all of it from the story's files. Call
    /// it off the main thread. The speakers of a story from an older build stay nameless until it has been opened
    /// once (StoryPeople).
    static func fromFiles(_ number: Int, of s: StoryMeta, store: StoryStore, maySee: @escaping MaySee)
        -> (page: Page?, names: [String: String], sheets: [String: URL]) {
        let speakers = StoryPeople(s, in: store).map { $0.speakers(for: $0.hostCards()) } ?? (names: [:], sheets: [:])
        // A picture whose file is gone stands for nothing.
        let pictures = store.illustrations(for: s).filter { $0.chapter == number && store.hasPicture($0.file, in: s) }
        let found = page(number, chapter: s.chapter, complete: s.chapterComplete, pictures: pictures,
                         storySoFar: StorySoFar.page(notes: store.bible(for: s)),
                         reading: read(number, of: s, store: store, names: speakers.names, maySee: maySee), maySee: maySee)
        return (found, speakers.names, speakers.sheets.mapValues { store.imageURL($0, story: s) })
    }
}

private extension ChapterPages.Choice {
    /// This choice with what the table did. Nil for a round of moves or a note of the app's, which choose nothing.
    func answered(by e: GameSession.Entry) -> Self? {
        guard !GameSession.isHiddenMove(e.text) else { return nil }
        var c = self
        let picked = TurnOption.picked(options, reply: e.text) ?? (e.vote ? nil : TurnOption.bare(options, reply: e.text))
        c.chosen = picked?.letter
        if e.vote {
            // The option stands right above the line, so its letter is enough there.
            c.outcome = picked.map { e.text.replacingOccurrences(of: "\($0.letter)) \($0.text)", with: $0.letter) } ?? e.text
        } else if picked == nil {
            c.instead = e.text
        }
        return c
    }
}

extension GameSession {
    /// Which turns the person holding this phone may see on the story's stored pages. Everything the open story shows
    /// of its chapters asks here.
    var maySee: ChapterPages.MaySee { ChapterPages.everything }
    func maySee(_ p: Illustration) -> Bool { maySee(ChapterPages.Turn(chapter: p.chapter, turn: p.turn)) }

    /// What VoiceOver says for a picture shown away from its turn: the words the player read there, or which chapter
    /// it's from. Never the scene line, which is the storyteller's note to the painter.
    func caption(of p: Illustration) -> String {
        let told = p.chapter == story.chapter && maySee(p) ? entries.first { $0.role == .dm && $0.dmTurn == p.turn } : nil
        let line = told.map { SceneStageRules.caption(($0.parsed ?? TurnParser.parse($0.text)).body) } ?? ""
        return line.isEmpty ? "A picture from chapter \(p.chapter)" : line
    }

    /// The chapters in the Codex's contents, from the picture index alone.
    var chapterRows: [ChapterPages.Row] {
        ChapterPages.rows(chapter: story.chapter, complete: story.chapterComplete, pictures: illustrations, maySee: maySee)
    }

    /// How many choices the chapter on the Play screen lists on its page.
    var choicesMade: Int { ChapterPages.choices(entries, chapter: story.chapter, maySee: maySee).count }

    /// A chapter's page as it stands now. The chapter on the Play screen has its words in memory; an earlier one's come
    /// with `reading`, and so do the highlights.
    /// `maySee`: another reader than the host.
    func chapterPage(_ number: Int, reading: ChapterPages.Reading?, names: [String: String],
                     maySee reader: ChapterPages.MaySee? = nil) -> ChapterPages.Page? {
        let maySee = reader ?? self.maySee
        var known = reading?.chapter == number ? reading : nil
        if number == story.chapter {
            known = ChapterPages.Reading(chapter: number, words: ChapterPages.words(entries, chapter: number, names: names, maySee: maySee),
                                         choices: story.chapterComplete ? ChapterPages.choices(entries, chapter: number, maySee: maySee) : [],
                                         highlights: known?.highlights ?? [])
        }
        return ChapterPages.page(number, chapter: story.chapter, complete: story.chapterComplete, pictures: illustrations,
                                 storySoFar: storySoFar, reading: known, maySee: maySee)
    }
}
