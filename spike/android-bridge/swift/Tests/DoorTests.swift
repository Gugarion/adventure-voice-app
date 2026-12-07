import Foundation
import XCTest
@testable import AdventureBridge

/// The same steps the Android screen takes, run straight against the door.
final class DoorTests: XCTestCase {
    func json(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    func testAVoteFromStartToWinner() {
        let door = Door()
        let turn = "The hatch groans.\n\nA) Run for the lift\n**B)** Hide in the crates.\n- C) Fight"
        var s = json(door.send(#"{"type":"start","text":"\#(turn.replacingOccurrences(of: "\n", with: "\\n"))"}"#))
        let options = s["options"] as? [[String: Any]] ?? []
        XCTAssertEqual(options.map { $0["text"] as? String }, ["Run for the lift", "Hide in the crates.", "Fight"])
        XCTAssertEqual(s["waiting"] as? [String], ["Kit", "Sam", "Ana"])
        _ = door.send(#"{"type":"vote","voter":0,"letter":"A"}"#)
        _ = door.send(#"{"type":"vote","voter":1,"letter":"B"}"#)
        s = json(door.send(#"{"type":"vote","voter":2,"letter":"B"}"#))
        XCTAssertEqual(s["complete"] as? Bool, true)
        XCTAssertEqual(s["winner"] as? String, "B")
    }
}
