import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The pitch check on a designed voice, with made-up sounds.
final class VoicePitchTests: XCTestCase {
    /// A buzz with overtones, like a voice, in bursts with pauses between.
    private func voice(_ hz: Double, seconds: Double = 2, rate: Int = 24000) -> [Float] {
        (0..<Int(seconds * Double(rate))).map { i in
            let t = Double(i) / Double(rate)
            if t.truncatingRemainder(dividingBy: 0.5) > 0.4 { return 0 }
            return Float((1...6).reduce(0.0) { $0 + sin(2 * .pi * hz * Double($1) * t) / Double($1) } * 0.2)
        }
    }

    func testFindsThePitch() throws {
        for hz in [90.0, 120, 165, 210, 290] {
            XCTAssertEqual(try XCTUnwrap(VoicePitch.median(voice(hz), sampleRate: 24000)), hz, accuracy: hz * 0.05)
        }
        XCTAssertEqual(try XCTUnwrap(VoicePitch.median(voice(200, rate: 16000), sampleRate: 16000)), 200, accuracy: 10)
    }

    func testNothingToHear() {
        XCTAssertNil(VoicePitch.median([], sampleRate: 24000))
        XCTAssertNil(VoicePitch.median([Float](repeating: 0, count: 48000), sampleRate: 24000))
        XCTAssertNil(VoicePitch.median(voice(200, seconds: 0.05), sampleRate: 24000))
        var state: UInt32 = 7
        let noise = (0..<48000).map { _ -> Float in state = state &* 1_664_525 &+ 1_013_904_223; return Float(state >> 16) / 32768 - 1 }
        XCTAssertNil(VoicePitch.median(noise, sampleRate: 24000), "a hiss has no pitch")
    }

    func testOnlyAClearMissFails() {
        let woman = AdultLooks.facts(look: "A woman of thirty."), man = AdultLooks.facts(look: "A man of thirty.")
        XCTAssertFalse(VoicePitch.fits(105, woman))
        XCTAssertTrue(VoicePitch.fits(145, woman))
        XCTAssertFalse(VoicePitch.fits(230, man))
        XCTAssertTrue(VoicePitch.fits(170, man))
        XCTAssertTrue(VoicePitch.fits(260, AdultLooks.facts(look: "A boy of nine.")))
        XCTAssertTrue(VoicePitch.fits(260, AdultLooks.facts(look: "A tall figure in grey.")))
        XCTAssertTrue(VoicePitch.fits(nil, man), "too little to tell")
        XCTAssertFalse(VoicePitch.fits(228, AdultLooks.facts(look: "A dwarf man of ninety, stocky build.")), "size is no excuse")
        XCTAssertTrue(VoicePitch.fits(115, woman, asked: "A woman of about 30. Her voice: deep and slow"))
        XCTAssertFalse(VoicePitch.fits(90, woman, asked: "A woman of about 30. Her voice: deep and slow"))
        XCTAssertTrue(VoicePitch.fits(240, man, asked: "A man of about 30. His voice: high-pitched, quick"))
        XCTAssertFalse(VoicePitch.fits(240, man, asked: "A man of about 30. His voice: highly trained, quick"))
    }

    // MARK: What the designer is told

    func testDescriptionInAFixedOrder() {
        XCTAssertEqual(VoiceCasting.designText(voice: "low and gravelly, weary", look: "A woman of forty, broad build, grey coat."),
                       "A woman of about 40, broad build. Her voice: low and gravelly, weary")
        XCTAssertEqual(VoiceCasting.designText(voice: "", look: "A boy of nine. Red hair."), "A boy of about 9.")
        XCTAssertEqual(VoiceCasting.designText(voice: "calm", look: "A tall figure in grey."), "The voice: calm")
        XCTAssertEqual(VoiceCasting.designText(voice: "male, 50s, dry", look: "Lean build."), "A man, lean build. His voice: male, 50s, dry")
    }

    func testTheElderlyAreAskedForAsTheySound() {
        func asked(_ voice: String, _ look: String) -> String { VoiceCasting.designText(voice: voice, look: look) ?? "" }
        let old = asked("kind and warm", "A woman of eighty-two in a shawl.")
        XCTAssertTrue(old.hasPrefix("A very old, frail grandmother of ninety. Her voice: weak, thin and creaky"), old)
        XCTAssertTrue(old.hasSuffix("with pauses. kind and warm"), old)
        XCTAssertTrue(asked("", "An elderly man with a cane.").hasPrefix("A very old, frail grandfather"))
        XCTAssertEqual(asked("booming, strong", "A man of eighty."), "A man of about 80. His voice: booming, strong")
        XCTAssertTrue(asked("dry", "An old woman with a stoop.").hasPrefix("A very old, frail grandmother"))
        XCTAssertEqual(asked("dry", "A man of 30 wearing his elderly father's coat."), "A man of about 30. His voice: dry")
        XCTAssertEqual(asked("dry", "A muscular man of eighty."), "A man of about 80. His voice: dry")
        XCTAssertEqual(asked("dry", "An old elf woman."), "A woman. Her voice: dry")
        XCTAssertEqual(asked("dry", "A woman of seventy."), "A woman of about 70. Her voice: dry")
    }

    func testAnAgeNoHumanReachesIsLeftOut() {
        XCTAssertEqual(VoiceCasting.designText(voice: "clear", look: "An elf woman of 130."), "A woman. Her voice: clear")
        XCTAssertEqual(VoiceCasting.designText(voice: "clear", look: "An elf woman of ninety."), "A woman. Her voice: clear")
        XCTAssertEqual(VoiceCasting.designText(voice: "gruff", look: "A dwarf man of fifty."), "A man of about 50. His voice: gruff")
    }

    func testWaitsUntilSomethingIsKnown() {
        XCTAssertNil(VoiceCasting.designText(voice: " ", look: "A grey coat."))
        XCTAssertNil(VoiceCasting.designText(voice: "", look: ""))
    }

    // MARK: The mark

    func testOldVoicesOpenWithoutTheMark() throws {
        let old = try JSONDecoder().decode(VoiceProfile.self, from: Data(#"{"engine":"custom","voice":"A","speed":1,"pitch":1,"style":""}"#.utf8))
        XCTAssertFalse(old.isWaiting, "a missing clip alone never asks for a new voice")
        var new = old
        new.design = true
        XCTAssertTrue(try JSONDecoder().decode(VoiceProfile.self, from: JSONEncoder().encode(new)).isWaiting)
    }
}
