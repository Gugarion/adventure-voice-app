import XCTest

final class ReactionFaceTests: XCTestCase {
    func testExpressions() {
        XCTAssertEqual(FaceExpression.core.count, 12)
        XCTAssertEqual(FaceExpression.extras.count, 6)
        XCTAssertEqual(Set(FaceExpression.allCases.map(\.emoji)).count, 18, "every face has its own emoji")
        XCTAssertTrue(FaceExpression.allCases.allSatisfy { $0.emoji.count == 1 }, "a reaction is one character")
        XCTAssertEqual(FaceExpression.from(emoji: "😂"), .tearsOfJoy)
        XCTAssertEqual(FaceExpression.from(emoji: "🤡"), .clown)
        XCTAssertNil(FaceExpression.from(emoji: "🔥"))
        XCTAssertTrue(FaceExpression.skull.isExtra)
        XCTAssertFalse(FaceExpression.smirking.isExtra)
        XCTAssertEqual(PartyChoice.quickReactions.count, 18)
        XCTAssertEqual(ReactionFaceRules.menuTitle("🙄"), "🙄 Rolling eyes")
    }

    func testMissingFaces() {
        XCTAssertEqual(ReactionFaceRules.missing(nil, extras: false).count, 12)
        XCTAssertEqual(ReactionFaceRules.missing(nil, extras: true).count, 18)
        var set = FaceSet(from: "sheet-1.png")
        set.files[FaceExpression.smiling.rawValue] = "face-1.png"
        let missing = ReactionFaceRules.missing(set, extras: false)
        XCTAssertEqual(missing.count, 11)
        XCTAssertFalse(missing.contains(.smiling))
        XCTAssertEqual(ReactionFaceRules.reactions(extras: false).first, "😂")
    }

    func testWhoseFace() {
        let ana = UUID()
        var sets: [String: FaceSet] = [:]
        XCTAssertNil(ReactionFaceRules.face(.smirking, player: ana, characterKey: "mara", sets: sets))
        sets[ReactionFaceRules.ownKey(ana)] = FaceSet(from: "photo-1.jpg", files: ["smirking": "face-own.png", "clown": "face-own2.png"], photo: "photo-1.jpg")
        XCTAssertEqual(ReactionFaceRules.face(.smirking, player: ana, characterKey: "mara", sets: sets), "face-own.png",
                       "their own face until the character has one")
        sets["mara"] = FaceSet(from: "sheet-1.png", files: ["smirking": "face-mara.png"])
        XCTAssertEqual(ReactionFaceRules.face(.smirking, player: ana, characterKey: "mara", sets: sets), "face-mara.png")
        XCTAssertEqual(ReactionFaceRules.face(.clown, player: ana, characterKey: "mara", sets: sets), "face-own2.png")
        XCTAssertEqual(ReactionFaceRules.face(.smirking, player: ana, characterKey: "", sets: sets), "face-own.png")
    }

    func testUnusedSetsGo() {
        let ana = UUID(), bo = UUID(), gone = UUID()
        let sets: [String: FaceSet] = [
            "mara": FaceSet(from: "a"), "theo": FaceSet(from: "b"),
            ReactionFaceRules.ownKey(ana): FaceSet(from: "c"), ReactionFaceRules.ownKey(gone): FaceSet(from: "d"),
        ]
        let unused = ReactionFaceRules.unused(sets, players: [(id: ana, characterKey: "mara"), (id: bo, characterKey: "")])
        XCTAssertEqual(unused, [ReactionFaceRules.ownKey(gone), "theo"].sorted())
    }

    func testFilesAndKeys() {
        let set = FaceSet(from: "photo-1.jpg", files: ["smiling": "face-1.png"], photo: "photo-1.jpg")
        XCTAssertEqual(Set(set.allFiles), ["face-1.png", "photo-1.jpg"])
        XCTAssertTrue(ReactionFaceRules.isFaceFile("face-1.png"))
        XCTAssertFalse(ReactionFaceRules.isFaceFile("sheet-1.png"))
        let id = UUID()
        let key = ReactionFaceRules.pictureKey(player: id, .melting)
        XCTAssertTrue(ReactionFaceRules.isPictureKey(key))
        XCTAssertFalse(ReactionFaceRules.isPictureKey("lore:x"))
        XCTAssertFalse(ReactionFaceRules.isPictureKey(nil))
        XCTAssertTrue(CloudRules.syncs("Stories/abc/art/face-1234.png"), "faces sync with the story")
        XCTAssertFalse(CloudRules.syncs("Stories/abc/art/photo-1234.jpg"), "the photo they're painted from never does")
    }

    func testPrompt() {
        let sheet = ReactionFaceRules.prompt(name: "Mara", look: "red braid", style: "Oil painting", expression: .smirking, fromPhoto: false)
        XCTAssertTrue(sheet.hasPrefix("Oil painting."))
        XCTAssertTrue(sheet.contains("the character from picture 1 (red braid)"))
        XCTAssertFalse(sheet.contains("Mara"), "a name in the prompt gets painted as a label")
        XCTAssertTrue(sheet.contains(FaceExpression.smirking.look))
        let photo = ReactionFaceRules.prompt(name: "", look: "", style: "Oil painting", expression: .clown, fromPhoto: true)
        XCTAssertTrue(photo.contains("the person in picture 1"))
    }

    func testWhoReacted() {
        let ana = UUID(), bo = UUID()
        var c = PartyChoice(turn: 3, options: [ChoiceOption(id: "A", letter: "A", text: "Run")], voters: [ana, bo])
        c.apply(.react(option: "A", emoji: "😂"), by: ana)
        c.apply(.react(option: "A", emoji: "😂"), by: ana)
        c.apply(.react(option: "A", emoji: "🙄"), by: bo)
        let by = c.reactionsBy("A")
        XCTAssertEqual(by.count, 2, "each player's emoji once")
        XCTAssertEqual(by[0].player, ana.uuidString)
        XCTAssertEqual(by[0].emoji, "😂")
        XCTAssertEqual(by[1].emoji, "🙄")
    }

    func testOwnFaceFromAnotherPhone() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id, photo = Data(repeating: 1, count: 300_000)
        XCTAssertEqual(TableMoveRules.action(for: .ownFace(photo), player: ana, live: true, party: party), .ownFace(ana, photo))
        XCTAssertEqual(TableMoveRules.action(for: .ownFace(nil), player: ana, live: false, party: party), .ownFace(ana, nil))
        XCTAssertEqual(TableMoveRules.action(for: .ownFace(Data(count: 5_000_000)), player: ana, live: true, party: party), .none)
        XCTAssertEqual(TableMoveRules.action(for: .ownFace(photo), player: nil, live: true, party: party), .none)
    }
}

final class PlayerRequestTests: XCTestCase {
    func testRequestsFromAnotherPhone() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .takeBack, player: ana, live: true, party: party), .takeBack(ana))
        XCTAssertEqual(TableMoveRules.action(for: .wantPicture(7), player: ana, live: false, party: party), .wantPicture(ana, 7))
        XCTAssertEqual(TableMoveRules.action(for: .pronounce("  mah-RAH "), player: ana, live: true, party: party), .pronounce(ana, "mah-RAH"))
        XCTAssertEqual(TableMoveRules.action(for: .pronounce("   "), player: ana, live: true, party: party), .none)
        XCTAssertEqual(TableMoveRules.action(for: .takeBack, player: nil, live: true, party: party), .none)
    }

    func testSeatStatus() {
        XCTAssertEqual(TableSeatRules.status(present: true, ownTime: false), "Here")
        XCTAssertEqual(TableSeatRules.status(present: false, ownTime: false), "Away, on autopilot")
        XCTAssertEqual(TableSeatRules.status(present: true, ownTime: true), "Playing on their own time")
    }

    func testModesNamedByWhatPlayersDo() {
        XCTAssertEqual(Party.Mode.narrative.label, "Vote together")
        XCTAssertEqual(Party.Mode.spotlight.label, "One player decides")
    }

    func testRoundLengthChoices() {
        XCTAssertEqual(TableRoundRules.choices.map(TableRoundRules.label), ["4 hours", "12 hours", "1 day", "2 days", "1 week"])
        XCTAssertEqual(TableRoundRules.label(1), "1 hour")
        XCTAssertEqual(TableRoundRules.label(72), "3 days")
    }
}
