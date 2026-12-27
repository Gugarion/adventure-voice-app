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

/// Tells a turn without choices at once, then takes a minute over anything it's asked next.
private final class SlowSecondReply: DMProvider {
    private var asked = 0
    var info: DMModelInfo { DMModelInfo(provider: "Slow", model: "test", contextLimit: 200_000, replyLimit: 32000) }

    func stream(_ request: DMRequest, onText: @escaping @MainActor (String) -> Void) async throws -> DMReply {
        asked += 1
        if asked > 1 { try await Task.sleep(nanoseconds: 60_000_000_000) }
        return ScriptedProvider.text("The door is shut.")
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

    private static let choices = "A) Knock\nB) Wait\nC) Leave"

    func testMissingChoicesAreAskedForOnceAndEndTheSameTurn() async throws {
        let client = ScriptedProvider([.reply(tool("t1")), .reply(text("The door is shut.")),
                                       .reply(text("The door is shut.\n\n" + Self.choices + "\n[[scene: a shut door | shot: wide]]"))])
        var shown = ""
        let out = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: [], onText: { shown += $0 },
                                                             runTool: ok, lacksChoices: { MissingChoices.due($1) })
        XCTAssertEqual(client.toolsAllowed, [true, true, false])
        XCTAssertEqual(client.requests.last?.messages.last?.text, MissingChoices.ask)
        XCTAssertEqual(out.count, 4, "the opening, the tool call, its result and the turn")
        let turn = TurnParser.parse(out.last?.texts.joined(separator: "\n") ?? "")
        XCTAssertEqual(turn.body, "The door is shut.")
        XCTAssertEqual(turn.options.map(\.text), ["Knock", "Wait", "Leave"])
        XCTAssertEqual(turn.scene?.scene, "a shut door")
        XCTAssertEqual(shown, "\n\n" + Self.choices + "\n[[scene: a shut door | shot: wide]]", "only what was missing is shown and read")
    }

    /// Read again, the voices stop at the scene line, so the choices go before it also when a tool call came after it.
    func testMissingChoicesGoBeforeASceneLineThatCameBeforeATool() async throws {
        var first = tool("t1")
        first.message.parts.insert(.text("The door is shut.\n[[scene: a shut door | shot: wide]]"), at: 0)
        let client = ScriptedProvider([.reply(first), .reply(text("")), .reply(text(Self.choices))])
        let out = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: [], onText: { _ in },
                                                             runTool: ok, lacksChoices: { MissingChoices.due($1) })
        XCTAssertEqual(out[1].texts, ["The door is shut.\n\n" + Self.choices + "\n[[scene: a shut door | shot: wide]]"])
        XCTAssertEqual(out[1].toolCalls.count, 1)
    }

    func testATurnIsKeptWhenAskingForItsChoicesFails() async throws {
        for step in [ScriptedProvider.Step.fail(URLError(.timedOut)), .reply(text("Your choices are above.")),
                     .reply(DMReply(message: DMMessage(.dm, []), stop: .refused))] {
            let client = ScriptedProvider([.reply(text("The door is shut.")), step])
            let out = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: [], onText: { _ in },
                                                                 runTool: ok, lacksChoices: { MissingChoices.due($1) })
            XCTAssertEqual(client.requests.count, 2, "asked once, never again")
            XCTAssertEqual(out.map(\.text), ["Begin Chapter 1.", "The door is shut."])
        }
    }

    func testATurnDoesntWaitLongForItsChoices() async throws {
        let client = SlowSecondReply()
        let out = try await TurnEngine(provider: client, choicesWait: 0.05).run(instructions: .none, messages: start, tools: [], onText: { _ in },
                                                                                runTool: ok, lacksChoices: { MissingChoices.due($1) })
        XCTAssertEqual(out.last?.text, "The door is shut.")
    }

    func testWhichTurnsLackChoices() {
        XCTAssertTrue(MissingChoices.due("The door is shut."))
        XCTAssertTrue(MissingChoices.due("The door is shut.\n[[scene: a shut door | shot: wide]]"))
        XCTAssertTrue(MissingChoices.due("[Noted: fewer fights.]\n\nThe door is shut."))
        for fine in ["", "[You carry [two] coins.] [Anything else?]\n[[scene: a road | shot: wide]]", "The door is shut.\n\n" + Self.choices, "[You carry a lamp and two coins.]",
                     "The wall shakes.\n[[your call: kit]] Kit is about to jump.\nA) Duck\nB) Stand",
                     "The hall fills.\n[[options: kit]]\nA) Sing\nB) Hide", "[[scene: a shut door | shot: wide]]"] {
            XCTAssertFalse(MissingChoices.due(fine), fine)
        }
    }

    func testPlainTurn() async throws {
        var streamed = ""
        let engine = TurnEngine(provider: ScriptedProvider([.reply(text("The door opens."), text: "The door opens.")]))
        let out = try await engine.run(instructions: .none, messages: start, tools: [], onText: { streamed += $0 }, runTool: ok)
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[1].role, .dm)
        XCTAssertEqual(streamed, "The door opens.")
    }

    func testToolRoundThenNarration() async throws {
        var toolRounds = 0, ran: [String] = []
        let engine = TurnEngine(provider: ScriptedProvider([.reply(tool("t1")), .reply(text("Done."))]))
        let out = try await engine.run(instructions: .none, messages: start, tools: [], onText: { _ in },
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
            _ = try await engine.run(instructions: .none, messages: start, tools: [], onText: { _ in },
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
            _ = try await engine.run(instructions: .none, messages: start, tools: [], onText: { _ in }, runTool: ok)
            XCTFail("A cancelled turn should throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testRefusalThrows() async {
        let engine = TurnEngine(provider: ScriptedProvider([.reply(DMReply(message: DMMessage(.dm, []), stop: .refused))]))
        do {
            _ = try await engine.run(instructions: .none, messages: start, tools: [], onText: { _ in }, runTool: ok)
            XCTFail("A refusal should throw")
        } catch {
            XCTAssertEqual(error.localizedDescription, TurnEngine.refusal)
        }
    }

    func testTheLastRequestAllowsNoToolsSoTheDMWritesTheTurn() async throws {
        let client = ScriptedProvider((1...4).map { ScriptedProvider.Step.reply(tool("t\($0)")) } + [.reply(text("At last, the story."))])
        let out = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: [], requireNarration: true,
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
            _ = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: [], requireNarration: true,
                                                         onText: { _ in }, runTool: ok)
            XCTFail("A turn without narration should throw")
        } catch {
            XCTAssertEqual(error.localizedDescription, TurnEngine.noNarration)
        }
        XCTAssertEqual(client.requests.count, 5, "it stops after the last round")
    }

    func testAnAnswerToASecretMayBePrivateBeatsOnly() async throws {
        let client = ScriptedProvider([.reply(tool("beat")), .reply(DMReply(message: DMMessage(.dm, []), stop: .finished))])
        let out = try await TurnEngine(provider: client).run(instructions: .none, messages: start, tools: [], requireNarration: false,
                                                           onText: { _ in }, runTool: ok)
        XCTAssertEqual(out.count, 4)
    }

    func testTruncatedRepliesAreFlagged() async throws {
        var flagged = false
        var cut = ScriptedProvider.tool("t1", stop: .cutOff)
        cut.invalidToolCalls = ["t1"]
        _ = try await TurnEngine(provider: ScriptedProvider([.reply(cut), .reply(text("Again."))]))
            .run(instructions: .none, messages: start, tools: [], onText: { _ in },
                 runTool: { call, invalid, truncated in flagged = truncated && invalid.contains("t1"); return self.ok(call, invalid, truncated) })
        XCTAssertTrue(flagged)
    }
}
