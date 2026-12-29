import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Plates: a kind's line-up or turnaround, a building style's architecture, a land's biome.
final class PlateRulesTests: XCTestCase {
    private func kind(_ key: String, name: String, look: String = "grey hide", card: KindCard? = nil) -> VisualEntry {
        var e = VisualEntry(key: key, kind: KindRules.kind, name: name, look: look)
        e.card = card
        return e
    }

    private func plate(_ role: Plate.Role, file: String, look: String) -> Plate {
        Plate(id: "pl-0000000a", role: role, file: file, lookHash: PlateRules.lookHash(look), engine: PlateRules.pcEngine, kept: Date())
    }

    func testWhichPlateTheAppPaints() {
        var card = KindCard()
        card.varies = ["tusks": "short, long"]
        let people = kind("brakka", name: "Brakka", card: card)
        let beast = kind("glimmerbeast", name: "Glimmerbeasts")
        let humans = kind("humans", name: "Humans")
        var tower = VisualEntry(key: "spire-style", kind: SharedDesignRules.kind, name: "Spire style", look: "pale stone, round towers")
        tower.form = "building"
        var sigil = tower
        sigil.form = "emblem"
        let guide = [people, beast, humans, tower]
        XCTAssertEqual(PlateRules.autoRole(for: people, guide: guide, world: nil), .lineup)        // it has varying traits
        XCTAssertEqual(PlateRules.autoRole(for: beast, guide: guide, world: nil), .turnaround)     // nothing says it's a people
        XCTAssertNil(PlateRules.autoRole(for: humans, guide: guide, world: nil))                   // painted from words like anyone
        XCTAssertEqual(PlateRules.autoRole(for: tower, guide: guide, world: nil), .architecture)
        XCTAssertNil(PlateRules.autoRole(for: sigil, guide: guide, world: nil))
        XCTAssertNil(PlateRules.autoRole(for: VisualEntry(key: "x", kind: "place", name: "X", look: "a hall"), guide: guide, world: nil))
    }

    func testACreatureByItsWorldEntryOrItsMembers() {
        let plain = kind("vorn", name: "Vorn")
        var member = VisualEntry(key: "ada", kind: "character", name: "Ada", look: "tall")
        member.species = "vorn"
        XCTAssertTrue(PlateRules.isCreature(plain, guide: [plain], world: nil))
        XCTAssertFalse(PlateRules.isCreature(plain, guide: [plain, member], world: nil))
        let asPeople = World(entries: [WorldEntry(id: "vorn", kind: .people, name: "Vorn")])
        XCTAssertFalse(PlateRules.isCreature(plain, guide: [plain], world: asPeople))
        let asCreature = World(entries: [WorldEntry(id: "vorn", kind: .creature, name: "Vorn")])
        XCTAssertTrue(PlateRules.isCreature(plain, guide: [plain, member], world: asCreature))
    }

    func testAChangedLookRetiresItsPlate() {
        var e = kind("vorn", name: "Vorn", look: "grey hide, two horns")
        e.plates = [plate(.turnaround, file: "plate-a.png", look: "grey hide, two horns  ")]
        XCTAssertNotNil(PlateRules.usable(.turnaround, of: e))       // spaces around the look don't count
        XCTAssertNil(PlateRules.usable(.lineup, of: e))
        e.reword("grey hide, three horns")
        XCTAssertNil(PlateRules.usable(.turnaround, of: e))
        XCTAssertNotNil(PlateRules.plate(.turnaround, of: e))
        XCTAssertEqual(PlateRules.lookHash("a").count, 64)
        XCTAssertEqual(kind("vorn", name: "Vorn", look: "grey hide").look, "grey hide", "plain words stay as written")
    }

    func testFilesAndSizes() {
        XCTAssertEqual(PlateRules.fileName(.lineup, id: "pl-1"), "plate-pl-1.png")
        XCTAssertEqual(PlateRules.fileName(.turnaround, id: "pl-1"), "plate-pl-1.png")
        XCTAssertEqual(PlateRules.fileName(.architecture, id: "pl-1"), "plate-pl-1.jpg")
        XCTAssertEqual(PlateRules.fileName(.biome, id: "pl-1"), "plate-pl-1.jpg")
        XCTAssertEqual([PlateRules.size(.lineup).width, PlateRules.size(.lineup).height], [1280, 832])
        XCTAssertEqual([PlateRules.size(.architecture).width, PlateRules.size(.architecture).height], [1344, 768])
        XCTAssertTrue(PlateRules.newID().hasPrefix("pl-"))
        XCTAssertEqual(PlateRules.newID().count, 11)
        XCTAssertEqual(PlateRules.group(.lineup), .kinds)
        XCTAssertEqual(PlateRules.group(.architecture), .designs)
        XCTAssertEqual(PlateRules.group(.biome), .places)
        var e = kind("vorn", name: "Vorn")
        e.plates = [plate(.lineup, file: "plate-a.png", look: "x"), plate(.biome, file: "plate-b.jpg", look: "x")]
        XCTAssertEqual(PlateRules.files([e, kind("b", name: "B")]), ["plate-a.png", "plate-b.jpg"])
    }

    func testALineupIsNeverASceneReference() {
        var e = kind("brakka", name: "Brakka")
        e.plates = [plate(.lineup, file: "plate-a.png", look: e.look), plate(.turnaround, file: "plate-b.png", look: e.look)]
        XCTAssertNil(PlateRules.sceneReference("plate-a.png", of: e))
        XCTAssertEqual(PlateRules.sceneReference("plate-b.png", of: e), "plate-b.png")
        XCTAssertEqual(PlateRules.sceneReference("sheet-1.png", of: e), "sheet-1.png")
        XCTAssertNil(PlateRules.sceneReference(nil, of: e))
    }

    func testAPlaceUsesItsBuildingStylesPlate() {
        var style = VisualEntry(key: "spire-style", kind: SharedDesignRules.kind, name: "Spire style", look: "pale stone, round towers")
        style.form = "building"
        var place = VisualEntry(key: "hall", kind: "place", name: "The hall", look: "a long hall")
        place.shares = [SharedUse(key: "spire-style")]
        XCTAssertNil(PlateRules.architecture(for: place, guide: [style, place]))
        style.plates = [plate(.architecture, file: "plate-c.jpg", look: style.look)]
        XCTAssertEqual(PlateRules.architecture(for: place, guide: [style, place])?.plate.file, "plate-c.jpg")
        style.reword("dark stone")
        XCTAssertNil(PlateRules.architecture(for: place, guide: [style, place]))
    }

    func testLineupWords() {
        var card = KindCard()
        card.mustShow = ["short tusks"]
        card.varies = ["hair": "black, grey", "horns": "curled, straight or broken"]
        let words = PlateRules.lineupPrompt(kindName: "Brakkas", look: "green skin, heavy brow.", card: card, style: "Painted illustration")
        XCTAssertEqual(words, "Painted illustration. Exactly three different members of one kind standing side by side, evenly spaced, full figure, front view: green skin, heavy brow. Every one shows: short tusks. From left to right: a brakka woman with curled horns; a brakka man with straight horns; an older brakka man with broken horns. \(PlateRules.clothes) \(PlateRules.fits) \(PlateRules.grey)")
        let plain = PlateRules.lineupPrompt(kindName: "the Saurin", look: "scaled", card: nil, style: "Painted illustration.")
        XCTAssertTrue(plain.hasPrefix("Painted illustration. Exactly three"))
        XCTAssertTrue(plain.contains("From left to right: a Saurin woman; a Saurin man; an older Saurin man. "))
        XCTAssertTrue(plain.contains(PlateRules.clothes))
        let elves = PlateRules.lineupPrompt(kindName: "Elves", look: "slender", card: nil, style: "S")
        XCTAssertTrue(elves.contains("From left to right: an elf woman; an elf man; an older elf man. "))
        var tailCard = KindCard()
        tailCard.mustShow = ["fish tail from the waist down"]
        let tailed = PlateRules.lineupPrompt(kindName: "Brinefolk", look: "sea people", card: tailCard, style: "S")
        XCTAssertTrue(tailed.contains(PlateRules.topOnly))
        XCTAssertFalse(tailed.contains(PlateRules.clothes))
    }

    func testTurnaroundNamesOnlyItsOwnParts() {
        XCTAssertEqual(PlateRules.parts(in: "a horned tortoise with a mossy shell and a short tail"), ["shell", "tail", "horns"])
        XCTAssertEqual(PlateRules.parts(in: "a sleek grey cat"), [])
        let words = PlateRules.turnaroundPrompt(look: "a mossy tortoise with a domed shell.", style: "Painted illustration")
        XCTAssertEqual(words, "Painted illustration. Full-figure reference painting of a creature: a mossy tortoise with a domed shell. The same creature shown three times side by side, identical in every view, in this order from left to right: a front view facing the viewer; a full side profile facing the right edge of the picture; a back view. Its shell shows in every view. \(PlateRules.fits) \(PlateRules.grey)")
        XCTAssertFalse(words.contains("wings"))
        XCTAssertTrue(PlateRules.turnaroundPrompt(look: "winged, horned and tailed", style: "S").contains("Its wings, tail and horns show in every view."))
    }

    func testPlaceAndLandWords() {
        XCTAssertEqual(PlateRules.architecturePrompt(card: "pale stone, round towers.", style: "Oil painting"),
                       "Oil painting. Two or three buildings standing together in an open empty setting, seen from outside, showing only how buildings are made here: pale stone, round towers. Empty, with nobody in it.")
        XCTAssertEqual(PlateRules.placeSheetPrompt(card: "pale stone, round towers", place: "a market square", style: "Oil painting"),
                       "Oil painting. Picture 1 shows only how buildings are made here: pale stone, round towers. Reference painting of a market square. \(LookRules.placeSheetLayout)")
        XCTAssertTrue(PlateRules.biomePrompt(land: "red dunes", style: "Oil painting").hasPrefix("Oil painting. Wide empty establishing view of a kind of wild land: red dunes."))
        let e = kind("vorn", name: "Vorn")
        XCTAssertNil(PlateRules.words(for: .view, entry: e, style: "Oil painting"))
        XCTAssertNil(PlateRules.words(for: .costume, entry: e, style: "Oil painting"))
        XCTAssertNotNil(PlateRules.words(for: .turnaround, entry: e, style: "Oil painting"))
    }

    func testSingularAndShapes() {
        XCTAssertEqual(PlateRules.singular("Orcs"), "orc")
        XCTAssertEqual(PlateRules.singular("Elves"), "elf")
        XCTAssertEqual(PlateRules.singular("the Saurin"), "Saurin")
        XCTAssertEqual(PlateRules.singular("Harpies"), "harpy")
        XCTAssertEqual(PlateRules.singular("Fishmen"), "fishman")
        XCTAssertEqual(PlateRules.singular("Grass"), "Grass")
        XCTAssertNil(PlateRules.shapeOptions(["hair": "black, grey, white"]))                 // colours stay out
        XCTAssertNil(PlateRules.shapeOptions(["build": "small, large"]))                      // so do sizes
        XCTAssertEqual(PlateRules.shapeOptions(["tusks": "stubby, long curved tusks, capped"]),
                       ["stubby tusks", "long curved tusks", "capped tusks"])
        XCTAssertEqual(PlateRules.shapeOptions(["crest": "plain, striped or spotted, in a brighter colour than the scales"]),
                       ["plain crest", "striped crest", "spotted crest"])                        // a note isn't an option
    }
}
