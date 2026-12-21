import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What phones say to each other is plain data in the shared rules, so a phone of any kind reads it the same.
final class TableWireTests: XCTestCase {
    func testAMessageSurvivesTheTrip() throws {
        let player = UUID()
        let data = try XCTUnwrap(TableWire.encode(.claim(player)))
        guard case .claim(let back)? = TableWire.decode(data) else { return XCTFail("not read back as a claim") }
        XCTAssertEqual(back, player)
    }

    func testOnlyAHostThatOpensSealedMovesGetsThem() {
        XCTAssertTrue(TableWire.hostOpensMoves(TableWire.version))
        XCTAssertTrue(TableWire.hostOpensMoves(14))
        XCTAssertFalse(TableWire.hostOpensMoves(13))
        XCTAssertFalse(TableWire.hostOpensMoves(nil))
    }

    func testNonsenseIsRefusedNotMisread() {
        XCTAssertNil(TableWire.decode(Data("{\"no-such-message\":{}}".utf8)))
        XCTAssertNil(TableWire.decode(Data()))
    }

    func testVoiceDataKeepsItsShape() throws {
        let voice = VoiceProfile(engine: .kokoro, voice: "af_heart", speed: 1.1, pitch: 0.9, style: "")
        let set = TableVoiceSet(locked: true, narrator: voice, characters: ["mara": voice], names: ["mara": "Mara"], clips: [])
        XCTAssertEqual(try JSONDecoder().decode(TableVoiceSet.self, from: JSONEncoder().encode(set)), set)
    }
}
