import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The DM on Anthropic's Claude: the first DMProvider adapter. It turns the app's neutral conversation
/// (DMConversation.swift) into the Messages API's JSON and its streamed reply back, over raw HTTPS and
/// server-sent events. (There is no official Anthropic SDK for Swift, so this follows the documented REST
/// shapes.) Nothing outside this file builds Anthropic JSON or reads its fields.
struct ClaudeClient: DMProvider {
    var apiKey: String
    var model: String
    var effort: String          // low | medium | high | xhigh | max
    var fastMode: Bool

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    var info: DMModelInfo {
        DMModelInfo(provider: ClaudeWire.provider, model: model, contextLimit: 1_000_000, replyLimit: 32000)
    }

    struct APIError: LocalizedError {
        var status: Int
        var message: String
        var errorDescription: String? { "Claude API error \(status): \(message)" }
        var retryable: Bool { status == 429 || status == 529 || status >= 500 }
    }

    /// A reply in Anthropic's own shape, as the stream put it together.
    struct Reply {
        var content: [JSON]          // assistant content blocks, exactly as streamed
        var stopReason: String?
        var model: String?
        var invalidToolInputs: Set<String> = []   // tool_use ids whose streamed input didn't parse
        var usage: JSON?
        var inputTokens: Int?        // everything the request sent (cached or not): how full the conversation is

        static func tokens(_ usage: JSON?) -> Int? {
            guard let usage else { return nil }
            let parts = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"].compactMap { usage[$0].flatMap(ClaudeClient.int) }
            return parts.isEmpty ? nil : parts.reduce(0, +)
        }
    }

    func body(_ request: DMRequest) -> JSON {
        var b: [String: JSON] = [
            "model": .string(model),
            "max_tokens": .number(Double(request.maxReply)),
            "stream": true,
            "system": ClaudeWire.system(request.instructions),
            "messages": .array(ClaudeWire.messages(request)),
            "output_config": ["effort": .string(effort)],
        ]
        // A story's turn has its cache breakpoints placed by hand (ClaudeWire.messages). Any other request gets
        // the automatic one (5 minute TTL).
        if request.turnStart == nil { b["cache_control"] = ["type": "ephemeral"] }
        if !request.tools.isEmpty {                     // no tools: a plain answer
            b["tools"] = ClaudeWire.tools(request.tools)
            if !request.toolsAllowed { b["tool_choice"] = ["type": "none"] }      // the turn's last request: write it now
        }
        // If a safety classifier declines a turn, retry it on a suitable fallback model (not offered for Haiku).
        if model != "claude-haiku-5-5" { b["fallbacks"] = "default" }
        if fastMode && model == "claude-opus-5-5" {
            b["speed"] = "fast"
        }
        return .object(b)
    }

    /// Checks an API key by listing the models, which costs nothing. Returns a sentence for the player.
    static let keyWorks = "The key works."

    static func checkKey(_ key: String) async -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=1")!)
        request.timeoutInterval = 15
        request.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: return keyWorks
            case 401: return "Anthropic didn't accept that key. Check it was copied in full."
            case 403: return "That key isn't allowed to use the API. Check its permissions at platform.claude.com."
            case let code: return "Anthropic answered with an error (\(code)). Try again in a moment."
            }
        } catch {
            return "Couldn't reach Anthropic: \(error.localizedDescription)"
        }
    }

    /// Sends one request and streams the reply. `onText` gets each narration text delta as it arrives.
    func stream(_ dmRequest: DMRequest, onText: @escaping @MainActor (String) -> Void) async throws -> DMReply {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if model != "claude-haiku-5-5" {
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSON.encoder.encode(body(dmRequest))

        // Retry overloads/rate limits a couple of times, but only before any output has arrived.
        var attempt = 0
        while true {
            let (status, lines) = try await HTTPLines.open(request)
            if status == 200 {
                return ClaudeWire.reply(try await readStream(lines, onText: onText))
            }
            var raw = Data()
            for try await line in lines { raw.append(Data((line + "\n").utf8)) }
            let message = JSON.parse(raw)?["error"]?["message"]?.stringValue
                ?? String(decoding: raw, as: UTF8.self)
            let error = APIError(status: status, message: message)
            attempt += 1
            if error.retryable && attempt <= 2 {
                try await Task.sleep(nanoseconds: UInt64(attempt) * 2_000_000_000)
                continue
            }
            throw error
        }
    }

    private func readStream(_ lines: AsyncThrowingStream<String, Error>,
                            onText: @escaping @MainActor (String) -> Void) async throws -> Reply {
        var assembler = ReplyAssembler()
        for try await line in lines {
            try Task.checkCancellation()
            if let text = try assembler.take(line) { await onText(text) }
        }
        try Task.checkCancellation()        // a cancelled reply ends quietly; it must not pass for a whole one
        return assembler.finish()
    }

    /// Builds a reply from the lines of the stream, one at a time. Plain logic, so it is under test.
    struct ReplyAssembler {
        private var blocks: [Int: [String: JSON]] = [:]
        private var textBuffers: [Int: String] = [:]
        private var thinkingBuffers: [Int: String] = [:]
        private var jsonBuffers: [Int: String] = [:]
        private var reply = Reply(content: [])

        /// Takes one line. Returns the narration text it carried, if any, to show and speak straight away.
        mutating func take(_ line: String) throws -> String? {
            var spoken: String? = nil
            guard line.hasPrefix("data:") else { return nil }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let event = JSON.parse(payload), let type = event["type"]?.stringValue else { return nil }

            switch type {
            case "message_start":
                reply.model = event["message"]?["model"]?.stringValue
                reply.inputTokens = Reply.tokens(event["message"]?["usage"])
            case "content_block_start":
                guard let i = event["index"].flatMap(ClaudeClient.int), let block = event["content_block"]?.objectValue else { break }
                blocks[i] = block
            case "content_block_delta":
                guard let i = event["index"].flatMap(ClaudeClient.int), let delta = event["delta"] else { break }
                switch delta["type"]?.stringValue {
                case "text_delta":
                    let t = delta["text"]?.stringValue ?? ""
                    textBuffers[i, default: ""] += t
                    spoken = t
                case "thinking_delta":
                    thinkingBuffers[i, default: ""] += delta["thinking"]?.stringValue ?? ""
                case "signature_delta":
                    blocks[i]?["signature"] = delta["signature"]
                case "input_json_delta":
                    jsonBuffers[i, default: ""] += delta["partial_json"]?.stringValue ?? ""
                default:
                    break
                }
            case "content_block_stop":
                guard let i = event["index"].flatMap(ClaudeClient.int), var block = blocks[i] else { break }
                switch block["type"]?.stringValue {
                case "text":
                    block["text"] = .string((block["text"]?.stringValue ?? "") + (textBuffers[i] ?? ""))
                case "thinking":
                    block["thinking"] = .string((block["thinking"]?.stringValue ?? "") + (thinkingBuffers[i] ?? ""))
                case "tool_use":
                    // Tool inputs stream as raw JSON; validate it ourselves.
                    let raw = jsonBuffers[i] ?? ""
                    if raw.isEmpty {
                        block["input"] = block["input"] ?? [:]
                    } else if let parsed = JSON.parse(raw), parsed.objectValue != nil {
                        block["input"] = parsed
                    } else {
                        block["input"] = [:]
                        if let id = block["id"]?.stringValue { reply.invalidToolInputs.insert(id) }
                    }
                default:
                    break
                }
                blocks[i] = block
            case "message_delta":
                if let reason = event["delta"]?["stop_reason"]?.stringValue { reply.stopReason = reason }
                reply.usage = event["usage"]
                if let n = Reply.tokens(event["usage"]), n > (reply.inputTokens ?? 0) { reply.inputTokens = n }
            case "error":
                throw APIError(status: 0, message: event["error"]?["message"]?.stringValue ?? "stream error")
            default:
                break   // ping, message_stop
            }
            return spoken
        }

        mutating func finish() -> Reply {
            reply.content = blocks.keys.sorted().compactMap { blocks[$0].map(JSON.object) }
            return reply
        }
    }

    static func int(_ j: JSON) -> Int? { if case .number(let n) = j { return Int(n) }; return nil }
}


// MARK: The neutral conversation in Anthropic's shape, and back

/// Turns DMConversation's types into the Messages API's JSON and back. Chapters saved before 2.0 were kept in
/// this JSON, so StoryStore reads them through `storedMessage` too.
enum ClaudeWire {
    static let provider = "Anthropic"

    /// The standing instructions as system blocks, each marked for caching as its section asks.
    static func system(_ instructions: DMInstructions) -> JSON {
        .array(instructions.sections.map { section in
            var block: [String: JSON] = ["type": "text", "text": .string(section.text)]
            switch section.reuse {
            case .none: break
            case .minutes: block["cache_control"] = ["type": "ephemeral"]
            case .hour: block["cache_control"] = ["type": "ephemeral", "ttl": "1h"]
            }
            return .object(block)
        })
    }

    static func messages(_ list: [DMMessage]) -> [JSON] { list.map(message) }

    /// A request's messages. Outside a story's turn, as they are. In a turn, placed so that nothing Claude has
    /// read changes between its requests, which its preserved thinking checks (a changed prefix drops the
    /// reasoning, or answers with an error) and its prompt cache relies on:
    /// - the standing block (the table rules, kept out of the saved conversation), if there is one, goes after
    ///   the parts of the turn's opening message and stays there for the turn's tool rounds;
    /// - earlier turns go without their thinking blocks: they were thought with a standing block that is no
    ///   longer there, or with other rules and tools (a friend joined, the app was updated), and thinking may
    ///   be left out from the front of a conversation, never from the middle;
    /// - cache breakpoints mark the end of the message before the turn, the opening message's own parts (just
    ///   before the block) and, on a tool round, the last message, so the block is never written to the cache
    ///   and the next turn reads everything up to its own opening message from it.
    static func messages(_ request: DMRequest) -> [JSON] {
        guard let start = request.turnStart, request.messages.indices.contains(start) else {
            return messages(request.messages)
        }
        let list = request.messages
        // The system prompt holds the other breakpoints (4 at most in all).
        var slots = 4 - request.instructions.sections.filter { $0.reuse != .none }.count
        var marked = Set<Int>()
        for i in [list.count - 1, start, start - 1] where i >= 0 && slots > 0 && !marked.contains(i) {
            marked.insert(i); slots -= 1
        }
        return list.enumerated().map { i, m in
            var parts = m.parts
            if i < start && m.role == .dm {
                let thought = parts.filter { !isThinking($0) }
                if !thought.isEmpty { parts = thought }
            }
            var blocks = parts.compactMap(block)
            if marked.contains(i), let j = blocks.lastIndex(where: cacheable) { blocks[j] = cached(blocks[j]) }
            if i == start { blocks += request.standing.compactMap(block) }
            return ["role": m.role == .dm ? "assistant" : "user", "content": .array(blocks)]
        }
    }

    private static func isThinking(_ part: DMPart) -> Bool {
        guard case .kept(let k) = part, k.provider == provider else { return false }
        return ["thinking", "redacted_thinking"].contains(k.data["type"]?.stringValue ?? "")
    }

    /// Blocks a cache breakpoint may sit on (not thinking, nor a provider marker).
    private static func cacheable(_ block: JSON) -> Bool {
        ["text", "tool_use", "tool_result", "image"].contains(block["type"]?.stringValue ?? "")
    }

    private static func cached(_ block: JSON) -> JSON {
        guard var o = block.objectValue else { return block }
        o["cache_control"] = ["type": "ephemeral"]
        return .object(o)
    }

    /// One message. A table message of a single text goes as a plain string, as the app always sent it.
    static func message(_ m: DMMessage) -> JSON {
        let role: JSON = m.role == .dm ? "assistant" : "user"
        if m.role == .table, m.parts.count == 1, case .text(let t) = m.parts[0] {
            return ["role": role, "content": .string(t)]
        }
        return ["role": role, "content": .array(m.parts.compactMap(block))]
    }

    /// One part as a content block; nil for a part another provider kept.
    static func block(_ part: DMPart) -> JSON? {
        switch part {
        case .text(let t):
            return ["type": "text", "text": .string(t)]
        case .said(let t, let name):
            return ["type": "text", "text": .string(TypedText.marked(t, by: name))]
        case .picture(let p):
            return ["type": "image", "source": ["type": "base64", "media_type": .string(p.mediaType),
                                                "data": .string(p.data.base64EncodedString())]]
        case .toolCall(let c):
            return ["type": "tool_use", "id": .string(c.id), "name": .string(c.name), "input": c.input]
        case .toolResult(let r):
            return ["type": "tool_result", "tool_use_id": .string(r.callID), "content": .string(r.text), "is_error": .bool(r.isError)]
        case .kept(let k):
            return k.provider == provider ? k.data : nil
        }
    }

    static func tools(_ specs: [DMToolSpec]) -> JSON {
        .array(specs.map { spec in
            var t: [String: JSON] = ["name": .string(spec.name), "description": .string(spec.description),
                                     "input_schema": spec.schema]
            if spec.streamsInput { t["eager_input_streaming"] = true }
            return .object(t)
        })
    }

    /// A tool written as an Anthropic tool definition (DMTools still lists them that way), as a neutral spec.
    static func spec(_ definition: JSON) -> DMToolSpec? {
        guard let name = definition["name"]?.stringValue else { return nil }
        return DMToolSpec(name: name, description: definition["description"]?.stringValue ?? "",
                          schema: definition["input_schema"] ?? ["type": "object"],
                          streamsInput: definition["eager_input_streaming"]?.boolValue == true)
    }

    /// Content blocks as parts. A block the app has no part for (reasoning, a fallback marker) is kept whole.
    static func parts(_ blocks: [JSON]) -> [DMPart] {
        blocks.map { b in
            switch b["type"]?.stringValue {
            case "text":
                if let t = b["text"]?.stringValue { return .text(t) }
            case "tool_use":
                if let id = b["id"]?.stringValue, let name = b["name"]?.stringValue {
                    return .toolCall(DMToolCall(id: id, name: name, input: b["input"] ?? [:]))
                }
            case "tool_result":
                if let id = b["tool_use_id"]?.stringValue {
                    let text = b["content"]?.stringValue
                        ?? (b["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
                    return .toolResult(DMToolResult(callID: id, text: text, isError: b["is_error"]?.boolValue ?? false))
                }
            case "image":
                if b["source"]?["type"]?.stringValue == "base64", let raw = b["source"]?["data"]?.stringValue,
                   let data = Data(base64Encoded: raw) {
                    return .picture(DMPicture(data: data, mediaType: b["source"]?["media_type"]?.stringValue ?? "image/jpeg"))
                }
            default:
                break
            }
            return .kept(DMKeptPart(provider: provider, data: b))
        }
    }

    /// A message from a chapter saved in Anthropic's shape (before 2.0). Nil if it isn't one.
    static func storedMessage(_ json: JSON) -> DMMessage? {
        let role: DMMessage.Role
        switch json["role"]?.stringValue {
        case "user": role = .table
        case "assistant": role = .dm
        default: return nil
        }
        if let text = json["content"]?.stringValue { return DMMessage(role, [.text(text)]) }
        guard let blocks = json["content"]?.arrayValue else { return nil }
        return DMMessage(role, parts(blocks))
    }

    /// A streamed reply as the DM's neutral message.
    static func reply(_ r: ClaudeClient.Reply) -> DMReply {
        let stop: DMStop
        switch r.stopReason {
        case "end_turn", "stop_sequence": stop = .finished
        case "tool_use": stop = .toolUse
        case "max_tokens": stop = .cutOff
        case "refusal": stop = .refused
        case let other: stop = .other(other ?? "")
        }
        return DMReply(message: DMMessage(.dm, parts(blocksToEcho(r.content))), stop: stop,
                       invalidToolCalls: r.invalidToolInputs, conversationSize: r.inputTokens, model: r.model)
    }

    /// After a mid-reply fallback, blocks of the declined attempt that came before the last `fallback` block
    /// must not be echoed back (except text), and its tool calls are not run. Everything else is kept unchanged.
    static func blocksToEcho(_ content: [JSON]) -> [JSON] {
        guard let boundary = content.lastIndex(where: { $0["type"]?.stringValue == "fallback" }) else { return content }
        return content.enumerated().compactMap { i, block in
            if i >= boundary { return block }
            return block["type"]?.stringValue == "text" ? block : nil
        }
    }
}
