import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Older looks go to the PC and come back as one line per fact. Everyone here is made up.
final class LookHandoverTests: XCTestCase {
    private let oldLook = "Woman, 40 years old, short black hair."
    private var hash: String { PlateRules.lookHash(oldLook) }

    private func old(_ entry: String = "", look: String? = nil) -> Data {
        Data(#"{"style":"ink","entries":[{"key":"orla","kind":"character","name":"Orla","voice":"low","look":"\#(look ?? oldLook)"\#(entry)}]}"#.utf8)
    }

    private func new(_ entry: String = "", traits: String? = nil, style: String = "ink") -> Data {
        let lines = traits ?? #"{"key":"age","text":"40 years old"},{"key":"gender","text":"Woman"},{"key":"hair","text":"short black hair"}"#
        return Data(#"{"format":3,"style":"\#(style)","entries":[{"key":"orla","kind":"character","name":"Orla","voice":"low","traits":[\#(lines)]\#(entry)}]}"#.utf8)
    }

    private func problem(_ a: Data, _ b: Data) -> String? { LookHandover.problem(old: a, new: b, guide: nil) }

    private var newHash: String {
        PlateRules.lookHash(LookFacts.text([LookTrait(key: "age", text: "40 years old"), LookTrait(key: "gender", text: "Woman"),
                                           LookTrait(key: "hair", text: "short black hair")]))
    }

    // MARK: What may come back

    func testTheSameLookAsLinesIsFine() {
        XCTAssertNil(problem(old(), new()))
    }

    func testAnythingElseThatChangedIsNot() {
        XCTAssertNotNil(problem(old(), new(style: "oil")))
        XCTAssertNotNil(problem(old(), new(#","born":1200"#)))
        XCTAssertNotNil(problem(old(#","ageHidden":true"#), new()))
        XCTAssertNotNil(problem(old(), old()))
        XCTAssertNotNil(problem(old(), Data(#"{"format":3,"style":"ink","entries":[]}"#.utf8)))
        XCTAssertNotNil(problem(old(), Data("no".utf8)))
    }

    func testOneLinePerFact() {
        XCTAssertNotNil(problem(old(), new(traits: #"{"key":"age","text":"40 years old"},{"key":"age","text":"40"}"#)))
        XCTAssertNotNil(problem(old(), new(traits: #"{"key":"look","text":"\#(oldLook)"}"#)))
        XCTAssertNotNil(problem(old(), new(traits: "")))
    }

    func testNobodyGrowsUpOnTheWay() {
        let child = old(look: "A girl of twelve with red hair")
        XCTAssertNotNil(problem(child, new()))
        XCTAssertNil(problem(child, new(traits: #"{"key":"age","text":"12 years old"},{"key":"gender","text":"Girl"},{"key":"hair","text":"red hair"}"#)))
        // An age the app guessed is no adult's age, before or after.
        let guessed = old(#","traits":[{"key":"age","text":"40 years old"},{"key":"gender","text":"Woman"}],"guessed":["age"]"#)
        XCTAssertNotNil(problem(guessed, new(traits: #"{"key":"age","text":"40 years old"},{"key":"gender","text":"Woman"}"#)))
        XCTAssertNil(problem(guessed, new(traits: #"{"key":"age","text":"40 years old","by":"unconfirmed"},{"key":"gender","text":"Woman"}"#)))
    }

    func testAChangeOverTimeMayNotGoMissing() {
        let layer = #","layers":[{"id":"scar","label":"The duel","type":"other","start":{"chapter":2},"lasts":"permanent","paint":"swap","sets":{"marks":"a scar"}}]"#
        XCTAssertNotNil(problem(old(layer), new()))
        XCTAssertNil(problem(old(layer), new(layer)))
    }

    // MARK: There and back

    private func stories() throws -> (StoryStore, StoryMeta, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("handover-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let store = StoryStore(root: root.appendingPathComponent("Stories"))
        let s = store.createStory(title: "The Salt Gate", bible: "# Bible")
        let dir = store.dir(s)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(LookFile.story))
        try old().write(to: dir.appendingPathComponent("visual.json"))
        return (store, s, dir)
    }

    private func answer(_ s: StoryMeta, _ files: [String: Data], from: Data) throws -> Data {
        try JSON.encoder.encode(LookParcel(id: s.id, kind: .story, files: files, madeFrom: ["visual.json": PlateRules.fingerprint(from)]))
    }

    func testOnlyLookFilesAreSent() async throws {
        let (store, s, dir) = try stories()
        try Data("secret".utf8).write(to: dir.appendingPathComponent("notes.json"))
        var sent: [LookParcel] = []
        let report = await LookHandover.run(store, fetch: { _ in nil }, send: { data in
            if let p = try? JSONDecoder().decode(LookParcel.self, from: data) { sent.append(p) }
            return true
        })
        XCTAssertEqual(report, .init(sent: 1))
        XCTAssertEqual(sent, [LookParcel(id: s.id, kind: .story, files: ["visual.json": old()])])
        XCTAssertEqual(store.looksState(of: s), .needsConverting)
        let off = await LookHandover.run(store, fetch: { _ in nil }, send: { _ in false })
        XCTAssertEqual(off, .init(unreachable: 1))
    }

    func testAConvertedStoryIsTakenBackAndOpens() async throws {
        let (store, s, dir) = try stories()
        let rewind = dir.appendingPathComponent("rewind")
        try FileManager.default.createDirectory(at: rewind, withIntermediateDirectories: true)
        let unsent = dir.appendingPathComponent("unsent.json")
        try Data(#"{"draft":"I wait.","turn":{"count":4,"changes":{"looks":{"orla":{"before":{"look":"x"}}},"world":{}}}}"#.utf8).write(to: unsent)
        let back = try answer(s, [LookFile.story: new()], from: old())
        let report = await LookHandover.run(store, fetch: { _ in back }, send: { _ in XCTFail("nothing to send"); return true })
        XCTAssertEqual(report, .init(converted: 1))
        XCTAssertEqual(store.looksState(of: s), .ready)
        XCTAssertEqual(store.visualGuide(for: s).entries.first?.line("hair")?.text, "short black hair")
        XCTAssertFalse(FileManager.default.fileExists(atPath: rewind.path))
        let words = JSON.parse(try Data(contentsOf: unsent))
        XCTAssertEqual(words?["draft"]?.stringValue, "I wait.")
        XCTAssertEqual(words?["turn"]?["count"], .number(4))
        XCTAssertEqual(words?["turn"]?["changes"]?["looks"], .object([:]))
        // The old file stays until the story is opened.
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("visual.json").path))
        LookHandover.dropOldFiles(in: dir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("visual.json").path))
        XCTAssertEqual(store.looksState(of: s), .ready)
    }

    func testAStoryPlayedInBetweenIsSentAgain() async throws {
        let (store, s, _) = try stories()
        let back = try answer(s, [LookFile.story: new()], from: Data("another".utf8))
        let report = await LookHandover.run(store, fetch: { _ in back }, send: { _ in true })
        XCTAssertEqual(report, .init(sent: 1))
        XCTAssertEqual(store.looksState(of: s), .needsConverting)
    }

    func testAWrongAnswerChangesNothing() async throws {
        let (store, s, dir) = try stories()
        let rewind = dir.appendingPathComponent("rewind")
        try FileManager.default.createDirectory(at: rewind, withIntermediateDirectories: true)
        for files in [[LookFile.story: new(style: "oil")], [LookFile.story: new(), "bible.md": Data()], [:]] {
            let back = try answer(s, files, from: old())
            let report = await LookHandover.run(store, fetch: { _ in back }, send: { _ in true })
            XCTAssertEqual(report, .init(refused: 1))
        }
        XCTAssertEqual(store.looksState(of: s), .needsConverting)
        XCTAssertTrue(FileManager.default.fileExists(atPath: rewind.path))
    }

    func testAUniverseStoppedHalfwayIsFinished() async throws {
        let (store, s, _) = try stories()
        store.delete(s)
        let u = store.createUniverse(name: "Harbour"), seed = store.seedDir(u)
        try FileManager.default.createDirectory(at: seed, withIntermediateDirectories: true)
        let oldTimeline = Data(#"{"version":1,"eras":[]}"#.utf8), newTimeline = Data(#"{"eras":[],"version":1}"#.utf8)
        try old().write(to: seed.appendingPathComponent("looks.json"))
        try newTimeline.write(to: store.timelineURL(u))           // saved before the app was closed
        let back = try JSON.encoder.encode(LookParcel(id: u.id, kind: .universe, files: ["looks.json": new(), "timeline.json": newTimeline],
                                                      madeFrom: ["looks.json": PlateRules.fingerprint(old()), "timeline.json": PlateRules.fingerprint(oldTimeline)]))
        let report = await LookHandover.run(store, fetch: { _ in back }, send: { _ in true })
        XCTAssertEqual(report, .init(converted: 1))
        XCTAssertEqual(store.seedState(of: u), .ready)
    }

    func testWhatThePlayerReads() {
        XCTAssertEqual(LookHandover.Report().line, "Nothing needs converting.")
        XCTAssertEqual(LookHandover.Report(converted: 2, sent: 1).line, "2 converted, 1 sent, waiting for your PC.")
    }
}
