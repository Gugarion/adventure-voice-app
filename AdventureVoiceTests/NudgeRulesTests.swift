import XCTest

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
}
