import Foundation
import XCTest
// Float sin() comes from the C library, which Android only shows through its own module.
#if canImport(Android)
import Android
#endif
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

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
        let count = Int(seconds * Double(rate))
        return (0..<count).map { (i: Int) -> Float in
            let angle: Float = Float(i) * 0.05
            return amplitude * sin(angle)
        }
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

    func testDefaultStartIsSmart() {
        UserDefaults.standard.removeObject(forKey: NarrationStart.key)
        XCTAssertEqual(NarrationStart.saved, .smart)
    }

    // Scripted speeds: three 5-second lines.
    private func lines(synth: [Double]) -> [NarrationPacing.Line] { synth.map { .init(duration: 5, synth: $0) } }

    func testFastVoicesStartAtOnce() {
        // Already made, or made much faster than they play: start now.
        XCTAssertEqual(NarrationPacing.startDelay(lines(synth: [0, 0, 0])), 0)
        XCTAssertEqual(NarrationPacing.startDelay([.init(duration: 5, synth: 0)] + lines(synth: [1, 1])), 0)
    }

    func testSlowVoicesWaitJustEnough() {
        // Each line takes 7.5 s to make and 5 s to play: the last line decides.
        // Line i is ready at 7.5*(i+1) (x1.15) and plays at start + 5*i, so start = max(8.625, 12.25, 15.875).
        XCTAssertEqual(NarrationPacing.startDelay(lines(synth: [7.5, 7.5, 7.5])), 15.875, accuracy: 0.001)
        // A slow line late in the turn pushes the start back only as far as it needs.
        XCTAssertEqual(NarrationPacing.startDelay(lines(synth: [1, 1, 20])), 22 * 1.15 - 10, accuracy: 0.001)
        // No margin: exactly in time.
        XCTAssertEqual(NarrationPacing.startDelay(lines(synth: [5, 5, 5]), margin: 1), 5, accuracy: 0.001)
    }

    func testPaceLearnsAndSlowsDown() {
        var p = VoicePace.seed("kokoro")
        XCTAssertEqual(p.realTime, 0.3)
        p = p.updated(synthSeconds: 10, audioSeconds: 5, characters: 70)     // this phone: 2x real time
        XCTAssertEqual(p.realTime, 0.3 * 0.7 + 2 * 0.3, accuracy: 0.0001)
        XCTAssertEqual(p.updated(synthSeconds: 1, audioSeconds: 0.1, characters: 2), p)   // too short to tell
        XCTAssertGreaterThan(p.slower().realTime, p.realTime)
        XCTAssertEqual(VoicePace.seed("apple").realTime, 0)
        XCTAssertEqual(VoicePace.seed("qwen3").realTime, 1.5)
    }
}
