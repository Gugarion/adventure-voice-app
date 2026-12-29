import Foundation

/// A universe's own page, read from its files when it's opened. Nothing is written or changed by looking: an older
/// story's files stay as they are until that story opens.
///
/// A universe that came from a file shows that file's world, and one with a starting point shows that. One made here
/// without one shows its latest story's, through the same filter as "Share universe", so nothing the players haven't
/// found out is on it.
struct UniverseShelf: Equatable {
    struct Card: Identifiable, Hashable {
        var id: String
        var name: String
        var line: String? = nil
        var picture: URL? = nil
    }

    struct Section: Identifiable, Equatable {
        var section: UniversePages.Section
        var cards: [Card]
        var id: String { section.id }
        var title: String { section.title }
        var hasPictures: Bool { cards.contains { $0.picture != nil } }
    }

    var from = "Yours"
    var fanWorld = false
    var about: String? = nil
    var sections: [Section] = []
    /// How many entries the universe's seed keeps hidden. Only a universe with a seed says so.
    var hidden = 0
    /// The story the world was taken from, for a universe without a seed.
    var takenFrom: String? = nil
    /// That story is the one played last.
    var fromLatest = false
    /// Its seed has looks, which new stories paint from.
    var hasLooks = false
    /// Its pictures and which are approved; nil when its world has nothing to picture.
    var pack: Pack? = nil
    /// How new stories begin, in a universe made here; nil where there's nothing to say or choose.
    var newStories: NewStories? = nil

    struct Pack: Equatable {
        var items: [PictureMarks.Item]
        /// Where they are kept: this story, or nil for the universe's seed.
        var story: StoryMeta? = nil
        var art: [String: URL] = [:]     // by file name
    }

    struct NewStories: Equatable {
        /// Nil before a starting point is saved: new stories have the universe's notes only.
        var start: StartingPoint? = nil
        /// What its story is called now; nil when that story is gone or moved.
        var title: String? = nil
        /// A story here has a world to take one from.
        var canSave = false
    }

    var isBare: Bool { about == nil && sections.isEmpty && hidden == 0 }

    /// What a universe's card in the list says, from its small files only.
    struct Listing: Hashable {
        var from: String
        var fanWorld = false
        var shared = false              // came from someone else
        var line: String? = nil
    }

    static func listing(_ u: UniverseMeta, store: StoryStore) -> Listing {
        let store = StoryStore(lookingAt: store)
        let info = store.libraryInfo(for: u)
        return Listing(from: UniversePages.from(info, official: store.isOfficial(u)), fanWorld: info?.manifest.isFanWorld ?? false,
                       shared: info.map { !$0.own } ?? false,
                       line: UniversePages.line(blurb: info?.manifest.blurb ?? "", notes: StoryText.playerView(of: store.universeNotes(u))))
    }

    /// Can take a moment with a large world: call it off the main thread. `stories` are the universe's, the one played
    /// last first.
    static func read(_ u: UniverseMeta, stories: [StoryMeta], store: StoryStore) -> UniverseShelf {
        let store = StoryStore(lookingAt: store)
        var out = UniverseShelf()
        let info = store.libraryInfo(for: u)
        out.from = UniversePages.from(info, official: store.isOfficial(u))
        out.fanWorld = info?.manifest.isFanWorld ?? false
        out.about = UniversePages.about(blurb: info?.manifest.blurb ?? "", notes: StoryText.playerView(of: store.universeNotes(u)))
        if store.isMadeHere(u) {
            let start = store.startingPoint(u)?.start
            let canSave = stories.contains { FileManager.default.fileExists(atPath: store.worldURL(for: $0).path) }
            if start != nil || canSave {
                out.newStories = NewStories(start: start, title: stories.first { $0.id == start?.story }?.title, canSave: canSave)
            }
        }
        guard let source = source(u, stories: stories, store: store) else { return out }
        // Sealed, so the hidden entries are told apart from those that don't go at all.
        let part = UniverseLibrary.openPart(world: source.world, base: source.base, looks: source.looks, players: source.players,
                                            options: .init(title: u.name, secrets: .sealed,
                                                           changed: UniverseRules.secretlyEnded(source.world, base: source.base)))
        let there = { (file: String) in FileManager.default.fileExists(atPath: source.picture(file).path) }
        out.sections = UniversePages.Section.allCases.compactMap { section in
            let cards = UniversePages.cards(section, world: part.world, looks: part.guide.entries, pictures: part.pictures, has: there)
            return cards.isEmpty ? nil : Section(section: section, cards: cards.map {
                Card(id: $0.id, name: $0.name, line: $0.line, picture: $0.picture.map(source.picture))
            })
        }
        let items = PictureMarks.items(shown: part.guide.entries, looks: source.looks, has: there)
        if !items.isEmpty {
            out.pack = Pack(items: items, story: source.story,
                            art: Dictionary(items.compactMap(\.file).map { ($0, source.picture($0)) }, uniquingKeysWith: { a, _ in a }))
        }
        if let story = source.story {
            out.takenFrom = story.title
            out.fromLatest = story.id == stories.first?.id
        } else {
            out.hidden = UniversePages.hiddenCount(open: part.world, sealed: part.sealed)
            out.hasLooks = !part.guide.entries.isEmpty
        }
        return out
    }

    private struct Source {
        var world: World
        var looks: VisualGuide
        var base: World?
        var players = UniverseLibrary.Players()
        var story: StoryMeta? = nil
        var picture: (String) -> URL
    }

    private static func source(_ u: UniverseMeta, stories: [StoryMeta], store: StoryStore) -> Source? {
        if let canon = store.universeCanon(u, era: nil) {
            let art = store.seedDir(u).appendingPathComponent("art", isDirectory: true)
            return Source(world: canon.world, looks: canon.looks, base: canon.world,
                          picture: { art.appendingPathComponent(StoryStore.plainFileName($0)) })
        }
        // A story whose lore an older build kept has no world until it opens, so the one before it is looked at.
        for s in stories where !FileManager.default.fileExists(atPath: store.loreURL(for: s).path) && !store.looksState(of: s).isBlocked {
            guard let world = store.load(World.self, store.worldURL(for: s)) else { continue }
            return Source(world: world, looks: store.visualGuide(for: s), base: store.baseCanon(for: s)?.world,
                          players: UniverseLibrary.players(of: s, store: store), story: s,
                          picture: { store.imageURL($0, story: s) })
        }
        return nil
    }
}
