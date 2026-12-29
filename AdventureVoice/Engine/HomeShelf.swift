import Foundation

/// What Home shows: the story played last with its chapters, the other stories, and the universes, each with its
/// picture. Built off the main thread from the stories' files, and only the last story's conversation is read.
struct HomeShelf: Equatable {
    struct Story: Identifiable, Hashable {
        var story: StoryMeta
        var cover: URL? = nil
        var friends = 0
        var waiting = 0                 // moves sent that the DM hasn't taken up
        var universeNews = false        // its universe has a newer version
        var looks = LookFile.State.none // whether this app can open it
        var id: UUID { story.id }

        /// Where it is: "Chapter 3", or "Session zero" while that runs.
        var place: String {
            SessionZero.label(chapter: story.chapter, complete: story.chapterComplete, setup: story.inSessionZero == true)
        }

        var status: String {
            looks.line ?? LibraryRules.status(place: place, friends: friends, movesWaiting: waiting, inLobby: story.lobby == true)
        }
    }

    struct Chapter: Identifiable, Hashable {
        var number: Int
        var cover: URL? = nil
        var finished: Bool
        var id: Int { number }
    }

    struct Universe: Identifiable, Hashable {
        var universe: UniverseMeta
        var cover: URL? = nil
        var stories = 0
        var listing: UniverseShelf.Listing? = nil       // nil until it has been read
        var news = false                // a story in it can take an update
        var id: UUID { universe.id }
        var shared: Bool { listing?.shared ?? false }
    }

    var stories: [Story] = []           // the one played last first
    var universes: [Universe] = []
    var chapters: [Chapter] = []        // the first story's; empty in its Chapter 1
    var now: String? = nil              // where the first story stands

    static let otherStories = 6

    var hero: Story? { stories.first }
    var others: [Story] { Array(stories.dropFirst().prefix(Self.otherStories)) }
    var isEmpty: Bool { stories.isEmpty && universes.isEmpty }

    /// What the stories' own small files say, at once. The rest follows with `full`; until then what was on screen
    /// before stays.
    static func titles(store: StoryStore, before: HomeShelf = HomeShelf()) -> HomeShelf {
        var out = HomeShelf()
        let old = Dictionary(before.stories.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        out.stories = store.stories().map { s in
            var card = old[s.id] ?? Story(story: s)
            if card.story.universeID != s.universeID { card.universeNews = false }      // that was the other universe's
            card.story = s
            return card
        }
        let known = Dictionary(before.universes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        out.universes = store.universes().map { u in
            var card = known[u.id] ?? Universe(universe: u)
            card.universe = u
            let inIt = out.stories.filter { $0.story.universeID == u.id }
            card.stories = inIt.count
            card.news = inIt.contains(where: \.universeNews)
            return card
        }
        if let now = out.hero?.story, let was = before.hero?.story, now.id == was.id, now.chapter == was.chapter {
            out.now = before.now
            out.chapters = before.chapters
        }
        return out
    }

    static func full(store: StoryStore, maySee: @escaping ChapterPages.MaySee) -> HomeShelf {
        var out = titles(store: store)
        var newest: [UUID: URL] = [:]               // each universe's newest story picture
        var pictures: [Illustration] = []           // the first story's
        for i in out.stories.indices {
            let s = out.stories[i].story
            let party = store.party(for: s)
            out.stories[i].friends = party.players.filter { $0.deviceID != nil }.count
            if out.stories[i].friends > 0 || party.cloudShareURL != nil { out.stories[i].waiting = party.ownTimeMoves.count }
            out.stories[i].looks = store.looksState(of: s)
            out.stories[i].universeNews = !out.stories[i].looks.isBlocked && store.universeUpdateWaiting(for: s)
            // A picture whose file is gone stands for nothing.
            let all = store.illustrations(for: s).filter { store.hasPicture($0.file, in: s) }
            if i == 0 { pictures = all }
            if let cover = CoverRules.story(all, maySee: ChapterPages.shows(maySee)) {
                let url = store.imageURL(cover.file, story: s)
                out.stories[i].cover = url
                if let u = s.universeID, newest[u] == nil { newest[u] = url }
            }
        }
        var own: [UUID: URL] = [:]
        for i in out.universes.indices {
            let u = out.universes[i].universe
            out.universes[i].listing = UniverseShelf.listing(u, store: store)
            out.universes[i].news = out.stories.contains { $0.story.universeID == u.id && $0.universeNews }
            own[u.id] = store.universeCover(u, latest: out.stories.first { $0.story.universeID == u.id }?.story)
            out.universes[i].cover = own[u.id] ?? newest[u.id]
        }
        for i in out.stories.indices where out.stories[i].cover == nil {
            out.stories[i].cover = out.stories[i].story.universeID.flatMap { own[$0] }
        }
        if let s = out.hero?.story {
            out.chapters = chapters(of: s, pictures: pictures, store: store, maySee: maySee)
            out.now = whereThingsStand(in: s, store: store)
        }
        return out
    }

    /// The finished chapters with their covers, then the one being played without. None in Chapter 1.
    static func chapters(of s: StoryMeta, pictures: [Illustration], store: StoryStore,
                         maySee: @escaping ChapterPages.MaySee) -> [Chapter] {
        guard s.chapter > 1 else { return [] }
        var out = CoverRules.finished(chapter: s.chapter, complete: s.chapterComplete).map { n in
            Chapter(number: n, cover: CoverRules.chapter(n, of: pictures, maySee: ChapterPages.shows(maySee)).map { store.imageURL($0.file, story: s) }, finished: true)
        }
        if !s.chapterComplete { out.append(Chapter(number: s.chapter, finished: false)) }
        return out
    }

    /// One line on where the story stands: the last thing the DM told in the chapter being played, by the same rules
    /// the play screen reads the conversation with. None while session zero runs or before the first turn.
    static func whereThingsStand(in s: StoryMeta, store: StoryStore) -> String? {
        let messages = store.messages(for: s, chapter: s.chapter)
        let zero = SessionZero.state(chapter: s.chapter, messages: messages,
                                     bibleWasEmpty: store.bibleWasEmpty(atStartOf: s.chapter, in: s))
        let entries = GameSession.entries(of: messages, chapter: s.chapter, zero: zero, results: [:])
        guard let turn = entries.last(where: { $0.role == .dm && !$0.setup })?.parsed else { return nil }
        return SpeechLines.lastNarrated(turn.body, speech: turn.speech)
    }
}

extension StoryStore {
    func hasPicture(_ file: String, in s: StoryMeta) -> Bool {
        FileManager.default.fileExists(atPath: imageURL(file, story: s).path)
    }

    /// Whether a chapter began without a bible, from the copy kept when it started.
    func bibleWasEmpty(atStartOf chapter: Int, in s: StoryMeta) -> Bool {
        let url = dir(s).appendingPathComponent("chapters/ch\(chapter)-bible-at-start.md")
        let bible = try? String(contentsOf: url, encoding: .utf8)
        return bible.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
    }

    /// A universe's own picture: the cover its file came with, else its first openly known place. For a universe made
    /// here, only places the whole table knows count, whatever the host unlocked for themself.
    func universeCover(_ u: UniverseMeta, latest: StoryMeta?) -> URL? {
        let cover = seedDir(u).appendingPathComponent("cover.jpg")
        if FileManager.default.fileExists(atPath: cover.path) { return cover }
        // The world is read as it is: moving an older story's lore over waits until that story opens (world(for:)).
        guard let latest, let world = load(World.self, worldURL(for: latest)) else { return nil }
        let seen = Set(WorldRules.view(world, for: .host(character: nil, spoilers: [])).map(\.id))
        return CoverRules.place(visualGuide(for: latest).entries, openly: { CoverRules.isOpen($0, in: world, seen: seen) },
                                has: { hasPicture($0, in: latest) })
            .map { imageURL($0, story: latest) }
    }
}
