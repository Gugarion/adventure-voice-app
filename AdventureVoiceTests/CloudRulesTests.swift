import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// iCloud records for shared tables and story sync: names, zones, and what a sync does.
final class CloudRulesTests: XCTestCase {
    func testRecordNamesAreStableShortAndPlain() {
        let path = "\(UUID().uuidString)/moves/\(String(repeating: "k", count: 120))-1712345678901.json"
        let a = CloudRules.recordName(path)
        XCTAssertEqual(a, CloudRules.recordName(path))
        XCTAssertNotEqual(a, CloudRules.recordName(path + "x"))
        XCTAssertEqual(a.count, 65)
        XCTAssertTrue(a.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }

    func testPathsAndZones() {
        XCTAssertEqual(CloudRules.dir("abc/moves/p-1.json"), "abc/moves")
        XCTAssertEqual(CloudRules.name("abc/moves/p-1.json"), "p-1.json")
        XCTAssertEqual(CloudRules.dir("table.json"), "")
        let id = UUID()
        XCTAssertEqual(CloudRules.story(fromZone: CloudRules.zoneName(id)), id)
        XCTAssertNil(CloudRules.story(fromZone: CloudRules.libraryZone))
        XCTAssertNil(CloudRules.story(fromZone: "table-nope"))
    }

    func testAMoveFileSaysWhoSentItAndWhen() {
        let phone = "ab-_C.d-9"
        let file = CloudRules.moveFile(phone: phone, at: Date(timeIntervalSince1970: 1_733_283_478.5))
        XCTAssertEqual(file, "ab-_C.d-9-1733283478500.json")
        XCTAssertEqual(CloudRules.moveSender("story/moves/" + file), phone)
        XCTAssertEqual(CloudRules.moveTime(file), 1_733_283_478.5)
        XCTAssertNil(CloudRules.moveSender("story/moves/ab.cd.json"))
        XCTAssertNil(CloudRules.moveSender("story/moves/-1733283478500.json"))
    }

    func testAPlayersPhoneOnlyTrustsWhatTheHostWrote() {
        let me = "__me__"
        XCTAssertTrue(CloudRules.fromHost(editor: "host", zoneOwner: "host", me: me))
        XCTAssertFalse(CloudRules.fromHost(editor: "someone", zoneOwner: "host", me: me))
        XCTAssertFalse(CloudRules.fromHost(editor: me, zoneOwner: "host", me: me))
        XCTAssertFalse(CloudRules.fromHost(editor: nil, zoneOwner: "host", me: me))
        XCTAssertTrue(CloudRules.fromHost(editor: "someone", zoneOwner: me, me: me), "the host reads everyone's moves")
    }

    func testWhatSyncs() {
        XCTAssertTrue(CloudRules.syncs("Stories/abc/meta.json"))
        XCTAssertTrue(CloudRules.syncs("Universes/u1/bible.md"))
        XCTAssertFalse(CloudRules.syncs("Stories/abc/rewind/index.json"))
        XCTAssertFalse(CloudRules.syncs("Stories/abc/party.json.bad-2026-12-01"))
        XCTAssertFalse(CloudRules.syncs("Stories/format.json"))
        XCTAssertFalse(CloudRules.syncs("Stories/abc/.DS_Store"))
        XCTAssertFalse(CloudRules.syncs("meta.json"))
    }

    func testNewerCopyWins() {
        let t = Date()
        let p = SyncPlan.plan(local: ["a": t, "b": t, "c": t], remote: ["a": t.addingTimeInterval(60), "b": t.addingTimeInterval(-60), "c": t.addingTimeInterval(0.4)], base: ["a", "b", "c"])
        XCTAssertEqual(p, SyncPlan(upload: ["b"], download: ["a"]))
    }

    func testNewFilesSpreadAndDeletionsFollow() {
        let t = Date()
        // First sync on a second phone: nothing in common yet, so nothing is deleted.
        let first = SyncPlan.plan(local: ["mine": t], remote: ["theirs": t], base: [])
        XCTAssertEqual(first, SyncPlan(upload: ["mine"], download: ["theirs"]))
        // Later: a file both had is gone on one side, so it goes on the other.
        let later = SyncPlan.plan(local: ["kept": t, "goneThere": t], remote: ["kept": t, "goneHere": t], base: ["kept", "goneThere", "goneHere"])
        XCTAssertEqual(later, SyncPlan(deleteLocal: ["goneThere"], deleteRemote: ["goneHere"]))
    }

    func testOnlyFilesOnBothSidesAreRemembered() {
        // An upload that failed isn't remembered, so it's tried again rather than taken for a deletion.
        XCTAssertEqual(SyncPlan.base(local: ["a", "b"], remote: ["a"]), ["a"])
    }

    func testAPushDoesOnlyTheWorkItIsFor() {
        XCTAssertTrue(CloudRules.pushWork("shared-changes") == (table: true, stories: false), "a joined table: no story sync")
        XCTAssertTrue(CloudRules.pushWork("private-changes") == (table: false, stories: true))
        XCTAssertTrue(CloudRules.pushWork(nil) == (table: true, stories: true))
    }

    // MARK: Finished chapters' pages

    func testAChaptersFileIsNamedByWhatIsInIt() {
        let one = CloudRules.chapterFile(3, Data("a".utf8))
        XCTAssertEqual(one, CloudRules.chapterFile(3, Data("a".utf8)))
        XCTAssertNotEqual(one, CloudRules.chapterFile(3, Data("b".utf8)))
        XCTAssertTrue(one.hasPrefix("3-") && one.hasSuffix(".json"), one)
        XCTAssertEqual(CloudRules.chapter(ofFile: one), 3)
        XCTAssertEqual(CloudRules.chapter(ofFile: "12.json"), 12, "a page from a host nearby")
        XCTAssertNil(CloudRules.chapter(ofFile: "table.json"))
        XCTAssertNil(CloudRules.chapter(ofFile: "3-abc"))
        XCTAssertNil(CloudRules.chapter(ofFile: ""))
    }

    func testOnlyPagesThatDontHoldAnyMoreAreRemoved() {
        let shared: Set<String> = ["1-aa.json", "2-bb.json", "2-cc.json", "3-dd.json", "odd.json"]
        XCTAssertEqual(CloudRules.staleChapters(shared, finished: [1, 2], made: [2: "2-cc.json"]), ["2-bb.json", "3-dd.json", "odd.json"])
        XCTAssertEqual(CloudRules.staleChapters(shared, finished: [1, 2, 3], made: [:]), ["odd.json"], "a page not made again yet stays")
    }
}
