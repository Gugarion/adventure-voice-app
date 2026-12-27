import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What Browse universes and its windows say. Every name is made up.
final class LibraryPagesTests: XCTestCase {
    private typealias Plan = UniverseLibrary.Plan

    private func file(format: Int = 1, lowestApp: String? = nil, bytes: Int = 8_400_000) -> UniverseCatalog.File {
        .init(format: format, lowestApp: lowestApp, bytes: bytes, sha256: "", manifest: "", pieces: [])
    }

    private func entry(_ title: String = "Saltwind Isles", id: UUID = UUID(), update: Int = 2,
                       files: [UniverseCatalog.File]? = nil) -> UniverseCatalog.Entry {
        .init(id: id, update: update, title: title, line: "Harbour towns.", paragraph: "", whatsNew: "A lighthouse.", files: files ?? [file()])
    }

    private func catalog(_ e: [UniverseCatalog.Entry], unread: Set<UUID> = []) -> UniverseCatalog {
        .init(number: 1, retired: [], blocked: [:], universes: e, unread: unread)
    }

    private func inApp(_ title: String, id: UUID = UUID(), version: Int = 1) -> UniverseManifest {
        var m = UniverseManifest(title: title)
        m.id = id
        m.version = version
        return m
    }

    private func items(_ e: [UniverseCatalog.Entry], _ m: [UniverseManifest] = [], online: Bool = true,
                       _ kind: Plan.Kind = .add) -> [LibraryPages.Item] {
        LibraryPages.items(catalog: catalog(e), inApp: m, appVersion: "2.0", online: online) { id, _ in
            Plan(kind: kind, universe: kind == .add ? nil : UniverseMeta(name: "Here"), id: id)
        }
    }

    // MARK: The page

    func testTheSitesUniversesComeFirstAndEachShowsOnce() {
        let both = UUID()
        let all = items([entry("Site"), entry("Both", id: both, update: 3)], [inApp("App"), inApp("Both", id: both, version: 2)])
        XCTAssertEqual(all.map(\.title), ["Site", "Both", "App"])
        XCTAssertNotEqual(all[1].source, .app)                  // the site has the newer one
        XCTAssertEqual(all[2].source, .app)
    }

    func testTheAppsCopyShowsWhenItIsAsNewOrTheOnlyOneThatWorks() {
        let id = UUID()
        XCTAssertEqual(items([entry(id: id, update: 2)], [inApp("Isles", id: id, version: 2)]).map(\.source), [.app])
        XCTAssertEqual(items([entry(id: id, update: 5)], [inApp("Isles", id: id)], online: false).map(\.source), [.app])
        XCTAssertEqual(items([entry(id: id, update: 5, files: [file(lowestApp: "9.0")])], [inApp("Isles", id: id)]).map(\.source), [.app])
    }

    func testEachKindOfCardSaysWhatItIs() {
        func status(_ kind: Plan.Kind, _ files: [UniverseCatalog.File]? = nil) -> String { items([entry(files: files)], kind)[0].status }
        let tooNew = [file(lowestApp: "9.0")]
        XCTAssertEqual(status(.add), "Official \u{00B7} 8.4 MB")
        XCTAssertEqual(status(.add, tooNew), "Needs a newer Adventure Together")
        XCTAssertEqual(status(.same), "On this iPhone")
        XCTAssertEqual(status(.older), "On this iPhone")
        XCTAssertEqual(status(.yours), "You made this one")
        XCTAssertEqual(status(.update), "On this iPhone \u{00B7} Update 2 is available")
        XCTAssertEqual(status(.update, tooNew), "On this iPhone \u{00B7} Update 2 needs a newer Adventure Together")
        XCTAssertEqual(status(.makeOfficial), "You have this one from a person")
        XCTAssertEqual(items([], [inApp("App")])[0].status, "Official \u{00B7} In the app")
    }

    func testOnlyAnUpdateThisAppCanOpenIsOffered() {
        XCTAssertEqual(items([entry()], .update)[0].update, 2)
        XCTAssertNil(items([entry(files: [file(lowestApp: "9.0")])], .update)[0].update)
        XCTAssertNil(items([entry()], .add)[0].update)
        XCTAssertNil(items([entry()], .same)[0].update)
        XCTAssertNil(items([entry()], .makeOfficial)[0].update, "its window says first what that does")
    }

    private func items(_ e: [UniverseCatalog.Entry], _ kind: Plan.Kind) -> [LibraryPages.Item] { items(e, [], online: true, kind) }

    func testTheRowToThePageCountsUpdates() {
        XCTAssertEqual(LibraryPages.browseLine(online: true, updates: 0), "Finished universes to download")
        XCTAssertEqual(LibraryPages.browseLine(online: false, updates: 0), "Universes that come with the app")
        XCTAssertEqual(LibraryPages.browseLine(online: true, updates: 1), "1 update is available")
        XCTAssertEqual(LibraryPages.browseLine(online: true, updates: 2), "2 updates are available")
    }

    func testAnOlderListSaysItsDay() {
        XCTAssertTrue(LibraryPages.words(.unreachable, day: "20 December").hasSuffix("This is the list from 20 December."))
        XCTAssertFalse(LibraryPages.words(.unreachable, day: nil).contains("list"))
    }

    // MARK: Taken out

    func testAUniverseThatWasTakenOutSaysSo() {
        let id = UUID(), list = catalog([entry()])
        func note(_ origin: UUID?, official: Bool = true, _ c: UniverseCatalog?, inApp: Set<UUID> = [], blocked: Set<UUID> = []) -> String? {
            LibraryPages.note(origin: origin, official: official, catalog: c, inApp: inApp, blocked: blocked)
        }
        XCTAssertEqual(note(id, list), "No longer in the library. It stays on this iPhone.")
        XCTAssertTrue(note(id, official: false, list, blocked: [id])?.contains("after a complaint") == true)
        XCTAssertNil(note(nil, list))                                   // made here
        XCTAssertNil(note(id, official: false, list))                   // a friend's was never in it
        XCTAssertNil(note(id, nil))                                     // no list, so nothing is known
        XCTAssertNil(note(id, list, inApp: [id]))
        XCTAssertNil(note(id, catalog([], unread: [id])))               // still there, for a newer app
        XCTAssertNil(note(list.universes[0].id, list))
    }

    // MARK: One universe's window

    private func step(_ e: UniverseCatalog.Entry, _ kind: Plan.Kind = .add, _ phase: CatalogDownload.Phase = .idle,
                      current: UniverseCatalog.Entry? = nil) -> LibraryPages.Step {
        LibraryPages.step(e, plan: Plan(kind: kind, id: e.id), phase: phase, current: current, appVersion: "2.0")
    }

    func testTheWindowFollowsItsOwnDownload() {
        let e = entry()
        XCTAssertEqual(step(e), .offer(bytes: 8_400_000, update: nil, fromPerson: false))
        XCTAssertEqual(step(e, .update), .offer(bytes: 8_400_000, update: 2, fromPerson: false))
        XCTAssertEqual(step(e, .makeOfficial), .offer(bytes: 8_400_000, update: nil, fromPerson: true))
        XCTAssertEqual(step(e, .add, .fetching(done: 1, of: 2), current: e), .fetching(done: 1, of: 2, paused: false))
        XCTAssertEqual(step(e, .add, .paused(done: 1, of: 2), current: e), .fetching(done: 1, of: 2, paused: true))
        XCTAssertEqual(step(e, .add, .adding, current: e), .adding)
        XCTAssertEqual(step(e, .add, .failed(.didntMatch), current: e), .failed(.didntMatch))
        XCTAssertEqual(step(entry(files: [file(lowestApp: "9.0")])), .needsNewerApp)
        XCTAssertEqual(step(e, .yours), .yours)
    }

    func testAnotherDownloadIsWaitedForButItsTroubleIsNotShownHere() {
        let e = entry(), other = entry("Glass Orchard")
        XCTAssertEqual(step(e, .add, .fetching(done: 1, of: 2), current: other), .waiting("Glass Orchard"))
        XCTAssertEqual(step(e, .add, .failed(.unreachable), current: other), .offer(bytes: 8_400_000, update: nil, fromPerson: false))
        XCTAssertEqual(step(e, .same, .fetching(done: 1, of: 2), current: other), .here(e.id))
    }

    func testAfterwardsItSaysWhatHappened() {
        let e = entry(), here = UUID()
        XCTAssertEqual(step(e, .same, .added(here, updated: true), current: e), .added(here, update: 2))
        XCTAssertEqual(step(e, .same, .added(here, updated: false), current: e), .added(here, update: nil))
        // Deleted again since.
        XCTAssertEqual(step(e, .add, .added(here, updated: false), current: e), .offer(bytes: 8_400_000, update: nil, fromPerson: false))
    }

    // MARK: Sizes

    func testSizes() {
        XCTAssertEqual(LibraryPages.size(8_400_000), "8.4 MB")
        XCTAssertEqual(LibraryPages.size(900), "0.1 MB")
        XCTAssertEqual(LibraryPages.size(0), "0.0 MB")
        XCTAssertEqual(LibraryPages.progress(4_000_000, of: 8_400_000), "4.0 of 8.4 MB")
        XCTAssertTrue(LibraryPages.words(.noSpace(needed: 25_200_000)).contains("about 26 MB"))
    }
}
