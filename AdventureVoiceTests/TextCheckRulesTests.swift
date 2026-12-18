import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Sheets and plates with writing in them are painted again, twice at most.
final class TextCheckRulesTests: XCTestCase {
    func testWhatCountsAsWriting() {
        XCTAssertTrue(TextCheckRules.hasWriting([(text: "INN", confidence: 0.9)]))
        XCTAssertFalse(TextCheckRules.hasWriting([(text: "INN", confidence: 0.3)]))      // a weak guess at a texture
        XCTAssertFalse(TextCheckRules.hasWriting([(text: "I-|", confidence: 0.95)]))     // too few letters
        XCTAssertFalse(TextCheckRules.hasWriting([]))
    }

    func testRepaintTwiceThenKeepASheetOrDropAPlate() {
        XCTAssertEqual(TextCheckRules.outcome(writing: false, done: 0, plate: true), .keep)
        XCTAssertEqual(TextCheckRules.outcome(writing: true, done: 0, plate: false), .repaint)
        XCTAssertEqual(TextCheckRules.outcome(writing: true, done: 1, plate: true), .repaint)
        XCTAssertEqual(TextCheckRules.outcome(writing: true, done: 2, plate: true), .drop)
        XCTAssertEqual(TextCheckRules.outcome(writing: true, done: 2, plate: false), .keep)
    }

    func testAUniverseWithPlatesIsFormatTwo() {
        let looks = Data("{}".utf8)
        XCTAssertEqual(UniversePackage.format(for: [UniversePackage.guidePath: looks]), 1)
        XCTAssertEqual(UniversePackage.format(for: [UniversePackage.guidePath: looks, UniversePackage.artFolder + "sheet-1.png": looks]), 1)
        XCTAssertEqual(UniversePackage.format(for: [UniversePackage.guidePath: looks, UniversePackage.artFolder + "plate-pl-1.png": looks]), 2)
        XCTAssertEqual(UniversePackage.format(for: [UniversePackage.timelinePath: looks]), 2)
    }

    func testExportKeepsOnlyCurrentPlates() {
        var e = VisualEntry(key: "vorn", kind: KindRules.kind, name: "Vorn", look: "grey hide")
        e.plates = [Plate(id: "pl-1", role: .turnaround, file: "plate-pl-1.png", lookHash: PlateRules.lookHash("grey hide"), engine: PlateRules.pcEngine, kept: Date()),
                    Plate(id: "pl-2", role: .lineup, file: "plate-pl-2.png", lookHash: PlateRules.lookHash("old look"), engine: PlateRules.pcEngine, kept: Date())]
        let g = VisualGuide(style: "", entries: [e])
        let on = UniverseLibrary.exportGuide(g, players: [], readyMade: [], pictures: [.kinds])
        XCTAssertEqual(on.guide.entries.first?.plates?.map(\.id), ["pl-1"])
        XCTAssertTrue(on.files.contains("plate-pl-1.png"))
        XCTAssertFalse(on.files.contains("plate-pl-2.png"))
        let off = UniverseLibrary.exportGuide(g, players: [], readyMade: [], pictures: [])
        XCTAssertNil(off.guide.entries.first?.plates)
        XCTAssertTrue(off.files.isEmpty)
        // A sealed entry goes as words only.
        let sealed = UniverseLibrary.exportGuide(g, players: [], readyMade: [], pictures: [.kinds],
                                                 sealed: [WorldEntry(id: "vorn", kind: .creature, name: "Vorn")])
        XCTAssertNil(sealed.guide.entries.first?.plates)
        XCTAssertFalse(sealed.files.contains("plate-pl-1.png"))
        // A file that names a picture it doesn't hold loses that plate.
        XCTAssertNil(UniverseLibrary.safePictures(e, art: []).plates)
        XCTAssertEqual(UniverseLibrary.safePictures(e, art: ["plate-pl-2.png"]).plates?.map(\.id), ["pl-2"])
    }
}
