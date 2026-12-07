import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Colours listed in the art style were painted into the clothes; the painters get the mood without the list.
final class ArtStyleRulesTests: XCTestCase {
    func testAColourListBecomesAMood() {
        XCTAssertEqual(ArtStyleRules.forPainting("Concept art, oil painting, sun-bleached palette of rust, ivory and teal, dramatic light, gritty fantasy."),
                       "Concept art, oil painting, sun-bleached mood, dramatic light, gritty fantasy.")
        XCTAssertEqual(ArtStyleRules.forPainting("Ink and wash, a colour palette of teal and amber. Moody."), "Ink and wash, a mood. Moody.")
        XCTAssertEqual(ArtStyleRules.forPainting("Watercolour, soft palette of rose, gentle light"), "Watercolour, soft mood, gentle light")
        let plain = "Painterly fantasy art, warm palette, soft light"
        XCTAssertEqual(ArtStyleRules.forPainting(plain), plain, "a palette without colours stays")
    }

    func testTheStyleTipSpotsColours() {
        XCTAssertTrue(ArtStyleRules.namesColours("oil painting, palette of rust, ivory and teal"))
        XCTAssertTrue(ArtStyleRules.namesColours("oil painting in crimson and gold"))
        XCTAssertFalse(ArtStyleRules.namesColours("Painterly fantasy art, warm palette, soft light"))
        XCTAssertFalse(ArtStyleRules.namesColours("Epic cinematic concept art, dramatic volumetric light, golden hour"), "one colour word is a light")
        let tips = DescriptionCheck.quick("Oil painting, sun-bleached palette of rust, ivory and teal, dramatic light", field: .style)
        XCTAssertTrue(tips.contains { $0.problem.contains("painted into everyone's clothes") }, "\(tips.map(\.problem))")
    }
}
