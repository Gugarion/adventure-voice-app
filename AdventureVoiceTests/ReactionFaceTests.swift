import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class ReactionFaceTests: XCTestCase {
    func testExpressions() {
        XCTAssertEqual(Set(FaceExpression.allCases.map(\.emoji)).count, 18, "every face has its own emoji")
        XCTAssertTrue(FaceExpression.allCases.allSatisfy { $0.emoji.count == 1 }, "a reaction is one character")
        XCTAssertEqual(FaceExpression.from(emoji: "😂"), .tearsOfJoy)
        XCTAssertEqual(FaceExpression.from(emoji: "🤡"), .clown)
        XCTAssertNil(FaceExpression.from(emoji: "🔥"))
        XCTAssertEqual(PartyChoice.quickReactions.count, 18)
        XCTAssertEqual(ReactionFaceRules.menuTitle("🙄"), "🙄 Rolling eyes")
    }

    func testWhoseRecipe() {
        var own = FaceRecipe(), fromDM = FaceRecipe()
        own.hair = "mohawk"
        fromDM.hair = "braid"
        let look = "A broad orc with green skin and a black topknot."
        XCTAssertNil(ReactionFaceRules.recipe(own: own, character: fromDM, look: look, table: false), "no faces in a story played alone")
        XCTAssertEqual(ReactionFaceRules.recipe(own: own, character: fromDM, look: look, table: true)?.hair, "mohawk", "the player's own wins")
        XCTAssertEqual(ReactionFaceRules.recipe(own: nil, character: fromDM, look: look, table: true)?.hair, "braid", "then the DM's")
        XCTAssertEqual(ReactionFaceRules.recipe(own: nil, character: nil, look: look, table: true)?.hair, "topknot", "then the written look")
        XCTAssertEqual(ReactionFaceRules.recipe(own: nil, character: nil, look: "", table: true), FaceRecipe(), "a player with no character still has a face")
    }

    func testPaintedFacesAreCleanedUp() {
        let files = ["face-cut-1.png", "face-2.png", "sheet-1.png", "photo-a.jpg", "photo-b.jpg", "faces.json", "index.json"]
        let list = Data(#"{"player:X":{"from":"photo-a.jpg","files":{"smiling":"face-2.png"},"photo":"photo-a.jpg"},"mara":{"from":"sheet-1.png","files":{}}}"#.utf8)
        XCTAssertEqual(ReactionFaceRules.paintedLeftovers(files: files, facesJSON: list),
                       ["face-2.png", "face-cut-1.png", "faces.json", "photo-a.jpg"],
                       "the faces, their list and the photo given for them; a character's photo and sheet stay")
        XCTAssertEqual(ReactionFaceRules.paintedLeftovers(files: ["sheet-1.png", "photo-b.jpg"], facesJSON: nil), [])
    }

    func testFacesStillWaitingToBePaintedAreDropped() {
        let pending = Data(#"[{"faceOwner":"mara","face":"smiling","faceFrom":"sheet-1.png"},{"scene":"A storm at sea","turn":3}]"#.utf8)
        let kept = JSON.parse(ReactionFaceRules.withoutFaceJobs(pending))?.arrayValue
        XCTAssertEqual(kept?.count, 1)
        XCTAssertEqual(kept?.first?["scene"]?.stringValue, "A storm at sea")
        let none = Data(#"[{"scene":"A storm at sea"}]"#.utf8)
        XCTAssertEqual(ReactionFaceRules.withoutFaceJobs(none), none, "untouched when there are none")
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

    func testAFaceFromAnotherPhone() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id
        var face = FaceRecipe()
        face.hair = "wings"                 // not a part this build draws
        face.item = "crown"
        var clean = face
        clean.hair = FaceRecipe().hair
        XCTAssertEqual(TableMoveRules.action(for: .face(face), player: ana, live: true, party: party), .face(ana, clean))
        XCTAssertEqual(TableMoveRules.action(for: .face(nil), player: ana, live: false, party: party), .face(ana, nil))
        XCTAssertEqual(TableMoveRules.action(for: .face(face), player: nil, live: true, party: party), .none)
    }

    /// A player can have their reactions show themself: the face they made by hand, else one read from how
    /// they describe themself, else from their character's look when it was written from their photo.
    func testAPlayersOwnFace() {
        var made = FaceRecipe()
        made.hair = "mohawk"
        XCTAssertEqual(ReactionFaceRules.playerRecipe(made: made, about: "long red hair", photoLook: nil)?.hair, "mohawk")

        let described = ReactionFaceRules.playerRecipe(made: nil, about: "  curly black hair, glasses and a beard ", photoLook: "bald")
        XCTAssertEqual(described?.hair, "curly")
        XCTAssertEqual(described?.item, "glasses")
        XCTAssertEqual(described?.beard, "beard")

        // The character's look, written from the photo, also has the costume: none of that is the player.
        let look = "A fox-eared elf with pointed ears, curved horns, braided blond hair, freckles, a red hood and brass goggles"
        let photo = ReactionFaceRules.playerRecipe(made: nil, about: "", photoLook: look)
        XCTAssertEqual(photo?.hair, "braid")
        XCTAssertEqual(photo?.mark, "freckles")
        XCTAssertEqual(photo?.ears, "round")
        XCTAssertEqual(photo?.horns, "none")
        XCTAssertEqual(photo?.item, "none")
        XCTAssertEqual(photo?.muzzle, false)
        XCTAssertEqual(photo?.skin, FaceRecipe().skin)          // not the fox's orange

        XCTAssertNil(ReactionFaceRules.playerRecipe(made: nil, about: " \n", photoLook: nil))       // nothing to go on yet
        XCTAssertNil(ReactionFaceRules.playerRecipe(made: nil, about: "", photoLook: ""))
    }

    func testADescriptionIsKeptShortAndOnOneLine() {
        XCTAssertEqual(ReactionFaceRules.cleanAboutMe("  short hair\nglasses  "), "short hair glasses")
        XCTAssertEqual(ReactionFaceRules.cleanAboutMe(String(repeating: "a", count: 500)).count, ReactionFaceRules.maxAboutMe)
    }

    func testChoosingWhoseFaceShowsIsAMoveAnyPlayerCanMake() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .faceSource(ofPlayer: true, about: " glasses \n beard"), player: ana, live: false, party: party),
                       .faceSource(ana, true, "glasses beard"))
        XCTAssertEqual(TableMoveRules.action(for: .faceSource(ofPlayer: true, about: ""), player: nil, live: true, party: party), .none)
    }

    func testOlderSavedPlayersLoadWithTheirCharactersFace() throws {
        let p = try JSONDecoder().decode(PartyPlayer.self, from: Data(#"{"name":"Ana"}"#.utf8))
        XCTAssertFalse(p.faceOfPlayer)
        XCTAssertEqual(p.aboutMe, "")
        XCTAssertNil(p.myFace)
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
