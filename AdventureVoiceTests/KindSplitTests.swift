import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A detail of a people is shared or it varies, never both: what counts as both, and taking it out.
final class KindSplitTests: XCTestCase {
    private func found(_ look: String, must: [String] = [], _ varies: [String: String]) -> [KindSplit.Overlap] {
        KindSplit.overlaps(look: look, card: KindCard(mustShow: must, varies: varies))
    }

    func testBundledPeoplesHaveOneOverlap() throws {
        let kinds = Myrrhavel.guide().entries.filter { $0.kind == KindRules.kind }
        XCTAssertEqual(kinds.count, 8)
        var all: [String] = []
        for k in kinds {
            let look = try XCTUnwrap(k.traits.first { $0.key == "look" }?.text)
            for o in KindSplit.overlaps(look: look, card: try XCTUnwrap(k.card)) {
                all.append("\(k.key): \(o.trait) \(o.phrase)")
                XCTAssertTrue(o.isCovered)
                guard case .mustShow(let n) = o.place else { return XCTFail("in the look") }
                XCTAssertNil(KindSplit.without(o.words, trait: o.trait, in: k.card!.mustShow[n]), "skin alone says nothing")
            }
        }
        XCTAssertEqual(all, ["orcs: skin grey-green to olive skin"])
    }

    func testHavingAPartIsSharedWhileItsShapeVaries() {
        XCTAssertEqual(found("Broad people. Has horns", must: ["has horns"], ["horn shape": "curled or straight"]), [])
        XCTAssertEqual(found("lizard folk with frilled crests", ["scales": "moss green or rust", "crest": "striped or plain"]), [])
        XCTAssertEqual(found("elves with glowing eyes", must: ["faintly glowing eyes"], ["eyes": "green or violet"]), [])
    }

    func testDoubtIsNoOverlap() {
        XCTAssertEqual(found("tall people in a black fur collar", ["fur": "black or white"]), [], "a collar isn't their fur")
        XCTAssertEqual(found("folk with a long slender tail", ["build": "slender to heavy"]), [], "a tail's build isn't theirs")
        XCTAssertEqual(found("people of every build", must: ["skin of any colour"], ["build": "lean or heavy", "skin": "pale or dark"]), [])
        XCTAssertEqual(found("people with no black hair", ["hair": "red"]), [])
        XCTAssertEqual(found("people with black and white fur", ["fur": "black, white"]), [])
        XCTAssertEqual(found("people with silver hair and eyes", ["hair": "silver or black"]), [])
        XCTAssertEqual(found("people with silver-tipped ears, black-tipped hair", ["hair": "black or red"]), [])
        XCTAssertEqual(found("people with silver hair", ["marks": "tattoos", "colouring": "pale", "": "black"]), [])
    }

    func testFindsTheSameAspectOfTheSamePart() throws {
        let horns = found("folk with long curled horns", ["horn shape": "curled, straight or branching"])
        XCTAssertEqual(horns.map(\.words), [["curled"]])
        XCTAssertEqual(horns.map(\.phrase), ["long curled horns"])
        XCTAssertEqual(horns.map(\.isCovered), [true])
        XCTAssertEqual(horns.first?.place, .look)

        XCTAssertEqual(found("Tall people with silver hair", ["hair": "black, red or silver"]).map(\.isCovered), [true])
        XCTAssertEqual(found("Tall people with silver hair", ["hair": "black or red"]).map(\.isCovered), [false], "the two contradict")
        XCTAssertEqual(found("Tall people with long hair", ["hair": "black, any length"]).map(\.isCovered), [true])
        XCTAssertEqual(found("folk with a striped tail from the waist down", ["tail": "striped or plain"]).map(\.words), [["striped"]])

        let build = found("tall slender people with tails", must: ["horns", "tall and slender"], ["build": "slender to heavy"])
        XCTAssertEqual(build.map(\.place), [.look, .mustShow(1)])
        XCTAssertEqual(build.map(\.words), [["slender"], ["slender"]])
    }

    func testTakingWordsOutKeepsTheRest() {
        XCTAssertEqual(KindSplit.without(["curled"], trait: "horn shape", in: "folk with long curled horns"), "folk with long horns")
        XCTAssertEqual(KindSplit.without(["silver"], trait: "hair", in: "Tall people with silver hair"), "Tall people")
        XCTAssertEqual(KindSplit.without(["silver"], trait: "hair", in: "Tall people with silver hair, tails. Grey eyes"),
                       "Tall people with tails. Grey eyes")
        XCTAssertEqual(KindSplit.without(["silver"], trait: "hair", in: "Tall people. Silver hair. Tails"), "Tall people. Tails")
        XCTAssertEqual(KindSplit.without(["silver"], trait: "hair", in: "Silver hair down the back"), "Hair down the back")
        XCTAssertEqual(KindSplit.without(["slender"], trait: "build", in: "tall and slender"), "tall")
        XCTAssertEqual(KindSplit.without(["slender"], trait: "build", in: "Slender people with tails"), "People with tails")
        XCTAssertNil(KindSplit.without(["grey-green", "to", "olive"], trait: "skin", in: "grey-green to olive skin"))
        XCTAssertEqual(KindSplit.without(["fish"], trait: "tail", in: "fish tail"), "fish tail", "fish isn't a describing word")
        XCTAssertEqual(KindSplit.without(["red"], trait: "hair", in: "silver hair"), "silver hair")
    }

    func testNothingIsFoundAgainOnceItIsOut() throws {
        let varies = ["horns": "long or short, curled or straight", "hair": "silver or black", "build": "slender to heavy"]
        var look = "Tall slender people with long curled horns, silver hair and tails"
        var rounds = 0
        while let o = found(look, varies).first {
            look = try XCTUnwrap(KindSplit.without(o.words, trait: o.trait, in: look))
            rounds += 1
            if rounds > 9 { return XCTFail("never ends: \(look)") }
        }
        // "silver hair and tails" could be about both, so it stays.
        XCTAssertEqual(look, "Tall people with horns, silver hair and tails")
    }

    func testTheQuestionIsPlain() throws {
        func ask(_ look: String, _ varies: [String: String]) throws -> String {
            KindSplit.question(kindName: "Sillari", try XCTUnwrap(found(look, varies).first))
        }
        XCTAssertEqual(try ask("people with silver hair", ["hair": "black"]),
                       "Do all Sillari have silver hair, or does it differ from one to the next?")
        XCTAssertEqual(try ask("people with a striped tail", ["tail": "plain or banded"]),
                       "Do all Sillari have a striped tail, or does it differ from one to the next?")
        XCTAssertEqual(try ask("slender people", ["build": "heavy"]), "Are all Sillari slender, or does it differ from one to the next?")
    }
}
