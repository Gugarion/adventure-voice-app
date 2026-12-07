import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The DM's reply arrives as a stream of lines. Putting it together is the same on every kind of device.
final class ReplyAssemblerTests: XCTestCase {
    func testLinesAreSplitHoweverTheyArrive() {
        var s = HTTPLines.Splitter()
        XCTAssertEqual(s.add(Data("event: a\r\ndata: {\"x\"".utf8)), ["event: a"])
        XCTAssertEqual(s.add(Data(":1}\n\ndata: caf".utf8)), ["data: {\"x\":1}", ""])
        let e = Array("é\n".utf8)                       // a letter cut in half between two pieces
        XCTAssertEqual(s.add(Data(e[0..<1])), [])
        XCTAssertEqual(s.add(Data(e[1...])), ["data: café"])
        XCTAssertNil(s.finish())
        XCTAssertEqual(s.add(Data("last".utf8)), [])
        XCTAssertEqual(s.finish(), "last")
    }

    func testTextAndAToolCallComeTogether() throws {
        var a = ClaudeClient.ReplyAssembler()
        var heard = ""
        let lines = [
            #"event: message_start"#,
            #"data: {"type":"message_start","message":{"model":"test-model","usage":{"input_tokens":120,"cache_read_input_tokens":30}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"The hatch "}}"#,
            #"data: {"type":"ping"}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"groans."}}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t1","name":"note","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"text\":"}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"\"hi\"}"}}"#,
            #"data: {"type":"content_block_stop","index":1}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":9}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        for line in lines { if let t = try a.take(line) { heard += t } }
        let reply = a.finish()
        XCTAssertEqual(heard, "The hatch groans.")
        XCTAssertEqual(reply.model, "test-model")
        XCTAssertEqual(reply.inputTokens, 150)
        XCTAssertEqual(reply.stopReason, "tool_use")
        XCTAssertEqual(reply.content.count, 2)
        XCTAssertEqual(reply.content[0]["text"]?.stringValue, "The hatch groans.")
        XCTAssertEqual(reply.content[1]["input"]?["text"]?.stringValue, "hi")
        XCTAssertTrue(reply.invalidToolInputs.isEmpty)
    }

    func testABrokenToolInputIsFlaggedAndAnErrorStops() throws {
        var a = ClaudeClient.ReplyAssembler()
        _ = try a.take(#"data: {"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"t9","name":"note","input":{}}}"#)
        _ = try a.take(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"text\":"}}"#)
        _ = try a.take(#"data: {"type":"content_block_stop","index":0}"#)
        XCTAssertEqual(a.finish().invalidToolInputs, ["t9"])
        XCTAssertThrowsError(try a.take(#"data: {"type":"error","error":{"message":"overloaded"}}"#))
    }
}
