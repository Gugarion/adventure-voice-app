import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What Home shows, read from stories on disk.
final class HomeShelfTests: XCTestCase {
    private var folder: URL!            // universes are kept beside the stories, so both go in here
    private var store: StoryStore!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func picture(_ chapter: Int, _ file: String) -> Illustration {
        Illustration(chapter: chapter, turn: 1, scene: "A quay", cast: [], place: nil, file: file, backend: "test", chosen: true)
    }

    func testAnEmptyPhone() {
        let shelf = HomeShelf.full(store: store, maySee: ChapterPages.everything)
        XCTAssertTrue(shelf.isEmpty)
        XCTAssertNil(shelf.hero)
        XCTAssertTrue(shelf.chapters.isEmpty)
        XCTAssertNil(shelf.now)
    }

    func testChaptersShowNoPictureOfTheOneBeingPlayed() {
        var s = store.createStory(title: "The Long Winter", bible: "# Bible")
        s.chapter = 3
        let pictures = [picture(1, "one.jpg"), picture(3, "three.jpg")]
        let playing = HomeShelf.chapters(of: s, pictures: pictures, store: store, maySee: ChapterPages.everything)
        XCTAssertEqual(playing.map(\.number), [1, 2, 3])
        XCTAssertEqual(playing.map(\.finished), [true, true, false])
        XCTAssertEqual(playing.map { $0.cover?.lastPathComponent }, ["one.jpg", nil, nil])
        s.chapterComplete = true
        XCTAssertEqual(HomeShelf.chapters(of: s, pictures: pictures, store: store, maySee: ChapterPages.everything).last?.cover?.lastPathComponent, "three.jpg")
        s.chapter = 1
        XCTAssertTrue(HomeShelf.chapters(of: s, pictures: pictures, store: store, maySee: ChapterPages.everything).isEmpty)
    }

    func testStoriesAndUniverses() throws {
        let u = store.createUniverse(name: "Harbour")
        let tide = store.createStory(title: "Tide", bible: "# Bible", universe: u)
        store.createStory(title: "Alone", bible: "# Bible")
        try Data([1]).write(to: store.artDir(tide).appendingPathComponent("tide.jpg"))
        store.saveIllustrations([picture(1, "tide.jpg"), Illustration(chapter: 1, turn: 2, scene: "A quay", cast: [], place: nil,
                                                                      file: "gone.jpg", backend: "test", chosen: true)], for: tide)

        let titles = HomeShelf.titles(store: store)
        XCTAssertEqual(Set(titles.stories.map(\.story.title)), ["Tide", "Alone"])
        XCTAssertEqual(titles.universes.map(\.stories), [1])
        XCTAssertNil(titles.stories.first { $0.id == tide.id }?.cover, "pictures come with the full read")

        let full = HomeShelf.full(store: store, maySee: ChapterPages.everything)
        XCTAssertEqual(full.stories.first { $0.id == tide.id }?.cover?.lastPathComponent, "tide.jpg")
        XCTAssertEqual(full.universes.first?.cover?.lastPathComponent, "tide.jpg", "a universe without its own picture takes its newest story's")
        XCTAssertEqual(HomeShelf.titles(store: store, before: full).stories.first { $0.id == tide.id }?.cover?.lastPathComponent,
                       "tide.jpg", "what was on screen stays while Home reads again")
    }

    func testANewNameDoesntMoveAStoryToTheFront() throws {
        var old = store.createStory(title: "Tide", bible: "# Bible")
        old = try XCTUnwrap(store.stories().first)
        var new = store.createStory(title: "Alone", bible: "# Bible")
        // Times are kept in whole seconds, so two stories made at once would tie.
        new.updated = Date(timeIntervalSinceNow: -60)
        store.save(new, played: false)
        old.updated = Date(timeIntervalSinceNow: -3600)
        old.title = "High Tide"
        store.save(old, played: false)
        XCTAssertEqual(HomeShelf.titles(store: store).hero?.id, new.id)
        store.save(old)
        XCTAssertEqual(HomeShelf.titles(store: store).hero?.story.title, "High Tide")
    }

    func testAPlaceTheTableDoesntKnowNeverStandsForAUniverse() throws {
        let u = store.createUniverse(name: "Harbour")
        let s = store.createStory(title: "Tide", bible: "# Bible", universe: u)
        var vault = VisualEntry(key: "vault", kind: "place", name: "Sunken Vault", look: "Green water")
        vault.referenceImage = "vault.jpg"
        try Data([1]).write(to: store.artDir(s).appendingPathComponent("vault.jpg"))
        store.saveVisualGuide(VisualGuide(entries: [vault]), for: s)
        var entry = WorldEntry(id: "vault", kind: .place, name: "Sunken Vault")
        store.saveWorld(World(entries: [entry]), for: s)
        XCTAssertNil(store.universeCover(u, latest: s))
        entry.known = "A flooded vault under the quay."
        entry.revealed = true
        store.saveWorld(World(entries: [entry]), for: s)
        XCTAssertEqual(store.universeCover(u, latest: s)?.lastPathComponent, "vault.jpg")
    }
    func testAPictureThePlayerMayNotSeeIsNoCover() throws {
        var s = store.createStory(title: "The Mill Road", bible: "# The Mill Road", universe: nil)
        s.chapter = 2
        store.save(s)
        try Data([1]).write(to: store.artDir(s).appendingPathComponent("private.jpg"))
        store.saveIllustrations([picture(1, "private.jpg")], for: s)
        XCTAssertNotNil(HomeShelf.full(store: store, maySee: ChapterPages.everything).chapters.first?.cover)
        let shelf = HomeShelf.full(store: store, maySee: { $0.chapter != 1 })
        XCTAssertEqual(shelf.chapters.count, 2)
        XCTAssertNil(shelf.chapters.first?.cover)
        XCTAssertNil(shelf.stories.first?.cover)
    }
}
