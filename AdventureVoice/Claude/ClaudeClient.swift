import Foundation

/// Minimal Claude Messages API client over raw HTTPS + server-sent events.
/// (There is no official Anthropic SDK for Swift, so this follows the documented REST shapes.)
struct ClaudeClient {
    var apiKey: String
    var model: String
    var effort: String          // low | medium | high | xhigh | max
    var fastMode: Bool

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    struct APIError: LocalizedError {
        var status: Int
        var message: String
        var errorDescription: String? { "Claude API error \(status): \(message)" }
        var retryable: Bool { status == 429 || status == 529 || status >= 500 }
    }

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

    /// The system prompt: framework + app rules, then the universe (if any), then the story bible as of
    /// chapter start. None of it changes mid-chapter, so every turn reuses the cache (1 hour TTL).
    static func systemBlocks(appRules: String, framework: String, universe: String?, bible: String) -> JSON {
        let bibleText = bible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "# Story bible\n\n(empty: this is a brand-new story, so run session zero)"
            : "# Story bible (as of the start of this chapter)\n\n" + bible
        var blocks: [JSON] = [["type": "text", "text": .string(appRules + "\n\n" + framework)]]
        if let universe { blocks.append(["type": "text", "text": .string(universe)]) }
        blocks.append(["type": "text", "text": .string(bibleText),
                       "cache_control": ["type": "ephemeral", "ttl": "1h"]])
        return .array(blocks)
    }

    func body(system: JSON, messages: [JSON], tools: JSON, maxTokens: Int = 32000) -> JSON {
        var b: [String: JSON] = [
            "model": .string(model),
            "max_tokens": .number(Double(maxTokens)),
            "stream": true,
            "system": system,
            "messages": .array(messages),
            "output_config": ["effort": .string(effort)],
            // Automatic caching of the growing conversation (5 minute TTL, after the 1h system breakpoint).
            "cache_control": ["type": "ephemeral"],
        ]
        if case .array(let list) = tools, list.isEmpty {} else { b["tools"] = tools }   // no tools: a plain answer
        // If a safety classifier declines a turn, retry it on a suitable fallback model (not offered for Haiku).
        if model != "claude-haiku-5-5" { b["fallbacks"] = "default" }
        if fastMode && model == "claude-opus-5-5" {
            b["speed"] = "fast"
        }
        return .object(b)
    }

    /// Checks an API key by listing the models, which costs nothing. Returns a sentence for the player.
    static func checkKey(_ key: String) async -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=1")!)
        request.timeoutInterval = 15
        request.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: return "The key works."
            case 401: return "Anthropic didn't accept that key. Check it was copied in full."
            case 403: return "That key isn't allowed to use the API. Check its permissions at console.anthropic.com."
            case let code: return "Anthropic answered with an error (\(code)). Try again in a moment."
            }
        } catch {
            return "Couldn't reach Anthropic: \(error.localizedDescription)"
        }
    }

    /// Sends one request and streams the reply. `onText` gets each narration text delta as it arrives.
    func stream(system: JSON, messages: [JSON], tools: JSON, maxTokens: Int = 32000,
                onText: @escaping @MainActor (String) -> Void) async throws -> Reply {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if model != "claude-haiku-5-5" {
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSON.encoder.encode(body(system: system, messages: messages, tools: tools, maxTokens: maxTokens))

        // Retry overloads/rate limits a couple of times, but only before any output has arrived.
        var attempt = 0
        while true {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 {
                return try await readStream(bytes, onText: onText)
            }
            var raw = Data()
            for try await byte in bytes { raw.append(byte) }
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

    private func readStream(_ bytes: URLSession.AsyncBytes,
                            onText: @escaping @MainActor (String) -> Void) async throws -> Reply {
        var blocks: [Int: [String: JSON]] = [:]
        var textBuffers: [Int: String] = [:]
        var thinkingBuffers: [Int: String] = [:]
        var jsonBuffers: [Int: String] = [:]
        var reply = Reply(content: [])

        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let event = JSON.parse(payload), let type = event["type"]?.stringValue else { continue }

            switch type {
            case "message_start":
                reply.model = event["message"]?["model"]?.stringValue
                reply.inputTokens = Reply.tokens(event["message"]?["usage"])
            case "content_block_start":
                guard let i = event["index"].flatMap(Self.int), let block = event["content_block"]?.objectValue else { break }
                blocks[i] = block
            case "content_block_delta":
                guard let i = event["index"].flatMap(Self.int), let delta = event["delta"] else { break }
                switch delta["type"]?.stringValue {
                case "text_delta":
                    let t = delta["text"]?.stringValue ?? ""
                    textBuffers[i, default: ""] += t
                    await onText(t)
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
                guard let i = event["index"].flatMap(Self.int), var block = blocks[i] else { break }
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
        }
        reply.content = blocks.keys.sorted().compactMap { blocks[$0].map(JSON.object) }
        return reply
    }

    fileprivate static func int(_ j: JSON) -> Int? { if case .number(let n) = j { return Int(n) }; return nil }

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
