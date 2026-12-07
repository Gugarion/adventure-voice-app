import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Who gets a "Your turn" notification at an iCloud table, and only once per turn.
final class NudgeRulesTests: XCTestCase {
    func testOnlyPlayersWhoAreUpAreNudged() {
        let statuses: [String: TableActivityStatus] = [
            "sam": TableActivityStatus(phase: .yourTurn, othersWaiting: 1),
            "ana": TableActivityStatus(phase: .waiting, waitingOn: ["Sam"]),
            "kit": TableActivityStatus(phase: .vote),
            "host": TableActivityStatus(phase: .yourTurn),
        ]
        let due = NudgeRules.due(statuses: statuses, chapter: 2, lastEntry: 14, text: "The gate opens.", anyoneCanAct: false, sent: [:], host: "host")
        XCTAssertEqual(due.map(\.phone), ["kit", "sam"])
        XCTAssertEqual(due.map(\.body), ["A vote is open", "Your turn"])
        XCTAssertEqual(due.last?.key, NudgeRules.key(chapter: 2, lastEntry: 14, text: "The gate opens.", phase: .yourTurn))
    }

    func testEachTurnIsToldOnce() {
        let statuses = ["sam": TableActivityStatus(phase: .yourTurn)]
        let told = ["sam": NudgeRules.key(chapter: 2, lastEntry: 14, text: "The gate opens.", phase: .yourTurn)]
        XCTAssertEqual(NudgeRules.due(statuses: statuses, chapter: 2, lastEntry: 14, text: "The gate opens.", anyoneCanAct: false, sent: told, host: "h"), [])
        // The story moved on: a new entry or chapter is a new turn.
        XCTAssertEqual(NudgeRules.due(statuses: statuses, chapter: 2, lastEntry: 15, text: "The gate opens.", anyoneCanAct: false, sent: told, host: "h").count, 1)
        XCTAssertEqual(NudgeRules.due(statuses: statuses, chapter: 3, lastEntry: nil, text: "", anyoneCanAct: false, sent: told, host: "h").count, 1)
        // A turn undone and told again under the same entry number is told again.
        XCTAssertEqual(NudgeRules.due(statuses: statuses, chapter: 2, lastEntry: 14, text: "The gate stays shut.", anyoneCanAct: false, sent: told, host: "h").count, 1)
    }

    func testWhenAnyoneCanActEveryoneHearsTheStoryMovedOn() {
        let statuses: [String: TableActivityStatus] = [
            "sam": TableActivityStatus(phase: .waiting, waitingOn: ["Kit"]),
            "kit": TableActivityStatus(phase: .yourTurn),
        ]
        let due = NudgeRules.due(statuses: statuses, chapter: 1, lastEntry: 3, text: "x", anyoneCanAct: true, sent: [:], host: "h")
        XCTAssertEqual(due.map(\.body), ["Your turn", "The story moved on"])
        let busy = ["sam": TableActivityStatus(phase: .dmTelling)]
        XCTAssertEqual(NudgeRules.due(statuses: busy, chapter: 1, lastEntry: 3, text: "x", anyoneCanAct: true, sent: [:], host: "h"), [])
    }

    func testFingerprintIsStable() {
        XCTAssertEqual(NudgeRules.fingerprint("abc"), NudgeRules.fingerprint("abc"))
        XCTAssertNotEqual(NudgeRules.fingerprint("abc"), NudgeRules.fingerprint("abd"))
        XCTAssertEqual(NudgeRules.fingerprint(""), String(UInt32(2_166_136_261), radix: 36))
    }

    func testAnUndoAskComesFirstAndOnce() {
        let undo = UUID()
        let due = [NudgeRules.Nudge(phone: "sam", key: "t", body: "Your turn"), NudgeRules.Nudge(phone: "ana", key: "t", body: "Your turn")]
        let out = NudgeRules.withUndoAsks(due, asked: ["sam"], undo: undo, sent: [:])
        XCTAssertEqual(out.map(\.phone), ["sam", "ana"])
        XCTAssertEqual(out.first?.body, "The host wants to undo your turn")
        XCTAssertEqual(NudgeRules.withUndoAsks([], asked: ["sam"], undo: undo, sent: ["sam": "undo:\(undo.uuidString)"]), [])
    }

    func testOneRecordPerPlayerPerTable() {
        XCTAssertEqual(NudgeRules.recordName(story: "S", phone: "P"), "nudge-S-P")
    }

    func testPrivateNudgeTellsOnceAboutTheNewestUnread() {
        let old = UUID(), new = UUID(), seen = UUID()
        let now = Date()
        let inbox = [(id: old, created: now.addingTimeInterval(-60), answer: false, read: false),
                     (id: seen, created: now.addingTimeInterval(30), answer: false, read: true),
                     (id: new, created: now, answer: true, read: false)]
        let u = NudgeRules.unread(phone: "ana", inbox: inbox)
        XCTAssertEqual(u, NudgeRules.Unread(phone: "ana", newest: new, answer: true))
        XCTAssertNil(NudgeRules.unread(phone: "ana", inbox: [(id: seen, created: now, answer: false, read: true)]))

        let due = NudgeRules.privateDue([u!], sent: [:], host: "host")
        XCTAssertEqual(due.map(\.body), ["The DM answered your question"])
        XCTAssertEqual(NudgeRules.privateDue([u!], sent: ["ana": due[0].key], host: "host"), [])
        let message = NudgeRules.Unread(phone: "ben", newest: old, answer: false)
        XCTAssertEqual(NudgeRules.privateDue([message], sent: [:], host: "host").first?.body, "A private message for you")
        XCTAssertEqual(NudgeRules.privateDue([NudgeRules.Unread(phone: "host", newest: old, answer: false)], sent: [:], host: "host"), [])
    }

    func testPrivateNudgesHaveTheirOwnRecordAndNoStoryText() {
        XCTAssertNotEqual(NudgeRules.privateRecordName(story: "s", phone: "p"), NudgeRules.recordName(story: "s", phone: "p"))
        let due = NudgeRules.privateDue([NudgeRules.Unread(phone: "ana", newest: UUID(), answer: false)], sent: [:], host: "h")
        XCTAssertFalse(due[0].body.contains("ana"))
    }
}
