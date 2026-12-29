import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The host's "approved" on a picture: what ends it, what it guards, and that updates keep it. Every name is made up.
final class PictureMarksTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!
    private let id = UUID()

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("marks-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func entry(_ key: String = "orla", _ look: String = "red coat", file: String? = "sheet-a.png", kind: String = "character",
                       approved: Bool = false, at: Double = 1000) -> VisualEntry {
        var e = VisualEntry(key: key, kind: kind, name: key.capitalized, look: look, referenceImage: file, sheet: file == nil ? nil : true)
        if approved, let file { PictureMarks.set(true, file, of: &e, lookHash: PlateRules.lookHash(look), now: Date(timeIntervalSince1970: at)) }
        return e
    }

    /// The same as the app keeps it: a line per fact.
    private func stored(_ key: String = "orla", _ look: String = "red coat", file: String, approved: Bool = false) -> VisualEntry {
        var e = entry(key, look, file: file).saved()
        if approved { PictureMarks.set(true, file, of: &e, lookHash: e.pictureHash, now: Date(timeIntervalSince1970: 1000)) }
        return e
    }

    private func plate(_ role: Plate.Role, _ file: String, _ look: String, label: String? = nil) -> Plate {
        Plate(id: PlateRules.newID(), role: role, file: file, lookHash: PlateRules.lookHash(look), label: label,
              engine: PlateRules.pcEngine, kept: Date(timeIntervalSince1970: 1))
    }

    private func items(_ e: VisualEntry, has: (String) -> Bool = { _ in true }) -> [PictureMarks.Item] {
        PictureMarks.items(shown: [e], looks: VisualGuide(entries: [e]), has: has)
    }

    // MARK: The mark

    func testAChangedLookOrPictureEndsIt() throws {
        var e = entry(approved: true)
        let mark = try XCTUnwrap(e.approved?.first)
        XCTAssertTrue(PictureMarks.holds(mark, of: e))
        XCTAssertEqual(items(e).map(\.state), [.approved])

        e.reword("blue coat")
        XCTAssertFalse(PictureMarks.holds(mark, of: e))
        XCTAssertTrue(PictureMarks.guards("sheet-a.png", of: e), "it still isn't painted over unasked")
        XCTAssertEqual(items(e).map(\.state), [.lookChanged])

        e.reword("red coat")
        e.referenceImage = "sheet-b.png"
        XCTAssertFalse(PictureMarks.holds(mark, of: e))
        XCTAssertFalse(PictureMarks.guards(e.referenceImage, of: e))
        XCTAssertEqual(items(e).map(\.state), [.waiting])
        PictureMarks.prune(&e)
        XCTAssertNil(e.approved)
    }

    func testTakenBackItLeavesNothing() throws {
        var e = entry(approved: true)
        PictureMarks.set(false, "sheet-a.png", of: &e, lookHash: PlateRules.lookHash(e.look))
        XCTAssertNil(e.approved)
        let saved = try XCTUnwrap(String(data: JSONEncoder().encode(e), encoding: .utf8))
        XCTAssertFalse(saved.contains("approved"), "a look without one is saved as before")
    }

    func testALookWithoutOneOpens() throws {
        let old = Data(#"{"key":"orla","kind":"character","name":"Orla","traits":[{"key":"clothing","text":"red coat"}]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(VisualEntry.self, from: old).approved)
    }

    func testAFilledInFactHoldsNoApprovalBack() {
        let e = entry().with(traits: .init(["age": "30 years old", "height": "165 cm tall"], by: .app) + [LookTrait(key: "clothing", text: "red coat")])
        XCTAssertEqual(items(e).first?.canApprove, true)
    }

    /// Facts filled in by the app in one copy and not in the other are no other look.
    func testAnApprovalOutlivesFilledInFacts() throws {
        let coat = LookTrait(key: "clothing", text: "red coat"), tall = LookTrait(key: "height", text: "165 cm tall", by: .app)
        var bare = entry().with(traits: [coat])
        PictureMarks.set(true, "sheet-a.png", of: &bare, lookHash: bare.pictureHash, now: Date(timeIntervalSince1970: 1000))
        let filled = bare.with(traits: [tall, coat])
        XCTAssertNotEqual(filled.look, bare.look)
        XCTAssertEqual(items(filled).map(\.state), [.approved])

        for (mine, theirs) in [(filled, bare), (bare, filled)] {
            var update = theirs
            update.approved = nil
            update.referenceImage = "sheet-new.png"
            let kept = PictureMarks.keepOwn(of: mine, in: update)
            XCTAssertEqual(kept.referenceImage, "sheet-a.png")
            XCTAssertEqual(items(kept).map(\.state), [.approved])
            XCTAssertEqual(kept.look, theirs.look)
        }
        let other = bare.with(traits: [LookTrait(key: "clothing", text: "green coat")])
        XCTAssertEqual(PictureMarks.own(filled, for: other), [], "another look needs its own yes")
        let stated = filled.with(traits: [LookTrait(key: "height", text: "165 cm tall"), coat])
        XCTAssertEqual(PictureMarks.own(stated, for: bare), [], "a height someone said is another look")
    }

    func testOnlyAPictureOfTheLookAsItIsCanBeApproved() {
        var e = entry("kith", "scaled folk", file: nil, kind: KindRules.kind)
        e.plates = [plate(.lineup, "plate-1.png", "scaled folk")]
        XCTAssertEqual(items(e).map(\.canApprove), [true])
        PictureMarks.set(true, "plate-1.png", of: &e, lookHash: PlateRules.lookHash(e.look))
        XCTAssertEqual(e.approved?.first?.engine, PlateRules.pcEngine)
        e.reword("feathered folk")
        XCTAssertEqual(items(e).map(\.state), [.lookChanged])
        XCTAssertEqual(items(e).map(\.canApprove), [false])
    }

    func testWhatIsMissingAndWhatStaysWords() {
        XCTAssertEqual(items(entry(file: nil)).map(\.state), [.missing])
        XCTAssertEqual(items(entry(), has: { _ in false }).map(\.state), [.missing], "a file that isn't there is no picture")
        XCTAssertEqual(items(entry("mill", file: nil, kind: "place")).count, 1)
        var design = entry("sign", file: nil, kind: SharedDesignRules.kind)
        XCTAssertEqual(items(design), [])
        design.form = SharedDesignRules.Form.building.rawValue
        XCTAssertEqual(items(design).map(\.state), [.missing])
        XCTAssertEqual(items(entry("lamp", file: nil, kind: "thing")), [])
        let two = items(entry(approved: true)) + items(entry("bram"))
        XCTAssertEqual(PictureMarks.line(two), "Pictures: 1 of 2 approved")
    }

    // MARK: Updates

    func testAnUpdateKeepsThePlayersPictureWhileTheLookIsTheSame() {
        let mine = entry(approved: true), theirs = entry(file: "sheet-new.png")
        let kept = CanonRules.adopt(theirs, keeping: mine, clock: nil)
        XCTAssertEqual(kept.referenceImage, "sheet-a.png")
        XCTAssertEqual(kept.approved, mine.approved)

        let changed = CanonRules.adopt(entry("orla", "blue coat", file: "sheet-new.png"), keeping: mine, clock: nil)
        XCTAssertEqual(changed.referenceImage, "sheet-new.png")
        XCTAssertNil(changed.approved)

        XCTAssertEqual(CanonRules.adopt(theirs, keeping: entry(), clock: nil).referenceImage, "sheet-new.png", "not approved")
        var makers = mine
        makers.approved?[0].yours = nil
        XCTAssertEqual(CanonRules.adopt(theirs, keeping: makers, clock: nil).referenceImage, "sheet-new.png", "someone else's approval")
    }

    func testThePictureApprovedLastStays() {
        let mine = entry(approved: true, at: 1000)
        XCTAssertEqual(PictureMarks.keepOwn(of: mine, in: entry(file: "sheet-b.png", approved: true, at: 2000)).referenceImage, "sheet-b.png")
        XCTAssertEqual(PictureMarks.keepOwn(of: mine, in: entry(file: "sheet-b.png", approved: true, at: 500)).referenceImage, "sheet-a.png")
    }

    func testAnUpdateKeepsOneViewAndTakesTheOthers() {
        var mine = entry("mill", "old mill", file: nil, kind: "place")
        mine.plates = [plate(.view, "v1.jpg", "old mill", label: "from the north hill"), plate(.view, "v2.jpg", "old mill", label: "from the ford")]
        PictureMarks.set(true, "v1.jpg", of: &mine, lookHash: PlateRules.lookHash(mine.look))
        var theirs = mine
        theirs.approved = nil
        theirs.plates = [plate(.view, "n1.jpg", "old mill", label: "from the north hill"), plate(.view, "n2.jpg", "old mill", label: "from the ford")]
        let kept = PictureMarks.keepOwn(of: mine, in: theirs)
        XCTAssertEqual(Set(kept.plates?.map(\.file) ?? []), ["v1.jpg", "n2.jpg"])
        XCTAssertEqual(kept.approved?.map(\.file), ["v1.jpg"])
    }

    func testAnApprovalAloneIsNoChange() {
        XCTAssertEqual(CanonRules.comparable(entry(approved: true)), CanonRules.comparable(entry()))
        XCTAssertTrue(entry(approved: true).same(as: entry()))
    }

    // MARK: Files

    private func install(_ version: Int, look: String = "red coat", picture: String = "sheet-a.png", byte: UInt8, approved: Bool = false,
                         known: Bool = true) throws -> UniverseMeta {
        var m = UniverseManifest(title: "Hollow Fen")
        m.id = id
        m.version = version
        let world = World(entries: [WorldEntry(id: "orla", kind: .person, name: "Orla", known: "A ferryman.", common: known)])
        let o = try UniverseLibrary.open(UniverseLibrary.pack(m, world: world, guide: VisualGuide(entries: [stored("orla", look, file: picture, approved: approved)]),
                                                              bible: "", art: [picture: Data([137, 80, 78, 71, byte])]))
        return try UniverseLibrary.install(o, store: store).universe
    }

    private func seedLook(_ u: UniverseMeta) throws -> VisualEntry { try XCTUnwrap(store.universeCanon(u, era: nil)?.looks.entry("orla")) }
    private func seedArt(_ u: UniverseMeta, _ file: String?) -> UInt8? {
        FileManager.default.contents(atPath: store.seedDir(u).appendingPathComponent("art").appendingPathComponent(file ?? "none").path)?.last
    }
    private func pack(_ u: UniverseMeta) throws -> UniverseShelf.Pack {
        try XCTUnwrap(UniverseShelf.read(u, stories: store.stories().filter { $0.universeID == u.id }, store: store).pack)
    }
    private func approve(_ u: UniverseMeta) throws {
        let p = try pack(u)
        try store.setApproved(true, try XCTUnwrap(p.items.first { $0.key == "orla" || $0.key == "grukk" }), of: u, story: p.story)
    }

    func testAMarkInAFileIsTheMakers() throws {
        let u = try install(1, byte: 1, approved: true)
        let e = try seedLook(u)
        XCTAssertEqual(e.approved?.count, 1)
        XCTAssertNil(e.approved?.first?.yours)
        XCTAssertEqual(try pack(u).items.map(\.state), [.approved])
    }

    func testAnUpdateFromAFileKeepsTheApprovedPicture() throws {
        let u = try install(1, byte: 1)
        try approve(u)
        XCTAssertEqual(try seedLook(u).approved?.first?.yours, true)
        _ = try install(2, picture: "sheet-b.png", byte: 2)
        XCTAssertEqual(store.seedNumber(u), 2)
        XCTAssertEqual(try seedLook(u).referenceImage, "sheet-a.png")
        XCTAssertEqual(seedArt(u, "sheet-a.png"), 1)
        XCTAssertEqual(try pack(u).items.map(\.state), [.approved])
        _ = try install(3, look: "blue coat", picture: "sheet-c.png", byte: 3)
        XCTAssertEqual(try seedLook(u).referenceImage, "sheet-c.png", "another look has another picture")
        XCTAssertNil(try seedLook(u).approved)
    }

    func testAnotherPictureUnderTheSameNameReplacesNothing() throws {
        let u = try install(1, byte: 1)
        try approve(u)
        _ = try install(2, byte: 2)
        let e = try seedLook(u)
        XCTAssertNotEqual(e.referenceImage, "sheet-a.png")
        XCTAssertEqual(e.referenceImage?.hasPrefix("sheet-"), true)
        XCTAssertEqual(seedArt(u, e.referenceImage), 1, "the one the player approved")
        XCTAssertEqual(e.approved?.count, 1)
        XCTAssertEqual(e.approved?.first?.file, e.referenceImage)
        XCTAssertEqual(seedArt(u, "sheet-a.png"), 2)
    }

    func testNothingIsApprovedUnseen() throws {
        let u = try install(1, byte: 1)
        let p = try pack(u), item = try XCTUnwrap(p.items.first)
        _ = try install(2, look: "blue coat", byte: 2)
        XCTAssertThrowsError(try store.setApproved(true, item, of: u, story: nil))
        XCTAssertNil(try seedLook(u).approved)
    }

    // MARK: A story, and a starting point from it

    private func played(in u: UniverseMeta) -> StoryMeta {
        let s = store.createStory(title: "Fen run", bible: "## Player character\nMira.", universe: u)
        store.saveWorld(World(entries: [WorldEntry(id: "grukk", kind: .person, name: "Grukk", known: "The gatekeeper.", common: true),
                                        WorldEntry(id: "wisp", kind: .person, name: "The Grey Wisp", known: "Nobody met it.")]), for: s)
        store.saveVisualGuide(VisualGuide(entries: [stored("grukk", file: "sheet-g.png"), stored("wisp", file: "sheet-w.png")]), for: s)
        for f in ["sheet-g.png", "sheet-w.png"] { try? Data([137, 80, 78, 71, 7]).write(to: store.artDir(s).appendingPathComponent(f)) }
        return s
    }

    func testWhatNobodyFoundOutIsNotOnThePage() throws {
        let u = store.createUniverse(name: "Fen")
        _ = played(in: u)
        XCTAssertEqual(try pack(u).items.map(\.name), ["Grukk"])
    }

    func testAStartingPointKeepsWhatIsApprovedAndWhatIsTakenBack() throws {
        let u = store.createUniverse(name: "Fen"), s = played(in: u)
        try approve(u)
        XCTAssertEqual(store.visualGuide(for: s).entry("grukk")?.approved?.first?.yours, true, "without a starting point it's kept in the story")
        func save() throws {
            var o = UniverseLibrary.options(for: s, store: store)
            o.secrets = .sealed
            try store.saveStartingPoint(from: s, options: o)
        }
        try save()
        func seeded() throws -> VisualEntry { try XCTUnwrap(store.universeCanon(u, era: nil)?.looks.entry("grukk")) }
        XCTAssertEqual(try seeded().approved?.first?.yours, true)

        let p = try pack(u)
        XCTAssertNil(p.story)
        try store.setApproved(false, try XCTUnwrap(p.items.first), of: u, story: nil)
        try save()
        XCTAssertNil(try seeded().approved, "taken back on the page")

        try approve(u)
        var g = store.visualGuide(for: s)
        g.entries[0].approved = nil
        store.saveVisualGuide(g, for: s)
        try save()
        XCTAssertEqual(try seeded().approved?.first?.yours, true, "approved on the page, not in the story")
    }

    private func saveStart(_ s: StoryMeta) throws {
        var o = UniverseLibrary.options(for: s, store: store)
        o.secrets = .sealed
        try store.saveStartingPoint(from: s, options: o)
    }

    func testANewStartingPointKeepsThePictureApprovedInTheOldOne() throws {
        let u = store.createUniverse(name: "Fen"), s = played(in: u)
        try saveStart(s)
        try approve(u)
        XCTAssertNil(store.visualGuide(for: s).entry("grukk")?.approved)
        // The story paints another sheet of the same look.
        var g = store.visualGuide(for: s)
        let i = try XCTUnwrap(g.entries.firstIndex { $0.key == "grukk" })
        g.entries[i].referenceImage = "sheet-h.png"
        store.saveVisualGuide(g, for: s)
        try Data([137, 80, 78, 71, 8]).write(to: store.artDir(s).appendingPathComponent("sheet-h.png"))
        try saveStart(s)
        let e = try XCTUnwrap(store.universeCanon(u, era: nil)?.looks.entry("grukk"))
        XCTAssertEqual(e.referenceImage, "sheet-g.png")
        XCTAssertEqual(e.approved?.first?.yours, true)
        XCTAssertEqual(seedArt(u, "sheet-g.png"), 7)
    }

    func testASharedFileHasWhatWasApprovedOnThePage() throws {
        let u = store.createUniverse(name: "Fen"), s = played(in: u)
        try saveStart(s)
        try approve(u)
        let part = try UniverseLibrary.contents(of: s, store: store, options: UniverseLibrary.options(for: s, store: store)).part
        let marks = part.guide.entry("grukk")?.approved
        XCTAssertEqual(marks?.map(\.file), ["sheet-g.png"])
        XCTAssertNil(marks?.first?.yours)
    }

    func testAnotherPictureOfThatNameInTheStoryIsNotApproved() throws {
        let u = store.createUniverse(name: "Fen"), s = played(in: u)
        try saveStart(s)
        try approve(u)
        try Data([137, 80, 78, 71, 9]).write(to: store.artDir(s).appendingPathComponent("sheet-g.png"))
        let part = try UniverseLibrary.contents(of: s, store: store, options: UniverseLibrary.options(for: s, store: store)).part
        XCTAssertEqual(part.guide.entry("grukk")?.referenceImage, "sheet-g.png")
        XCTAssertNil(part.guide.entry("grukk")?.approved)
    }

    func testAWaitingSheetFromBeforeOpens() throws {
        let old = Data(#"{"key":"orla","file":"draft-a.png","base":"sheet-a.png","changes":[],"look":"red coat","lookBefore":"red coat"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(SheetDraft.self, from: old).repaintAfter)
    }

    func testAKnownPlaceWithASecretKeepsItsViewsInAFile() {
        var mill = entry("mill", "old mill", file: "sheet-m.png", kind: "place")
        mill.plates = [plate(.view, "v1.jpg", "old mill", label: "from the ford")]
        PictureMarks.set(true, "v1.jpg", of: &mill, lookHash: PlateRules.lookHash(mill.look))
        func part(known: Bool) -> UniverseLibrary.OpenPart {
            var o = UniverseLibrary.ExportOptions(title: "Fen")
            o.secrets = .sealed
            o.pictures = [.places]
            let world = World(entries: [WorldEntry(id: "mill", kind: .place, name: "Mill", known: "A mill.", secret: "It hides a cellar.", common: known)])
            return UniverseLibrary.openPart(world: world, base: nil, looks: VisualGuide(entries: [mill]), players: .init(), options: o)
        }
        XCTAssertEqual(part(known: true).guide.entry("mill")?.approved?.map(\.file), ["v1.jpg"])
        XCTAssertTrue(part(known: true).pictures.contains("v1.jpg"))
        XCTAssertNil(part(known: false).guide.entry("mill"))
        XCTAssertFalse(part(known: false).pictures.contains("v1.jpg"))
    }

    // MARK: Painting unasked

    func testNothingUnaskedTakesTheApprovedPicturesPlace() {
        XCTAssertTrue(PictureMarks.replacesApproved(entry(approved: true)))
        XCTAssertFalse(PictureMarks.replacesApproved(entry()))
        var beast = entry("gnarl", "horned beast", file: "scene.png", kind: KindRules.kind)
        beast.plates = [plate(.turnaround, "plate-t.png", "horned beast")]
        XCTAssertFalse(PictureMarks.replacesApproved(beast, plate: .turnaround))
        PictureMarks.set(true, "plate-t.png", of: &beast, lookHash: PlateRules.lookHash(beast.look))
        XCTAssertTrue(PictureMarks.replacesApproved(beast, plate: .turnaround), "approved, though a scene is the reference now")
        XCTAssertFalse(PictureMarks.replacesApproved(beast))
    }

    func testAnApprovedLineupIsNotPaintedAgainEverySession() {
        var e = entry("kith", "scaled folk", file: "plate-1.png", kind: KindRules.kind)
        e.plates = [plate(.lineup, "plate-1.png", "scaled folk")]
        XCTAssertTrue(PictureMarks.wantsTurnaround(e, stale: false))
        PictureMarks.set(true, "plate-1.png", of: &e, lookHash: PlateRules.lookHash(e.look))
        XCTAssertFalse(PictureMarks.wantsTurnaround(e, stale: false))
        XCTAssertTrue(PictureMarks.wantsTurnaround(e, stale: true))
    }

    func testAPictureLeftOutTakesItsMarkAlong() {
        let g = VisualGuide(entries: [entry(approved: true)])
        let with = UniverseLibrary.exportGuide(g, players: [], readyMade: [], pictures: [.characters]).guide.entries.first
        XCTAssertEqual(with?.approved?.count, 1)
        XCTAssertNil(with?.approved?.first?.yours, "whose it was stays here")
        XCTAssertNil(UniverseLibrary.exportGuide(g, players: [], readyMade: [], pictures: []).guide.entries.first?.approved)
        var stale = g
        stale.entries[0].reword("blue coat")
        XCTAssertNil(UniverseLibrary.exportGuide(stale, players: [], readyMade: [], pictures: [.characters]).guide.entries.first?.approved)
    }
}
