import Foundation

/// One DM turn: stream the reply, run any tools it calls, and stream again with their results, until the
/// DM stops calling tools. The last of `maxRounds` requests allows no tools, so the DM always gets to write
/// the turn. With `requireNarration`, a turn with no narration at all throws: it used to count as done, and a
/// Party choice then opened again on the turn before, with the story stuck. (An answer to a secret move may be
/// private beats only, so it doesn't require any.) It knows nothing about the screen or the saves: the caller
/// is told about each step, and on a thrown error (or cancellation) the caller rolls back.
/// `standing` (ContextBuilder.standing: the table rules) goes with every request of the turn, after the turn's
/// opening message (the last of `messages` as given), and is never added to the conversation it returns.
/// The instructions and the tools are the same in every request of the turn, whoever joins meanwhile.
/// A finished turn that `lacksChoices` gets one more request for them (MissingChoices).
@MainActor
struct TurnEngine {
    var provider: DMProvider
    var maxRounds = 5
    /// The longest a finished turn waits for the choices it lacks.
    var choicesWait: TimeInterval = 30

    static let refusal = "[The story engine declined that turn. Try putting it another way.]"
    static let noNarration = "The DM didn't write that turn. Try again."

    /// Returns the conversation with the turn added.
    /// - `onText`: each narration delta as it streams.
    /// - `onReply`: each reply, as it arrives (for its size).
    /// - `runTool`: runs one tool call (call, ids with invalid input, reply cut off) and gives its result.
    /// - `onMessages`: the conversation each time it grows, so it can be saved after a tool round.
    /// - `onToolRound`: called after each round of tool results is added.
    /// - `lacksChoices`: whether the turn (the conversation, what it told) should have ended with choices and didn't.
    /// - `onAskingAgain`: the turn is told and only its choices are still to come. Nothing undoes it from here on, a
    ///   cancellation neither.
    func run(instructions: DMInstructions, messages start: [DMMessage], tools: [DMToolSpec], requireNarration: Bool = false,
             standing: [DMPart] = [],
             onText: @escaping @MainActor (String) -> Void,
             onReply: (DMReply) -> Void = { _ in },
             runTool: (DMToolCall, Set<String>, Bool) -> DMToolResult,
             onMessages: ([DMMessage]) -> Void = { _ in },
             onToolRound: () -> Void = {},
             lacksChoices: ([DMMessage], String) -> Bool = { _, _ in false },
             onAskingAgain: () -> Void = {}) async throws -> [DMMessage] {
        var messages = start
        var rounds = 0
        let turnStart = start.isEmpty ? nil : start.count - 1
        while true {
            rounds += 1
            let last = rounds >= maxRounds
            let request = DMRequest(instructions: instructions, messages: ContextBuilder.history(messages), tools: tools,
                                    toolsAllowed: !last, standing: standing, turnStart: turnStart)
            let reply = try await provider.stream(request, onText: onText)
            try Task.checkCancellation()
            if reply.stop == .refused { throw DMError(message: Self.refusal) }
            onReply(reply)
            messages.append(reply.message)
            onMessages(messages)

            let calls = reply.message.toolCalls
            if calls.isEmpty { break }
            let truncated = reply.stop == .cutOff
            let results = calls.map { DMPart.toolResult(runTool($0, reply.invalidToolCalls, truncated)) }
            messages.append(DMMessage(.table, results))
            onMessages(messages)
            onToolRound()
            if last { break }
        }
        if requireNarration && !Self.hasNarration(Array(messages.dropFirst(start.count))) {
            throw DMError(message: Self.noNarration)
        }
        let told = messages.dropFirst(start.count).filter { $0.role == .dm }.flatMap(\.texts).reduce("") {
            $0.isEmpty ? $1 : ChoiceList.joined($0, $1)
        }
        if let end = messages.last, end.role == .dm, lacksChoices(messages, told) {
            onAskingAgain()
            let request = DMRequest(instructions: instructions, messages: ContextBuilder.history(messages + [.table(MissingChoices.ask)]),
                                    tools: tools, toolsAllowed: false, standing: standing, turnStart: turnStart)
            if let answer = await choices(request), !Task.isCancelled,
               let added = MissingChoices.addition(from: answer, to: told) {
                // The scene line may have come before a tool call: the choices go before it there.
                let place = messages.indices.last { $0 >= start.count && MissingChoices.hasScene(messages[$0]) } ?? messages.count - 1
                messages[place] = MissingChoices.completed(messages[place], with: added)
                onText("\n\n" + added)
                onMessages(messages)
            }
        }
        return messages
    }

    /// The storyteller's answer to being asked for the choices, or nil: the turn is told, so nothing that goes wrong
    /// here may undo it or keep the table waiting.
    private func choices(_ request: DMRequest) async -> String? {
        let call = Task { try await provider.stream(request) { _ in } }
        let timer = Task {
            try await Task.sleep(nanoseconds: UInt64(choicesWait * 1_000_000_000))
            call.cancel()
        }
        defer { timer.cancel() }
        let reply = try? await withTaskCancellationHandler { try await call.value } onCancel: { call.cancel() }
        return reply.flatMap { $0.stop == .refused ? nil : $0.text }
    }

    /// Whether the DM wrote anything the players read in these new messages.
    static func hasNarration(_ added: [DMMessage]) -> Bool { added.contains(where: \.hasNarration) }
}
