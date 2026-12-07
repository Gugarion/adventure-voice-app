import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A provider that plays back scripted replies (or errors) instead of calling a real model.
final class ScriptedProvider: DMProvider {
    enum Step { case reply(DMReply, text: String = ""), fail(Error), cancelThenReply(DMReply) }
    var steps: [Step]
    private(set) var requests: [DMRequest] = []
    init(_ steps: [Step]) { self.steps = steps }

    var info: DMModelInfo { DMModelInfo(provider: "Scripted", model: "test", contextLimit: 200_000, replyLimit: 32000) }
    var toolsAllowed: [Bool] { requests.map(\.toolsAllowed) }

    func stream(_ request: DMRequest, onText: @escaping @MainActor (String) -> Void) async throws -> DMReply {
        requests.append(request)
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

    static func text(_ t: String) -> DMReply { DMReply(message: DMMessage(.dm, [.text(t)]), stop: .finished) }
    static func tool(_ id: String, stop: DMStop = .toolUse) -> DMReply {
        DMReply(message: DMMessage(.dm, [.toolCall(DMToolCall(id: id, name: "save_lore", input: [:]))]), stop: stop)
    }
}

@MainActor
final class TurnEngineTests: XCTestCase {
    private let start: [DMMessage] = [.table("Begin Chapter 1.")]
    private func text(_ t: String) -> DMReply { ScriptedProvider.text(t) }
    private func tool(_ id: String) -> DMReply { ScriptedProvider.tool(id) }
    private func ok(_ call: DMToolCall, _ invalid: Set<String>, _ truncated: Bool) -> DMToolResult {
        DMToolRules.result(id: call.id, "Saved.")
    }

    func testPlainTurn() async throws {
        var streamed = ""
        let engine = TurnEngine(provider: ScriptedProvider([.reply(text("The door opens."), text: "The door opens.")]))
        let out = try await engine.run(instructions: .none, messages: start, tools: { [] }, onText: { streamed += $0 }, runTool: ok)
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[1].role, .dm)
        XCTAssertEqual(streamed, "The door opens.")
    }

    func testToolRoundThenNarration() async throws {
        var toolRounds = 0, ran: [String] = []
        let engine = TurnEngine(provider: ScriptedProvider([.reply(tool("t1")), .reply(text("Done."))]))
        let out = try await engine.run(instructions: .none, messages: start, tools: { [] }, onText: { _ in },
                                       runTool: { call, _, _ in ran.append(call.id); return self.ok(call, [], false) },
                                       onToolRound: { toolRounds += 1 })
        XCTAssertEqual(ran, ["t1"])
        XCTAssertEqual(toolRounds, 1)
        XCTAssertEqual(out.map(\.role), [.table, .dm, .table, .dm])
        XCTAssertEqual(out[2].parts, [.toolResult(DMToolResult(callID: "t1", text: "Saved."))])
    }

    func testFailureThrowsAndTheCallerRollsBack() async {
        var seen: [DMMessage] = start
        let engine = TurnEngine(provider: ScriptedProvider([.reply(tool("t1")), .fail(URLError(.timedOut))]))
        do {
            _ = try await engine.run(instructions: .none, messages: start, tools: { [] }, onText: { _ in },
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
        let engine = TurnEngine(provider: ScriptedProvider([.cancelThenReply(text("Too late."))]))
        do {
            _ = try await engine.run(instructions: .none, messages: start, tools: { [] }, onText: { _ in }, runTool: ok)
            XCTFail("A cancelled turn should throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testRefusalThrows() async {
        let engine = TurnEngine(provider: ScriptedProvider([.reply(DMReply(message: DMMessage(.dm, []), stop: .refused))]))
        do {
            _ = try await engine.run(instructions: .none, messages: start, tools: { [] }, onText: { _ in }, runTool: ok)
            XCTFail("A refusal should throw")
        } catch {
            XCTAssertEqual(error.localizedDescription, TurnEngine.refusal)
        }
    }

    func testTheLastRequestAllowsNoToolsSoTheDMWritesTheTurn() async throws {
        let client = ScriptedProvider((1...4).map { ScriptedProvider.Step.reply(tool("t\($0)")) } + [.reply(text("At last, the story."))])
        let out = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: { [] }, requireNarration: true,
                                                           onText: { _ in }, runTool: ok)
        XCTAssertEqual(client.requests.count, 5)
        XCTAssertEqual(client.toolsAllowed, [true, true, true, true, false])
        XCTAssertEqual(out.count, 1 + 4 * 2 + 1)
        XCTAssertEqual(out.last?.role, .dm)
    }

    func testATurnWithNoNarrationFailsSoItRollsBack() async {
        // Tools in every round and never a word: before, this counted as a turn, and a Party choice opened again
        // on the turn before it, with the story stuck.
        let client = ScriptedProvider((1...5).map { ScriptedProvider.Step.reply(tool("t\($0)")) })
        do {
            _ = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: { [] }, requireNarration: true,
                                                         onText: { _ in }, runTool: ok)
            XCTFail("A turn without narration should throw")
        } catch {
            XCTAssertEqual(error.localizedDescription, TurnEngine.noNarration)
        }
        XCTAssertEqual(client.requests.count, 5, "it stops after the last round")
    }

    func testAnAnswerToASecretMayBePrivateBeatsOnly() async throws {
        let client = ScriptedProvider([.reply(tool("beat")), .reply(DMReply(message: DMMessage(.dm, []), stop: .finished))])
        let out = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: { [] }, requireNarration: false,
                                                           onText: { _ in }, runTool: ok)
        XCTAssertEqual(out.count, 4)
    }

    func testTruncatedRepliesAreFlagged() async throws {
        var flagged = false
        var cut = ScriptedProvider.tool("t1", stop: .cutOff)
        cut.invalidToolCalls = ["t1"]
        _ = try await TurnEngine(provider: ScriptedProvider([.reply(cut), .reply(text("Again."))]))
            .run(instructions: .none, messages: start, tools: { [] }, onText: { _ in },
                 runTool: { call, invalid, truncated in flagged = truncated && invalid.contains("t1"); return self.ok(call, invalid, truncated) })
        XCTAssertTrue(flagged)
    }
}
