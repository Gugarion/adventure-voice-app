import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A client that plays back scripted replies (or errors) instead of calling Claude.
final class ScriptedClient: ClaudeStreaming {
    enum Step { case reply(TurnReply, text: String = ""), fail(Error), cancelThenReply(TurnReply) }
    var steps: [Step]
    private(set) var requests = 0
    init(_ steps: [Step]) { self.steps = steps }

    private(set) var toolsAllowed: [Bool] = []
    func streamTurn(system: JSON, messages: [JSON], tools: JSON, toolsAllowed: Bool,
                    onText: @escaping @MainActor (String) -> Void) async throws -> TurnReply {
        requests += 1
        self.toolsAllowed.append(toolsAllowed)
        switch steps.removeFirst() {
        case .reply(let r, let text):
            if !text.isEmpty { await onText(text) }
            return r
        case .fail(let e): throw e
        case .cancelThenReply(let r):
            withUnsafeCurrentTask { $0?.cancel() }
            return r
        }
    }
}

@MainActor
final class TurnEngineTests: XCTestCase {
    private let start: [JSON] = [["role": "user", "content": "Begin Chapter 1."]]
    private func text(_ t: String) -> TurnReply { TurnReply(content: [["type": "text", "text": .string(t)]], stopReason: "end_turn") }
    private func tool(_ id: String) -> TurnReply {
        TurnReply(content: [["type": "tool_use", "id": .string(id), "name": "save_lore", "input": [:]]], stopReason: "tool_use")
    }
    private func ok(_ call: JSON, _ invalid: Set<String>, _ truncated: Bool) -> JSON {
        DMToolRules.result(id: call["id"]?.stringValue ?? "", "Saved.")
    }

    func testPlainTurn() async throws {
        var streamed = ""
        let engine = TurnEngine(client: ScriptedClient([.reply(text("The door opens."), text: "The door opens.")]))
        let out = try await engine.run(system: .null, messages: start, tools: { [] }, onText: { streamed += $0 }, runTool: ok)
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[1]["role"]?.stringValue, "assistant")
        XCTAssertEqual(streamed, "The door opens.")
    }

    func testToolRoundThenNarration() async throws {
        var toolRounds = 0, ran: [String] = []
        let engine = TurnEngine(client: ScriptedClient([.reply(tool("t1")), .reply(text("Done."))]))
        let out = try await engine.run(system: .null, messages: start, tools: { [] }, onText: { _ in },
                                       runTool: { call, _, _ in ran.append(call["id"]?.stringValue ?? ""); return self.ok(call, [], false) },
                                       onToolRound: { toolRounds += 1 })
        XCTAssertEqual(ran, ["t1"])
        XCTAssertEqual(toolRounds, 1)
        XCTAssertEqual(out.map { $0["role"]?.stringValue ?? "" }, ["user", "assistant", "user", "assistant"])
        XCTAssertEqual(out[2]["content"]?.arrayValue?.first?["tool_use_id"]?.stringValue, "t1")
    }

    func testFailureThrowsAndTheCallerRollsBack() async {
        var seen: [JSON] = start
        let engine = TurnEngine(client: ScriptedClient([.reply(tool("t1")), .fail(URLError(.timedOut))]))
        do {
            _ = try await engine.run(system: .null, messages: start, tools: { [] }, onText: { _ in },
                                     runTool: ok, onMessages: { seen = $0 })
            XCTFail("The turn should have failed")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }
        // The caller saw the half-finished turn grow and cuts it back to where it started.
        XCTAssertEqual(seen.count, 3)
        XCTAssertEqual(Array(seen.prefix(start.count)).count, 1)
    }

    func testCancelledTurnThrows() async {
        let engine = TurnEngine(client: ScriptedClient([.cancelThenReply(text("Too late."))]))
        do {
            _ = try await engine.run(system: .null, messages: start, tools: { [] }, onText: { _ in }, runTool: ok)
            XCTFail("A cancelled turn should throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testRefusalThrows() async {
        let engine = TurnEngine(client: ScriptedClient([.reply(TurnReply(content: [], stopReason: "refusal"))]))
        do {
            _ = try await engine.run(system: .null, messages: start, tools: { [] }, onText: { _ in }, runTool: ok)
            XCTFail("A refusal should throw")
        } catch {
            XCTAssertEqual(error.localizedDescription, TurnEngine.refusal)
        }
    }

    func testTheLastRequestAllowsNoToolsSoTheDMWritesTheTurn() async throws {
        let client = ScriptedClient((1...4).map { ScriptedClient.Step.reply(tool("t\($0)")) } + [.reply(text("At last, the story."))])
        let out = try await TurnEngine(client: client).run(system: .null, messages: start, tools: { [] }, requireNarration: true,
                                                           onText: { _ in }, runTool: ok)
        XCTAssertEqual(client.requests, 5)
        XCTAssertEqual(client.toolsAllowed, [true, true, true, true, false])
        XCTAssertEqual(out.count, 1 + 4 * 2 + 1)
        XCTAssertEqual(out.last?["role"]?.stringValue, "assistant")
    }

    func testATurnWithNoNarrationFailsSoItRollsBack() async {
        // Tools in every round and never a word: before, this counted as a turn, and a Party choice opened again
        // on the turn before it, with the story stuck.
        let client = ScriptedClient((1...5).map { ScriptedClient.Step.reply(tool("t\($0)")) })
        do {
            _ = try await TurnEngine(client: client).run(system: .null, messages: start, tools: { [] }, requireNarration: true,
                                                         onText: { _ in }, runTool: ok)
            XCTFail("A turn without narration should throw")
        } catch {
            XCTAssertEqual(error.localizedDescription, TurnEngine.noNarration)
        }
        XCTAssertEqual(client.requests, 5, "it stops after the last round")
    }

    func testAnAnswerToASecretMayBePrivateBeatsOnly() async throws {
        let client = ScriptedClient([.reply(tool("beat")), .reply(TurnReply(content: [], stopReason: "end_turn"))])
        let out = try await TurnEngine(client: client).run(system: .null, messages: start, tools: { [] }, requireNarration: false,
                                                           onText: { _ in }, runTool: ok)
        XCTAssertEqual(out.count, 4)
    }

    func testTruncatedRepliesAreFlagged() async throws {
        var flagged = false
        let cut = TurnReply(content: tool("t1").content, stopReason: "max_tokens", invalidToolInputs: ["t1"])
        _ = try await TurnEngine(client: ScriptedClient([.reply(cut), .reply(text("Again."))]))
            .run(system: .null, messages: start, tools: { [] }, onText: { _ in },
                 runTool: { call, invalid, truncated in flagged = truncated && invalid.contains("t1"); return self.ok(call, invalid, truncated) })
        XCTAssertTrue(flagged)
    }
}
