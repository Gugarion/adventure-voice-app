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

    func testColourItemsWithoutThePaletteWordAreDropped() {
        XCTAssertEqual(ArtStyleRules.forPainting("Retro airbrushed cover art, chrome machines, deep blues, muted golds, starlight violets, dramatic rim lighting, eerie and epic."),
                       "Retro airbrushed illustration, chrome machines, dramatic rim lighting, eerie and epic.")
        XCTAssertEqual(ArtStyleRules.forPainting("Gouache, warm amber tones. Soft light."), "Gouache. Soft light.")
        XCTAssertEqual(ArtStyleRules.forPainting("Oil painting in crimson and gold, stormy light"), "Oil painting, stormy light")
        XCTAssertEqual(ArtStyleRules.forPainting("Deep blues, muted golds. Ink drawing."), "Ink drawing.", "a sentence of only colours goes")
        let kept = ["Black-and-white ink drawing, heavy shadows.", "Epic cinematic concept art, dramatic volumetric light, golden hour",
                    "Painterly fantasy art, warm palette, soft light", "Monochrome woodcut, bold lines"]
        for style in kept { XCTAssertEqual(ArtStyleRules.forPainting(style), style) }
    }

    func testCoversBecomeIllustrations() {
        XCTAssertEqual(ArtStyleRules.forPainting("Retro airbrushed paperback cover art, chrome machines."), "Retro airbrushed illustration, chrome machines.")
        XCTAssertEqual(ArtStyleRules.forPainting("Pulp magazine cover, bold inks"), "Pulp illustration, bold inks")
        XCTAssertEqual(ArtStyleRules.forPainting("Vintage travel poster style, flat shapes"), "Vintage illustration style, flat shapes")
    }

    func testSheetsLeaveOutLightAndAir() {
        XCTAssertEqual(ArtStyleRules.forSheets("Retro airbrushed cover art, chrome machines, dramatic rim lighting, soft airbrushed haze, eerie and epic."),
                       "Retro airbrushed illustration, eerie and epic.")
        XCTAssertEqual(ArtStyleRules.forSheets("Moody oil painting, candlelit, heavy shadows"), "Moody oil painting")
        XCTAssertEqual(ArtStyleRules.forSheets("Volumetric light, glowing mist."), "Painted illustration", "never an empty style")
        XCTAssertEqual(ArtStyleRules.forSheets("1980s airbrushed sci-fi illustration, retro-futurist machinery with chunky panels and cabling, eerie and epic. In the style of an old master."),
                       "1980s airbrushed sci-fi illustration, eerie and epic. In the style of an old master.", "machinery went onto people's backs")
        XCTAssertEqual(ArtStyleRules.forSheets("Ink and watercolour, crumbling castles, bold lines"), "Ink and watercolour, bold lines")
        let scene = "Retro airbrushed art, dramatic rim lighting, soft airbrushed haze."
        XCTAssertEqual(ArtStyleRules.forPainting(scene), scene, "scenes keep their light")
        let world = "Retro airbrushed art, chunky machinery and cabling."
        XCTAssertEqual(ArtStyleRules.forPainting(world), world, "scenes keep their machinery")
    }

    func testTheStyleTipSpotsColours() {
        XCTAssertTrue(ArtStyleRules.namesColours("oil painting, palette of rust, ivory and teal"))
        XCTAssertTrue(ArtStyleRules.namesColours("oil painting in crimson and gold"))
        XCTAssertTrue(ArtStyleRules.namesColours("cover art, deep blues, muted golds"), "plural colours count")
        XCTAssertFalse(ArtStyleRules.namesColours("Painterly fantasy art, warm palette, soft light"))
        XCTAssertFalse(ArtStyleRules.namesColours("Epic cinematic concept art, dramatic volumetric light, golden hour"), "one colour word is a light")
        let tips = DescriptionCheck.quick("Oil painting, sun-bleached palette of rust, ivory and teal, dramatic light", field: .style)
        XCTAssertTrue(tips.contains { $0.problem.contains("painted into everyone's clothes") }, "\(tips.map(\.problem))")
    }
}
