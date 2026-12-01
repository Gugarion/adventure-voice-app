import XCTest

/// Clean lines for the voices, and spotting clips that came out wrong.
final class NarrationRulesTests: XCTestCase {
    func testCleanRemovesLeftoverMarkup() {
        XCTAssertEqual(NarrationRules.clean("The {door| creaks} *open* [slowly] # now"), "The door creaks open slowly now")
        XCTAssertEqual(NarrationRules.clean("Plain words, kept."), "Plain words, kept.")
    }

    func testTinyLinesJoinTheirNeighbour() {
        XCTAssertTrue(NarrationRules.canJoin("Run!", "The guards are coming up the stairs.", sameMood: false))
        XCTAssertFalse(NarrationRules.canJoin("The guards are coming up the stairs.", "Nobody else noticed the smoke yet.", sameMood: false))
        XCTAssertTrue(NarrationRules.canJoin("The guards are coming up the stairs.", "Nobody else noticed the smoke yet.", sameMood: true))
        XCTAssertFalse(NarrationRules.canJoin(String(repeating: "a", count: 200), String(repeating: "b", count: 120), sameMood: true))
    }

    private func tone(seconds: Double, rate: Int = 24000, amplitude: Float = 0.3) -> [Float] {
        (0..<Int(seconds * Double(rate))).map { amplitude * sin(Float($0) * 0.05) }
    }

    func testClipChecks() {
        let text = 60   // characters, about 4 seconds of speech
        let good = NarrationRules.stats(samples: tone(seconds: 4), sampleRate: 24000)
        XCTAssertTrue(NarrationRules.clipLooksRight(good, characters: text))

        let runOn = NarrationRules.stats(samples: tone(seconds: 30), sampleRate: 24000)
        XCTAssertFalse(NarrationRules.clipLooksRight(runOn, characters: text))

        let cut = NarrationRules.stats(samples: tone(seconds: 0.5), sampleRate: 24000)
        XCTAssertFalse(NarrationRules.clipLooksRight(cut, characters: text))

        let silent = NarrationRules.stats(samples: [Float](repeating: 0, count: 24000 * 4), sampleRate: 24000)
        XCTAssertFalse(NarrationRules.clipLooksRight(silent, characters: text))

        let loud = NarrationRules.stats(samples: tone(seconds: 4, amplitude: 4).map { min(max($0, -1), 1) }, sampleRate: 24000)
        XCTAssertFalse(NarrationRules.clipLooksRight(loud, characters: text))

        var broken = tone(seconds: 4)
        broken[100] = .nan
        XCTAssertFalse(NarrationRules.clipLooksRight(NarrationRules.stats(samples: broken, sampleRate: 24000), characters: text))

        // A fast voice (Kokoro at 1.5x) says the same line in less time and still passes.
        let fast = NarrationRules.stats(samples: tone(seconds: 1.6), sampleRate: 24000)
        XCTAssertTrue(NarrationRules.clipLooksRight(fast, characters: text, speed: 1.5))
    }

    func testTokenCapGrowsWithTheLine() {
        XCTAssertEqual(NarrationRules.maxCodecTokens(characters: 4), 75)
        XCTAssertEqual(NarrationRules.maxCodecTokens(characters: 300), Int((300 * 0.25 + 2) * 12.5))
    }

    func testDefaultStartIsWholeTurn() {
        UserDefaults.standard.removeObject(forKey: NarrationStart.key)
        XCTAssertEqual(NarrationStart.saved, .wholeTurn)
    }
}
