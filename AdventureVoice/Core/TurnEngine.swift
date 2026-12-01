import Foundation

/// What one streamed request to the DM brought back.
struct TurnReply {
    var content: [JSON]                       // assistant content blocks, exactly as streamed
    var stopReason: String?
    var invalidToolInputs: Set<String> = []   // tool_use ids whose streamed input didn't parse
    var inputTokens: Int?                     // how full the conversation is
}

/// Anything that can stream a DM reply: the real Claude client, or a scripted one in the tests.
protocol ClaudeStreaming {
    func streamTurn(system: JSON, messages: [JSON], tools: JSON,
                    onText: @escaping @MainActor (String) -> Void) async throws -> TurnReply
}

/// Reading the content blocks of a reply.
enum ClaudeBlocks {
    /// After a mid-reply fallback, blocks of the declined attempt that came before the last
    /// `fallback` block must not be echoed back (except text). Everything else is kept unchanged.
    static func blocksToEcho(_ content: [JSON]) -> [JSON] {
        guard let boundary = content.lastIndex(where: { $0["type"]?.stringValue == "fallback" }) else { return content }
        return content.enumerated().compactMap { i, block in
            if i >= boundary { return block }
            let t = block["type"]?.stringValue
            return (t == "text") ? block : nil
        }
    }

    /// Tool calls to run: only those after the last fallback boundary.
    static func toolCalls(in content: [JSON]) -> [JSON] {
        let start = (content.lastIndex(where: { $0["type"]?.stringValue == "fallback" }) ?? -1) + 1
        return content[start...].filter { $0["type"]?.stringValue == "tool_use" }
    }
}

/// One DM turn: stream the reply, run any tools it calls, and stream again with their results, until the
/// DM stops calling tools (at most `maxRounds` requests). It knows nothing about the screen or the saves:
/// the caller is told about each step, and on a thrown error (or cancellation) the caller rolls back.
@MainActor
struct TurnEngine {
    var client: ClaudeStreaming
    var maxRounds = 4

    static let refusal = "[The story engine declined that turn. Try putting it another way.]"

    /// Returns the conversation with the turn added.
    /// - `onText`: each narration delta as it streams.
    /// - `onReply`: each reply, as it arrives (for its size).
    /// - `runTool`: runs one tool call (call, ids with invalid input, reply cut off) and gives its result block.
    /// - `onMessages`: the conversation each time it grows, so it can be saved after a tool round.
    /// - `onToolRound`: called after each round of tool results is added.
    func run(system: JSON, messages start: [JSON], tools: () -> JSON,
             onText: @escaping @MainActor (String) -> Void,
             onReply: (TurnReply) -> Void = { _ in },
             runTool: (JSON, Set<String>, Bool) -> JSON,
             onMessages: ([JSON]) -> Void = { _ in },
             onToolRound: () -> Void = {}) async throws -> [JSON] {
        var messages = start
        var rounds = 0
        while true {
            rounds += 1
            let reply = try await client.streamTurn(system: system, messages: messages, tools: tools(), onText: onText)
            try Task.checkCancellation()
            if reply.stopReason == "refusal" { throw DMError(message: Self.refusal) }
            onReply(reply)
            let content = ClaudeBlocks.blocksToEcho(reply.content)
            messages.append(["role": "assistant", "content": .array(content)])
            onMessages(messages)

            let calls = ClaudeBlocks.toolCalls(in: content)
            if calls.isEmpty { break }
            let truncated = reply.stopReason == "max_tokens"
            let results = calls.map { runTool($0, reply.invalidToolInputs, truncated) }
            messages.append(["role": "user", "content": .array(results)])
            onMessages(messages)
            onToolRound()
            if rounds >= maxRounds { break }
        }
        return messages
    }
}
