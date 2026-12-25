import Foundation

/// A chapter's page, in the Codex and from Home: its cover, what happened, each picture with the words it was painted
/// for, the choices made and the highlights. Made from the conversation as play showed it and the pictures in use. Nothing here is
/// stored, so a page can't outlive what it shows, and it can't say more than play did.
///
/// Joined phones get a finished chapter's page as it is here (TableChapter) and keep it. A phone may have a page from an
/// older host, or be the older one, so what these types have stays, and anything new in them is optional.
enum ChapterPages {
    typealias Turn = RepaintRules.Turn
    /// Whether the person holding the phone may see a turn. Every turn and picture on a page passes it, so whoever
    /// asks for a page, a chapter's row or a cover has to say which rule holds.
    typealias MaySee = (Turn) -> Bool
    /// The whole table hears every turn, so nothing is held back.
    static let everything: MaySee = { _ in true }

    /// A turn as play showed it: never its scene line, its options or anything meant for one player.
    struct Words: Codable, Equatable {
        var body: String
        var speech: [SpeechMark] = []
    }

    /// A picture and the turn it was painted for. No words when that turn can't be found: the picture shows alone.
    struct Scene: Codable, Equatable, Identifiable {
        let turn: Turn
        let file: String
        var words: Words? = nil
        var id: Turn { turn }
        /// What VoiceOver says for the picture, from the words the player read.
        var caption: String? {
            guard let line = words.map({ SceneStageRules.caption($0.body) }), !line.isEmpty else { return nil }
            return line
        }
    }

    /// A turn that offered the whole table the same options, and what was done with them.
    struct Choice: Codable, Equatable, Identifiable {
        let turn: Turn
        /// The turn's words, as play showed them.
        let words: String
        let options: [TurnOption]
        /// The letter of the option taken. Nil when the table did something else, or left it to the storyteller.
        var chosen: String? = nil
        /// How a vote was settled, in one line.
        var outcome: String? = nil
        /// A move of the player's own, taken instead of an option.
        var instead: String? = nil
        var id: Turn { turn }
        /// The turn's first sentence, which says where the choice was made.
        var told: String { SceneStageRules.caption(words) }
    }

    /// What takes a moment to read from the story's files: a chapter's words by turn, its choices and its highlights.
    struct Reading: Equatable {
        let chapter: Int
        var words: [Int: Words] = [:]
        var choices: [Choice] = []
        var highlights: [String] = []
    }

    /// The chapter being played shows its pictures so far and nothing else; the rest comes when it ends.
    struct Page: Codable, Equatable {
        let chapter: Int
        let now: Bool
        var cover: String? = nil
        var happened: [String] = []
        var scenes: [Scene] = []
        var choices: [Choice] = []
        var highlights: [String] = []
        var isEmpty: Bool { happened.isEmpty && scenes.isEmpty && choices.isEmpty && highlights.isEmpty }
        var title: String { now ? "Pictures so far" : "Chapter \(chapter)" }

        /// Where a picture is on the page, from 0. Nil when it's gone.
        func place(of turn: Turn) -> Int? { scenes.firstIndex { $0.turn == turn } }
    }

    /// A chapter in the Codex's contents.
    struct Row: Codable, Equatable, Identifiable {
        let number: Int
        let now: Bool
        var cover: String? = nil
        var pictures = 0
        var id: Int { number }

        /// "14 pictures", or "Now, 4 pictures so far" for the chapter being played. Nil when there's nothing to say.
        var about: String? {
            let count = ChapterPages.count(pictures, "picture")
            if now { return pictures == 0 ? "Now" : "Now, \(count) so far" }
            return pictures == 0 ? nil : count
        }
    }

    /// "12 pictures, 9 choices", for the card at a chapter's end. Nil when it has neither.
    static func counts(pictures: Int, choices: Int) -> String? {
        let parts = [(pictures, "picture"), (choices, "choice")].filter { $0.0 > 0 }.map { count($0.0, $0.1) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func count(_ n: Int, _ thing: String) -> String { n == 1 ? "1 \(thing)" : "\(n) \(thing)s" }

    /// A look's pictures in one chapter, for its name's page.
    struct SeenIn: Equatable, Identifiable {
        let chapter: Int
        var scenes: [Scene]
        var id: Int { chapter }

        /// What VoiceOver says for a picture. Its words belong to the chapter's page, which it opens.
        func label(of i: Int) -> String {
            scenes.count == 1 ? "Chapter \(chapter), its picture" : "Chapter \(chapter), picture \(i + 1) of \(scenes.count)"
        }
    }

    /// The pictures a look is in, by chapter: the ones in use, where the storyteller named it among who was there or as
    /// the place. `key` is a look the reader may see (Codex.visibleLooks).
    static func seenIn(_ key: String, chapter: Int, pictures: [Illustration], maySee: @escaping MaySee) -> [SeenIn] {
        let shown = inUse(pictures, maySee: maySee).filter { p in
            p.draft != true && p.chapter >= 1 && p.chapter <= chapter && (p.cast.contains(key) || p.place == key)
        }
        return Dictionary(grouping: shown, by: \.chapter).sorted { $0.key < $1.key }.map { n, found in
            SeenIn(chapter: n, scenes: found.map { Scene(turn: Turn(chapter: n, turn: $0.turn), file: $0.file) })
        }
    }

    /// Every chapter begun, in order. The one being played has no cover, as on Home (CoverRules.finished).
    static func rows(chapter: Int, complete: Bool, pictures: [Illustration], maySee: @escaping MaySee) -> [Row] {
        let used = Dictionary(grouping: inUse(pictures, maySee: maySee), by: \.chapter)
        let finished = CoverRules.finished(chapter: chapter, complete: complete).map { n in
            Row(number: n, now: false, cover: CoverRules.chapter(n, of: used[n] ?? [])?.file, pictures: used[n]?.count ?? 0)
        }
        return complete ? finished : finished + [Row(number: chapter, now: true, pictures: used[chapter]?.count ?? 0)]
    }

    /// One chapter's page, or nil when the story hasn't got that far (or stepped back before it). `reading` fills in
    /// the words, choices and highlights once they've been read. `storySoFar` is worked out from the DM's notes, so only a
    /// finished chapter asks for it.
    static func page(_ number: Int, chapter: Int, complete: Bool, pictures: [Illustration],
                     storySoFar: @autoclosure () -> StorySoFar.Page, reading: Reading? = nil, maySee: @escaping MaySee) -> Page? {
        guard number >= 1, number <= chapter else { return nil }
        let used = inUse(pictures.filter { $0.chapter == number }, maySee: maySee)
        let read = reading?.chapter == number ? reading : nil
        let scenes = used.map { Scene(turn: Turn(chapter: number, turn: $0.turn), file: $0.file, words: read?.words[$0.turn]) }
        guard number < chapter || complete else { return Page(chapter: number, now: true, scenes: scenes) }
        return Page(chapter: number, now: false, cover: CoverRules.chapter(number, of: used)?.file,
                    happened: storySoFar().chapters.filter { $0.chapter == number }.flatMap(\.lines),
                    scenes: scenes, choices: read?.choices ?? [], highlights: read?.highlights ?? [])
    }

    private static func inUse(_ pictures: [Illustration], maySee: @escaping MaySee) -> [Illustration] {
        CoverRules.inUse(pictures, maySee: shows(maySee))
    }

    /// The same rule for a picture: it goes with the turn it was painted for.
    static func shows(_ maySee: @escaping MaySee) -> (Illustration) -> Bool {
        { maySee(Turn(chapter: $0.chapter, turn: $0.turn)) }
    }
}
