import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Our site, in memory.
private final class FakeSite: CatalogSite, @unchecked Sendable {
    private let lock = NSLock()
    private var pages: [URL: Data] = [:]
    /// Answers to give first, before the page itself.
    private var before: [URL: [SiteAnswer]] = [:]
    private var log: [URL] = []
    private var hook: (@Sendable (URL) async -> Void)?

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    func put(_ url: URL, _ d: Data) { locked { pages[url] = d } }
    func first(_ url: URL, _ answers: [SiteAnswer]) { locked { before[url] = answers } }
    func onAsk(_ h: @escaping @Sendable (URL) async -> Void) { locked { hook = h } }
    var asked: [URL] { locked { log } }
    func forget() { locked { log = [] } }

    func get(_ url: URL, etag: String?, limit: Int) async -> SiteAnswer {
        let h = locked { () -> (@Sendable (URL) async -> Void)? in log.append(url); return hook }
        await h?(url)
        return locked {
            if var list = before[url], !list.isEmpty {
                let a = list.removeFirst()
                before[url] = list
                return a
            }
            guard let d = pages[url] else { return .refused }
            let tag = UniversePackage.sha256(d)
            if etag == tag { return .unchanged }
            return d.count > limit ? .refused : .found(d, etag: tag)
        }
    }
}

/// The list on the phone, and downloads from it, against a site in memory.
@MainActor
final class CatalogDownloadTests: XCTestCase {
    private let lib = SampleLibrary()
    private let id = UUID()
    private var folder: URL!
    private var store: StoryStore!
    private var site: FakeSite!
    private let address = LibraryAddress(configured: "https://play.vale-maker.com/library")!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
        site = FakeSite()
        LibraryVerdicts.retired = []
        LibraryVerdicts.blocked = []
    }

    override func tearDown() async throws {
        LibraryVerdicts.retired = []
        LibraryVerdicts.blocked = []
        try? FileManager.default.removeItem(at: folder)
    }

    private func catalogStore(_ a: LibraryAddress? = LibraryAddress(configured: "https://play.vale-maker.com/library"), keys: OfficialKeys? = nil) -> CatalogStore {
        CatalogStore(address: a, site: site, keys: keys ?? lib.keys, folder: folder.appendingPathComponent("Library"), now: { [unowned self] in clock })
    }

    private func publish(_ list: [String: Any], by key: SampleLibrary.Key? = nil) throws {
        site.put(address.list, try SampleLibrary.envelope(list, by: [key ?? lib.main]))
    }

    private var work: URL { folder.appendingPathComponent("Work") }

    private func download(free: Int? = nil, now: Date = Date(), waits: @escaping () async -> Void = {}) -> CatalogDownload {
        let keys = lib.keys
        return CatalogDownload(address: address, site: site, store: store, keys: { keys }, work: work,
                               phone: DownloadPhone(appVersion: "2.0", freeBytes: { free }, waitForConnection: waits, pause: { _ in }), now: now)
    }

    /// Puts a universe's pieces on the site and gives back its place in the list.
    private func put(_ data: Data, update: Int, _ more: [String: Any] = [:]) throws -> UniverseCatalog.Entry {
        for p in SampleLibrary.cut(data) { site.put(address.piece(UniversePackage.sha256(p)), p) }
        let l = SampleLibrary.list(1, [SampleLibrary.entry(id, update: update, files: [try SampleLibrary.file(data)], more)])
        let a = try UniverseCatalog.accept(SampleLibrary.envelope(l, by: [lib.main]), last: nil, keys: lib.keys, retired: [])
        return try XCTUnwrap(a.catalog.universes.first)
    }

    private func pieces(_ e: UniverseCatalog.Entry) -> [URL] { e.files[0].pieces.map { address.piece($0.sha256) } }

    private func leftovers() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: work.path)) ?? [] }

    /// Every file below a folder with its bytes.
    private func contents(_ root: URL) throws -> [String: Data] {
        var out: [String: Data] = [:]
        for case let path as String in try XCTUnwrap(FileManager.default.enumerator(atPath: root.path)) {
            if let d = try? Data(contentsOf: root.appendingPathComponent(path)) { out[path] = d }
        }
        return out
    }

    // MARK: The list

    func testTheListIsKeptAndTheLastGoodOneStays() async throws {
        let one = SampleLibrary.entry(id, files: [SampleLibrary.anyFile])
        try publish(SampleLibrary.list(5, [one]))
        let s = catalogStore()
        XCTAssertNil(s.catalog)
        await s.refresh()
        XCTAssertEqual(s.catalog?.universes.map(\.id), [id])
        XCTAssertNil(s.trouble)
        XCTAssertEqual(s.checked, clock)

        clock += 100
        await s.refresh()
        XCTAssertNil(s.trouble, "not changed")
        XCTAssertEqual(s.checked, clock)

        let good = clock
        clock += 100
        for (answer, trouble) in [(SiteAnswer.unreachable, CatalogStore.Trouble.unreachable), (.refused, .unreachable), (.found(Data("no".utf8), etag: "x"), .unsafe),
                                  (.found(try SampleLibrary.envelope(SampleLibrary.list(4), by: [lib.main]), etag: "x"), .unsafe),
                                  (.found(try SampleLibrary.envelope(SampleLibrary.list(9, version: 2), by: [lib.main]), etag: "x"), .newerApp)] {
            site.first(address.list, [answer])
            await s.refresh()
            XCTAssertEqual(s.trouble, trouble)
            XCTAssertEqual(s.catalog?.number, 5)
            XCTAssertEqual(s.checked, good)
        }
        let again = catalogStore()
        XCTAssertEqual(again.catalog?.number, 5, "after a restart")
        XCTAssertEqual(again.checked, good)
    }

    func testAChangedListOnThePhoneCountsForNothing() async throws {
        try publish(SampleLibrary.list(5))
        await catalogStore().refresh()
        XCTAssertNotNil(catalogStore().catalog)
        XCTAssertNil(catalogStore(keys: SampleLibrary().keys).catalog)
    }

    func testARetiredKeyAndABlockReachThePhone() async throws {
        let main = SampleLibrary.text(lib.main)
        let ours = try UniverseLibrary.install(try UniverseLibrary.open(lib.universe(id, version: 1), keys: lib.keys), store: store, keys: lib.keys).universe
        let s = store.createStory(title: "New run", bible: "", universe: ours)
        try publish(SampleLibrary.list(5, retired: [main], blocked: [["id": id.uuidString, "reason": "A complaint."]]), by: lib.spare)
        await catalogStore().refresh()
        XCTAssertEqual(LibraryVerdicts.retired, [main])
        XCTAssertFalse(store.isOfficial(ours, keys: lib.keys.without(LibraryVerdicts.retired)))
        XCTAssertEqual(LibraryVerdicts.blocked, [id])
        XCTAssertThrowsError(try UniverseLibrary.install(try UniverseLibrary.open(lib.universe(id, version: 2), keys: lib.keys), store: store, keys: lib.keys))
        XCTAssertThrowsError(try UniverseLibrary.export(story: s, store: store, options: .init(title: "Mine")))
        XCTAssertNotNil(catalogStore().catalog, "a list by the spare still counts")

        try publish(SampleLibrary.list(6), by: lib.spare)
        await catalogStore().refresh()
        XCTAssertEqual(LibraryVerdicts.blocked, [], "a block can be lifted")
        XCTAssertEqual(LibraryVerdicts.retired, [main], "a key never comes back")
    }

    func testWithoutAnAddressOrKeysNothingIsAsked() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1, ["cover": ["sha256": String(repeating: "a", count: 64), "bytes": 3]])
        for s in [catalogStore(nil), catalogStore(keys: OfficialKeys(main: "", spare: nil))] {
            await s.refresh()
            let cover = await s.cover(of: e)
            XCTAssertNil(cover)
            XCTAssertFalse(s.isDue(.init(switchedOn: true, hasOneOfOurs: true, firstStart: false, lowData: false, turnUnderWay: false)))
        }
        XCTAssertEqual(site.asked, [])
    }

    func testTheDailyLook() async throws {
        let fine = CatalogStore.Moment(switchedOn: true, hasOneOfOurs: true, firstStart: false, lowData: false, turnUnderWay: false)
        let s = catalogStore()
        XCTAssertTrue(s.isDue(fine))
        for change in [\CatalogStore.Moment.firstStart, \.lowData, \.turnUnderWay] {
            var m = fine
            m[keyPath: change] = true
            XCTAssertFalse(s.isDue(m))
        }
        for change in [\CatalogStore.Moment.switchedOn, \.hasOneOfOurs] {
            var m = fine
            m[keyPath: change] = false
            XCTAssertFalse(s.isDue(m))
        }
        site.first(address.list, [.unreachable])
        await s.refresh()
        XCTAssertFalse(s.isDue(fine), "one try a day, also when it failed")
        clock += 86_000
        XCTAssertFalse(catalogStore().isDue(fine), "after a restart too")
        clock += 500
        XCTAssertTrue(s.isDue(fine))
        clock -= 900_000
        XCTAssertTrue(s.isDue(fine), "the clock was set back")
    }

    func testCovers() async throws {
        let jpg = Data("a cover".utf8), hash = UniversePackage.sha256(jpg)
        try publish(SampleLibrary.list(5, [SampleLibrary.entry(id, files: [SampleLibrary.anyFile], ["cover": ["sha256": hash, "bytes": jpg.count]])]))
        let s = catalogStore()
        await s.refresh()
        let e = try XCTUnwrap(s.catalog?.universes.first)
        site.put(address.cover(hash), Data("another".utf8))
        let wrong = await s.cover(of: e)
        XCTAssertNil(wrong)
        site.put(address.cover(hash), jpg)
        let right = await s.cover(of: e)
        XCTAssertEqual(right, jpg)
        site.forget()
        let kept = await s.cover(of: e)
        XCTAssertEqual(kept, jpg)
        XCTAssertEqual(site.asked, [])
        try publish(SampleLibrary.list(6))
        await s.refresh()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Library/covers").path), [])
    }

    // MARK: A download

    func testADownloadIsAddedAsOurs() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1)
        XCTAssertEqual(UniverseLibrary.plan(for: e, store: store, keys: lib.keys).kind, .add)
        let d = download()
        XCTAssertTrue(d.start(e))
        XCTAssertFalse(d.start(e), "one at a time")
        await d.finish()
        let u = try XCTUnwrap(store.universe(ofFile: id))
        XCTAssertEqual(d.phase, .added(u.id, updated: false))
        XCTAssertTrue(store.isOfficial(u, keys: lib.keys))
        XCTAssertEqual(site.asked, pieces(e))
        XCTAssertEqual(leftovers(), [])
        XCTAssertEqual(UniverseLibrary.plan(for: e, store: store, keys: lib.keys).kind, .same)
    }

    func testAnUpdateChangesNoStory() async throws {
        let first = download()
        first.start(try put(lib.universe(id, version: 1), update: 1))
        await first.finish()
        let u = try XCTUnwrap(store.universe(ofFile: id))
        let s = store.createStory(title: "New run", bible: "The player's own words.", universe: u)
        let before = try contents(store.root)
        let e = try put(lib.universe(id, version: 2, mill: "Burnt down."), update: 2)
        XCTAssertEqual(UniverseLibrary.plan(for: e, store: store, keys: lib.keys).kind, .update)
        let d = download()
        d.start(e)
        await d.finish()
        XCTAssertEqual(d.phase, .added(u.id, updated: true))
        XCTAssertEqual(try contents(store.root), before)
        XCTAssertEqual(store.world(for: s).entries.first { $0.id == "mill" }?.known, "A mill.")
        XCTAssertEqual(store.version(ofFile: id), 2)
    }

    func testABreakInPieceThreeGoesOnByItself() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1)
        site.first(pieces(e)[2], [.unreachable, .unreachable, .unreachable, .unreachable])
        var seen: [CatalogDownload.Phase] = []
        var d: CatalogDownload!
        d = download(waits: { await MainActor.run { seen.append(d.phase) } })
        d.start(e)
        await d.finish()
        let f = e.files[0]
        XCTAssertEqual(seen, [.paused(done: f.pieces[0].bytes + f.pieces[1].bytes, of: f.bytes)], "three tries, then it waits")
        XCTAssertNotNil(store.universe(ofFile: id))
        XCTAssertEqual(site.asked.filter { $0 == pieces(e)[0] }.count, 1, "finished pieces aren't fetched again")
    }

    func testAWrongPieceChangesNothing() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1)
        site.first(pieces(e)[1], [.found(Data("half".utf8), etag: nil)])
        let once = download()
        once.start(e)
        await once.finish()
        let u = try XCTUnwrap(store.universe(ofFile: id), "a second try was right")

        let before = try contents(store.dir(u))
        let next = try put(lib.universe(id, version: 2, mill: "Burnt down."), update: 2)
        site.put(pieces(next)[1], Data(count: next.files[0].pieces[1].bytes))
        let d = download()
        d.start(next)
        await d.finish()
        XCTAssertEqual(d.phase, .failed(.didntMatch))
        XCTAssertEqual(leftovers(), [])
        XCTAssertEqual(try contents(store.dir(u)), before)
    }

    func testAFileThatIsntWhatTheListSaysIsRefused() async throws {
        let stranger = SampleLibrary.Key()
        for (data, update) in [(try lib.universe(id, version: 2), 1), (try lib.universe(UUID(), version: 1), 1),
                               (try lib.universe(id, version: 1, signedBy: stranger), 1),
                               (try StoryPlantingTests.universeFile(id: id, version: 1, mill: "A mill.", orla: "red coat", picture: "orla.png"), 1)] {
            let d = download()
            d.start(try put(data, update: update))
            await d.finish()
            XCTAssertEqual(d.phase, .failed(.didntMatch))
        }
        XCTAssertEqual(store.universes().count, 0)
        XCTAssertEqual(leftovers(), [])
    }

    func testStopDeletesWhatWasFetched() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1)
        let third = pieces(e)[2], arrived = expectation(description: "third piece")
        site.onAsk { url in
            guard url == third else { return }
            arrived.fulfill()
            while !Task.isCancelled { await Task.yield() }
        }
        let d = download()
        d.start(e)
        await fulfillment(of: [arrived], timeout: 20)
        XCTAssertEqual(leftovers(), [e.files[0].sha256])
        await d.stop()
        XCTAssertEqual(d.phase, .idle)
        XCTAssertEqual(leftovers(), [])
        XCTAssertEqual(store.universes().count, 0)
        site.onAsk { _ in }
        XCTAssertTrue(d.start(e), "it can start again")
        await d.finish()
        XCTAssertNotNil(store.universe(ofFile: id))
    }

    func testNoSpaceAndNoFit() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1)
        let needed = e.files[0].bytes * 3
        let full = download(free: needed - 1)
        full.start(e)
        XCTAssertEqual(full.phase, .failed(.noSpace(needed: needed)))
        var newer = e
        newer.files[0].lowestApp = "3.0"
        let old = download()
        old.start(newer)
        XCTAssertEqual(old.phase, .failed(.needsNewerApp))
        XCTAssertEqual(site.asked, [])
        let fits = download(free: needed)
        fits.start(e)
        await fits.finish()
        XCTAssertNotNil(store.universe(ofFile: id))
    }

    func testAfterARestartItGoesOnWhereItWas() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1)
        site.first(pieces(e)[3], [.refused, .refused, .refused])
        let d = download()
        d.start(e)
        await d.finish()
        XCTAssertEqual(d.phase, .failed(.unreachable))
        site.forget()
        let again = download()
        again.start(e)
        await again.finish()
        XCTAssertEqual(site.asked, Array(pieces(e)[3...]))
        XCTAssertNotNil(store.universe(ofFile: id))
    }

    func testLeftoversGoAfterAWeek() async throws {
        let e = try put(lib.universe(id, version: 1), update: 1)
        site.first(pieces(e)[3], [.refused, .refused, .refused])
        let d = download()
        d.start(e)
        await d.finish()
        _ = download(now: Date().addingTimeInterval(6 * 86_400))
        XCTAssertEqual(leftovers(), [e.files[0].sha256])
        _ = download(now: Date().addingTimeInterval(8 * 86_400))
        XCTAssertEqual(leftovers(), [])
    }

    func testHiddenThingsStayHidden() async throws {
        let secret = WorldEntry(id: "cellar", kind: .place, name: "HIDDENPLACE", known: "HIDDENTEXT", common: false)
        let data = try lib.universe(id, version: 1, sealed: [secret])
        for raw in [data] + SampleLibrary.cut(data) {
            XCTAssertNil(raw.range(of: Data("HIDDEN".utf8)), "a piece can be opened by anybody")
        }
        let e = try put(data, update: 1)
        XCTAssertFalse("\(e)".contains("HIDDEN"))
        let d = download()
        d.start(e)
        await d.finish()
        XCTAssertFalse("\(d.phase)".contains("HIDDEN"))
        XCTAssertNotNil(store.universe(ofFile: id))
        var broken = e
        broken.files[0].manifest = String(repeating: "b", count: 64)
        let bad = download()
        bad.start(broken)
        await bad.finish()
        XCTAssertEqual(bad.phase, .failed(.didntMatch))
    }
}
