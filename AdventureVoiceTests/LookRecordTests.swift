import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// One line per fact, each fact in one place, and who may change it.
final class LookRecordTests: XCTestCase {
    private func t(_ key: String, _ text: String, _ by: LookBy? = nil) -> LookTrait { LookTrait(key: key, text: text, by: by) }

    private func character(_ traits: [LookTrait]) -> VisualEntry {
        VisualEntry(key: "orla", kind: "character", name: "Orla", traits: traits)
    }

    private var grown: VisualEntry {
        character([t("gender", "Woman"), t("age", "40 years old"), t("build", "Lean build"), t("hair", "short black hair")])
    }

    // MARK: Who wins

    func testThePlayersLineBeatsTheStorys() {
        var e = grown
        e.write([t("hair", "long red hair")], by: .player, clock: nil)
        let r = e.write([t("hair", "grey hair")], clock: nil)
        XCTAssertEqual(e.line("hair")?.text, "long red hair")
        XCTAssertEqual(r.kept, ["hair"])
        e.write([t("hair", "grey hair")], asked: true, clock: nil)
        XCTAssertEqual(e.line("hair")?.text, "grey hair", "the player asked the storyteller for it")
    }

    func testBothBeatTheApp() {
        var e = character([t("gender", "Woman"), t("age", "40 years old")])
        e.write([], by: .app, clock: nil)
        let height = e.line("height")
        XCTAssertEqual(height?.by, .app)
        e.write([t("height", "190 cm")], clock: nil)
        XCTAssertNotEqual(e.line("height")?.text, height?.text)
        XCTAssertNil(e.line("height")?.by)
        let said = e.line("height")
        e.write([], by: .app, clock: nil)
        XCTAssertEqual(e.line("height"), said)
    }

    func testFillingInIsTheSameEveryTimeAndRepaintsNothing() {
        var a = grown, b = grown
        let before = a.pictureHash
        a.write([], by: .app, clock: nil)
        b.write([], by: .app, clock: nil)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.pictureHash, before)
        let once = a
        a.write([], by: .app, clock: nil)
        XCTAssertEqual(a, once)
    }

    // MARK: One place

    func testANewLineTakesItsFactOutOfTheOthers() {
        var e = character([t("gender", "Woman"), t("age", "40 years old"), t("face", "narrow face, pale skin, a crooked nose")])
        let r = e.write([t("skin", "Dark skin")], by: .player, clock: nil)
        let face = e.line("face")?.text ?? ""
        XCTAssertFalse(face.contains("pale"), face)
        XCTAssertTrue(face.contains("narrow face"), face)
        XCTAssertTrue(face.contains("crooked nose"), face)
        XCTAssertFalse(r.moved.isEmpty)
        XCTAssertEqual(e.traits.filter { $0.key == "skin" }.count, 1)
    }

    func testAStoryDoesntCutThePlayersWords() {
        var e = grown
        e.write([t("face", "narrow face, pale skin")], by: .player, clock: nil)
        e.write([t("skin", "Dark skin")], clock: nil)
        XCTAssertEqual(e.line("face")?.text, "narrow face, pale skin")
    }

    func testWordsThatMayDisagreeAreOnlyPointedOut() {
        var e = grown
        let r = e.write([t("face", "a gaunt face")], clock: nil)
        XCTAssertEqual(e.line("face")?.text, "a gaunt face")
        XCTAssertTrue(r.clashes.contains { $0.line == "face" && $0.fact == "build" })
    }

    func testAWholeDescriptionReplacesTheLinesButTheBodyStays() {
        var e = character([t("gender", "Woman"), t("age", "40 years old"), t("build", "Lean build"), t("hair", "short black hair"),
                           t("clothing", "a green coat")])
        e.write([t("look", "A woman with long white hair, wearing a blue cloak")], by: .player, clock: nil)
        XCTAssertTrue(e.line("hair")?.text.contains("white") ?? false)
        XCTAssertTrue(e.line("clothing")?.text.contains("blue cloak") ?? false)
        XCTAssertFalse(e.look.contains("green coat"))
        XCTAssertEqual(e.line("build")?.text, "Lean build")
        XCTAssertNil(e.line("look"))
        XCTAssertEqual(Set(e.traits.map(\.key)).count, e.traits.count)
    }

    func testAPlainLookGetsALinePerFact() {
        var e = VisualEntry(key: "orla", kind: "character", name: "Orla", look: "A tall woman with short black hair, wearing a green coat")
        e.write([], by: .app, clock: nil)
        XCTAssertNil(e.line("look"))
        XCTAssertTrue(e.line("hair")?.text.contains("black") ?? false)
        XCTAssertTrue(e.line("clothing")?.text.contains("green coat") ?? false)
    }

    func testAPlaceStaysAsWritten() {
        var e = VisualEntry(key: "quay", kind: "place", name: "The quay", look: "Wet stones. Two lamps.")
        XCTAssertEqual(e.look, "Wet stones. Two lamps.")
        e.write([t("look", "Dry stones. One lamp.")], by: .player, clock: nil)
        XCTAssertEqual(e.look, "Dry stones. One lamp.")
        XCTAssertEqual(e.write([t("look", "Rubble.")], clock: nil).kept, ["look"])
    }

    func testAnUnknownLineIsReported() {
        var e = grown
        XCTAssertEqual(e.write([t("favourite_song", "a slow one")], clock: nil).unknown, ["favourite_song"])
    }

    // MARK: Ages

    func testAChildStaysAChild() {
        var e = character([t("gender", "Girl"), t("age", "10 years old")])
        XCTAssertTrue(e.readsAsChild(nil))
        e.write([t("age", "30 years old"), t("gender", "Woman")], clock: nil)
        XCTAssertEqual(e.wasChild, true)
        XCTAssertFalse(e.isKnownAdult(nil))
        e.confirmAge()
        XCTAssertFalse(e.isKnownAdult(nil))
    }

    func testAnAgeThatTurnsUpLaterWaitsForThePlayer() {
        var e = character([t("gender", "Woman"), t("hair", "short black hair")])
        e.write([t("age", "40 years old")], clock: nil)
        XCTAssertTrue(e.ageIsOpen)
        XCTAssertFalse(e.isKnownAdult(nil))
        let hash = e.pictureHash
        e.confirmAge()
        XCTAssertFalse(e.ageIsOpen)
        XCTAssertTrue(e.isKnownAdult(nil))
        XCTAssertEqual(e.pictureHash, hash)
    }

    func testAYearOfBirthEndsTheAppsGuess() {
        var e = character([t("gender", "Woman")])
        e.write([], by: .app, clock: nil)
        let before = e
        e.born = 1200
        e.write([], after: before, clock: nil)
        XCTAssertNotEqual(e.line("age")?.by, .app)
        XCTAssertTrue(e.ageIsOpen)
    }

    // MARK: Files

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("looks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testTheStateOfAFile() {
        func state(_ s: String) -> LookFile.State { LookFile.state(of: Data(s.utf8)) }
        XCTAssertEqual(state(#"{"format":3}"#), .ready)
        XCTAssertEqual(state(#"{"format":4}"#), .newerApp)
        XCTAssertEqual(state(#"{"entries":[]}"#), .needsConverting)
        XCTAssertEqual(state("not a file"), .ready, "damaged, not old")
    }

    func testAnOlderStoryIsLeftAlone() throws {
        let root = try folder()
        let store = StoryStore(root: root.appendingPathComponent("Stories"))
        let s = store.createStory(title: "The Salt Gate", bible: "# Bible")
        let new = store.dir(s).appendingPathComponent(LookFile.story), old = store.dir(s).appendingPathComponent(LookFile.olderStory)
        try? FileManager.default.removeItem(at: new)
        XCTAssertEqual(store.looksState(of: s), .none)
        try Data(#"{"style":"","entries":[]}"#.utf8).write(to: old)
        let art = store.artDir(s)
        try FileManager.default.createDirectory(at: art, withIntermediateDirectories: true)
        let picture = art.appendingPathComponent("orla.png")
        try Data([1]).write(to: picture)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-900_000)], ofItemAtPath: picture.path)

        XCTAssertEqual(store.looksState(of: s), .needsConverting)
        store.saveVisualGuide(VisualGuide(entries: [grown]), for: s)
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.path))
        #if !canImport(AdventureCore)
        XCTAssertTrue(store.unusedPictures(in: s).isEmpty)
        #endif
        XCTAssertThrowsError(try UniverseLibrary.contents(of: s, store: store, options: .init(title: "The Salt Gate")))
        let card = HomeShelf.full(store: store, maySee: ChapterPages.everything).hero
        XCTAssertEqual(card?.looks, .needsConverting)
        XCTAssertEqual(card?.status, "Needs converting")
    }

    func testAnotherFormatIsNeverMovedAside() throws {
        let store = StoryStore(root: try folder().appendingPathComponent("Stories"))
        let s = store.createStory(title: "The Salt Gate", bible: "# Bible")
        let url = store.dir(s).appendingPathComponent(LookFile.story)
        let data = Data(#"{"format":4,"entries":[]}"#.utf8)
        try data.write(to: url)
        XCTAssertTrue(store.visualGuide(for: s).entries.isEmpty)
        store.saveVisualGuide(VisualGuide(entries: [grown]), for: s)
        XCTAssertEqual(try Data(contentsOf: url), data)
        // A damaged one is.
        try Data("not a file".utf8).write(to: url)
        XCTAssertTrue(store.visualGuide(for: s).entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testAnOlderSeedsErasAreNotRead() throws {
        let store = StoryStore(root: try folder().appendingPathComponent("Stories"))
        let u = store.createUniverse(name: "Harbour")
        try FileManager.default.createDirectory(at: store.seedDir(u), withIntermediateDirectories: true)
        XCTAssertEqual(store.seedState(of: u), .none)
        try Data(#"{"entries":[]}"#.utf8).write(to: store.seedDir(u).appendingPathComponent("looks.json"))
        try Data("an older timeline".utf8).write(to: store.timelineURL(u))
        XCTAssertEqual(store.seedState(of: u), .needsConverting)
        XCTAssertTrue(store.timeline(for: u).eras.isEmpty)
        XCTAssertNil(store.universeCanon(u, era: nil))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.timelineURL(u).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.seedDir(u).appendingPathComponent("looks.json").path))
    }

    func testAGuideComesBackAsItWas() throws {
        var e = grown
        e.write([t("hair", "long red hair")], by: .player, clock: nil)
        let store = StoryStore(root: try folder().appendingPathComponent("Stories"))
        let s = store.createStory(title: "The Salt Gate", bible: "# Bible")
        store.saveVisualGuide(VisualGuide(entries: [e]), for: s)
        XCTAssertEqual(store.looksState(of: s), .ready)
        XCTAssertEqual(store.visualGuide(for: s).entries, [e])
    }
}
