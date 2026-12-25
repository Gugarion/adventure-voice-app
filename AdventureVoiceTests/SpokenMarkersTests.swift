import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class SpokenMarkersTests: XCTestCase {
    /// Reads a turn as the voices do, in pieces of `size`: whole sentences and lines are told as they come in.
    private func told(_ text: String, by size: Int) -> String {
        var buffer = "", out = "", muted = false
        func flush(all: Bool) {
            if all {
                out += buffer
                buffer = ""
            } else if let end = buffer.lastIndex(where: { ".?!\n".contains($0) }) {
                out += buffer[...end]
                buffer = String(buffer[buffer.index(after: end)...])
            }
        }
        func read() {
            while true {
                switch SpokenMarkers.next(in: buffer) {
                case .tell:
                    return flush(all: false)
                case .wait(let before, let rest):
                    buffer = before
                    flush(all: false)
                    buffer += rest
                    return
                case .goOn(let left):
                    buffer = left
                case .options(let key, let before, let rest):
                    buffer = before
                    flush(all: true)
                    buffer = "<" + key + ">" + rest
                case .yourCall(let before, let rest):
                    buffer = before
                    flush(all: true)
                    buffer = "Your call." + rest
                case .end(let before):
                    buffer = before
                    muted = true
                    return flush(all: true)
                }
            }
        }
        var left = Substring(text)
        while !left.isEmpty, !muted {
            buffer += left.prefix(size)
            left = left.dropFirst(size)
            read()
        }
        if !muted {
            if let open = buffer.range(of: "[[") { buffer = String(buffer[..<open.lowerBound]) }
            flush(all: true)
        }
        return out
    }

    /// A marker with a full stop in it is still one marker, however the turn comes in.
    func testNoPartOfAMarkerIsTold() {
        let cases = [
            ("Rain.\n[[clock: 3 min. left]]\nThunder.", "Rain.\n\nThunder."),
            ("Rain.\n[[at stake: high. Really!]]\nThunder.", "Rain.\n\nThunder."),
            ("Rain. [[ at stake: high ]] Thunder.", "Rain.  Thunder."),
            ("Rain.\n[[snap]]", "Rain.\n"),
            ("Rain.\n[[interviews]]\nWho are you?", "Rain.\n\nWho are you?"),
            ("Rain.\n[[reconcile: ana, ben]] You both jump.", "Rain.\n You both jump."),
            ("Rain.\n[[your call: mira]] Do you jump?", "Rain.\nYour call. Do you jump?"),
            ("Rain.\n[[options: mira]]\nA) Jump\nB) Wait", "Rain.\n<mira>\nA) Jump\nB) Wait"),
            ("Rain.\n[[scene: a road. Rain. | cast: kit]]\nThunder.", "Rain.\n"),
            ("Rain.\n[[shot: wide | scene: a road.]]", "Rain.\n"),
            ("You take [[the key. All of it]] and run.", "You take the key. All of it and run."),
            ("Rain.\n[[clock: 3 min. le", "Rain.\n"),
            ("Rain.\n[[ Scene 1: a road.]]\nThunder.", "Rain.\n"),
            ("Rain. [[Beware: wolves]] Thunder.", "Rain. Beware: wolves Thunder."),
            ("You take [[the key] and run.\nMore.\n[[scene: a road]]", "You take the key] and run.\nMore.\n"),
            ("Rain.\n[[clock: 3 min. left\nThunder.\n[[scene: a road]]", "Rain.\n\nThunder.\n"),
            ("Rain.\n[[clock: whenever]]\nThunder.", "Rain.\n\nThunder."),
            ("Rain.\n[[options]]\nA) Take it", "Rain.\n\nA) Take it"),
            ("Rain.\n[[options: kit\nA) Take it\n[[scene: a road]]", "Rain.\n"),
        ]
        for (text, expected) in cases {
            for size in [1, 2, 3, 5, 9, 1000] { XCTAssertEqual(told(text, by: size), expected, "\(text) in pieces of \(size)") }
        }
    }

    func testWhatStandsBeforeAnUnfinishedMarkerIsToldAtOnce() {
        XCTAssertEqual(SpokenMarkers.next(in: "Rain."), .tell)
        XCTAssertEqual(SpokenMarkers.next(in: "Rain. [["), .wait(before: "Rain. ", rest: "[["))
        XCTAssertEqual(SpokenMarkers.next(in: "Rain. [[clock: 3 min. "), .wait(before: "Rain. ", rest: "[[clock: 3 min. "))
        XCTAssertEqual(SpokenMarkers.next(in: "Take [[the key. "), .wait(before: "Take ", rest: "[[the key. "))
        XCTAssertEqual(SpokenMarkers.next(in: "Rain. [[scene: a"), .end(before: "Rain. "))
    }

    func testSpacesInsideTheStakesMarkerDontMatter() {
        XCTAssertEqual(FateCheck.stakesMarker("[[ at stake: high ]]"), .high)
        XCTAssertEqual(FateCheck.stakesMarker("[[at stake]]"), .doubt)
        XCTAssertNil(FateCheck.stakesMarker("[[a stake in the ground]]"))
        XCTAssertNil(FateCheck.stakesMarker("[[]]"))
    }
}
