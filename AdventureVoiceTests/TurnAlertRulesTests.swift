import XCTest

/// Turn alerts: private topics, generic text, and not too many of them.
final class TurnAlertRulesTests: XCTestCase {
    func testTopicsArePrivateAndChecked() {
        let a = TurnAlertRules.newTopic(), b = TurnAlertRules.newTopic()
        XCTAssertEqual(a.count, 24)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(TurnAlertRules.isValidTopic(a))
        XCTAssertFalse(TurnAlertRules.isValidTopic("short"))
        XCTAssertFalse(TurnAlertRules.isValidTopic("has spaces in it here ok"))
        XCTAssertFalse(TurnAlertRules.isValidTopic("../../etc/passwd-aaaaaaaa"))
    }

    func testAlertsCarryNoStory() {
        for reason: TurnAlertReason in [.turn, .vote, .privateMessage, .answer, .reminder] {
            let m = TurnAlertRules.message(reason, table: "Friday crew\nThe dragon wakes")
            XCTAssertEqual(m.title, "Adventure Together")
            XCTAssertTrue(m.body.hasSuffix("Friday crew"), m.body)        // only the table's name, one line
            XCTAssertFalse(m.body.contains("dragon"))
        }
        XCTAssertEqual(TurnAlertRules.message(.turn, table: "  ").body, "Your turn at your table")
        XCTAssertEqual(TurnAlertRules.tableName(String(repeating: "x", count: 90)).count, 40)
    }

    func testAtMostOneEveryTwoMinutes() {
        let t0 = Date()
        XCTAssertTrue(TurnAlertRules.canSend(.turn, lastSent: nil, now: t0))
        XCTAssertFalse(TurnAlertRules.canSend(.vote, lastSent: t0, now: t0.addingTimeInterval(90)))
        XCTAssertTrue(TurnAlertRules.canSend(.turn, lastSent: t0, now: t0.addingTimeInterval(120)))
        XCTAssertTrue(TurnAlertRules.canSend(.reminder, lastSent: t0, now: t0.addingTimeInterval(1)))
    }

    func testOneReminderAfterHalfAnHour() {
        let t0 = Date()
        XCTAssertTrue(TurnAlertRules.reminderDue(alertedAt: t0, waitingSince: t0, now: t0.addingTimeInterval(1800)))
        XCTAssertFalse(TurnAlertRules.reminderDue(alertedAt: t0, waitingSince: t0, now: t0.addingTimeInterval(1700)))
        XCTAssertFalse(TurnAlertRules.reminderDue(alertedAt: t0, waitingSince: nil, now: t0.addingTimeInterval(1800)))   // came back
    }

    func testServerAddress() {
        let topic = TurnAlertRules.newTopic()
        XCTAssertEqual(TurnAlertRules.url(server: "https://ntfy.sh/", topic: topic)?.absoluteString, "https://ntfy.sh/" + topic)
        XCTAssertNil(TurnAlertRules.url(server: "ntfy.sh", topic: topic))
        XCTAssertNil(TurnAlertRules.url(server: "https://ntfy.sh", topic: "bad topic"))
    }

    func testTopicsFromOtherPhonesAreChecked() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id, topic = TurnAlertRules.newTopic()
        XCTAssertEqual(TableMoveRules.action(for: .alerts(topic), player: ana, live: true, party: party), .setAlerts(ana, topic))
        XCTAssertEqual(TableMoveRules.action(for: .alerts("x y"), player: ana, live: false, party: party), .setAlerts(ana, nil))
        XCTAssertEqual(TableMoveRules.action(for: .alerts(nil), player: ana, live: true, party: party).player, ana)
    }
}
