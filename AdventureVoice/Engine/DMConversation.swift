import Foundation

// MARK: The conversation with the DM, in a shape no AI company owns
//
// Everything the app says to the DM and everything the DM says back is kept in these types. A provider's
// adapter (ClaudeClient.swift is the first) turns them into its own wire format and back, so nothing else in
// the app needs to know which company runs the DM. Chapters are saved in this shape (StoryStore).

/// One message of the conversation: from the table (the players and the app) or from the DM.
struct DMMessage: Codable, Hashable {
    enum Role: String, Codable { case table, dm }

    var role: Role
    var parts: [DMPart]

    init(_ role: Role, _ parts: [DMPart]) {
        self.role = role
        self.parts = parts
    }

    /// A message from the table holding one piece of the app's own text.
    static func table(_ text: String) -> DMMessage { DMMessage(.table, [.text(text)]) }

    /// The words in it, in order: the app's text, and what players said as they read on screen ("Name: words").
    var texts: [String] {
        parts.compactMap { part in
            switch part {
            case .text(let t): return t
            case .said(let t, let name): return name.map { "\($0): \(t)" } ?? t
            default: return nil
            }
        }
    }

    /// All its words run together, for a quick answer.
    var text: String { texts.joined() }

    var toolCalls: [DMToolCall] {
        parts.compactMap { if case .toolCall(let c) = $0 { return c }; return nil }
    }

    /// Whether the DM wrote anything players read in it.
    var hasNarration: Bool {
        role == .dm && texts.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// One piece of a message.
enum DMPart: Hashable {
    /// The app's own words: notes, headers, chapter starts, and everything the DM writes.
    case text(String)
    /// A player's own words (typed or said), and who said them as the table knows them ("Mira (Kit)"), or nil
    /// in a story with one player. The DM is told these are only that character's words or action.
    case said(String, by: String?)
    case picture(DMPicture)
    case toolCall(DMToolCall)
    case toolResult(DMToolResult)
    /// A piece only one provider understands (its reasoning, a marker it needs back), sent back unchanged to
    /// that provider and left out for any other.
    case kept(DMKeptPart)
}

/// A picture in a message, such as a photo to describe.
struct DMPicture: Codable, Hashable {
    var data: Data
    var mediaType = "image/jpeg"
}

/// The DM asking the app to run one of its tools.
struct DMToolCall: Codable, Hashable {
    var id: String
    var name: String
    var input: JSON
}

/// What a tool call did, given back to the DM.
struct DMToolResult: Codable, Hashable {
    var callID: String
    var text: String
    var isError = false
}

/// A provider's own piece of a reply, kept as it came.
struct DMKeptPart: Codable, Hashable {
    var provider: String
    var data: JSON
}

/// The standing instructions: the app's rules, the framework, the bible. Each section says whether it stays the
/// same for a long time, so a provider that can reuse earlier work (a prompt cache) knows where to.
struct DMInstructions: Hashable {
    enum Reuse: String, Hashable { case none, minutes, hour }

    struct Section: Hashable {
        var text: String
        var reuse: Reuse = .none
    }

    var sections: [Section]

    init(_ sections: [Section]) { self.sections = sections }
    init(_ text: String) { self.sections = [Section(text: text)] }

    static let none = DMInstructions([])

    /// A story's instructions: the rules it needs (DMRules), then the universe (if any), then the story bible as
    /// of the chapter's start. Mid-chapter only the rules can change, when the first friend joins or the last
    /// one leaves, so every turn can reuse it for an hour.
    static func story(rules: String, universe: String?, bible: String) -> DMInstructions {
        let bibleText = bible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "# Story bible\n\n(empty: this is a brand-new story, so run session zero)"
            : "# Story bible (as of the start of this chapter)\n\n" + bible
        var sections = [Section(text: rules)]
        if let universe { sections.append(Section(text: universe)) }
        sections.append(Section(text: bibleText, reuse: .hour))
        return DMInstructions(sections)
    }
}

/// A tool the DM may call: its name, what it's for, and the JSON Schema of what it takes.
struct DMToolSpec: Hashable {
    var name: String
    var description: String
    var schema: JSON
    /// Its input is long and worth streaming as it's written (sections of the bible).
    var streamsInput = false
}

/// One request to the DM.
struct DMRequest {
    var instructions: DMInstructions
    var messages: [DMMessage]
    var tools: [DMToolSpec] = []
    /// False: the DM may not call a tool this time (it has to write the turn).
    var toolsAllowed = true
    var maxReply = 32000
    /// Context for this turn only, never kept in the conversation (the table rules): it goes once, right after
    /// the parts of the turn's opening message, `messages[turnStart]`. On a turn's first request that is the
    /// very end of the request. On its tool rounds it stays where the DM read it, unchanged, because a provider
    /// may check that nothing it already read has changed (Claude does, for its hidden reasoning).
    var standing: [DMPart] = []
    /// Where this turn begins: the index of the message that opened it. Messages before it are earlier turns,
    /// which were read with their own standing block; a provider that ties its replies' reasoning to exactly
    /// what it read leaves that reasoning out for them (ClaudeWire).
    var turnStart: Int? = nil

    /// The messages as a provider sends them: the standing block placed after the turn's opening message.
    var sent: [DMMessage] {
        guard !standing.isEmpty, let i = turnStart, messages.indices.contains(i) else { return messages }
        var out = messages
        out[i].parts += standing
        return out
    }
}

/// Why a reply ended.
enum DMStop: Hashable {
    case finished
    case toolUse
    case cutOff            // it ran out of room mid-reply
    case refused           // the provider declined to write it
    case other(String)
}

/// What one request brought back.
struct DMReply {
    /// The DM's message, ready to be added to the conversation as it is.
    var message: DMMessage
    var stop: DMStop
    /// Tool calls whose input arrived broken.
    var invalidToolCalls: Set<String> = []
    /// How full the conversation is, in the provider's tokens, when it says.
    var conversationSize: Int?
    var model: String?

    var text: String { message.text }
}

/// Which model a provider runs and how much it takes.
struct DMModelInfo: Hashable {
    var provider: String           // "Anthropic"
    var model: String              // the model's id
    var contextLimit: Int          // tokens of conversation it reads at most
    var replyLimit: Int            // tokens it writes at most in one reply
}

/// Anything that can play the DM: a company's model behind an adapter, or a scripted one in the tests.
protocol DMProvider {
    var info: DMModelInfo { get }
    /// Sends one request and streams the reply. `onText` gets each piece of the DM's text as it arrives.
    func stream(_ request: DMRequest, onText: @escaping @MainActor (String) -> Void) async throws -> DMReply
}

extension DMProvider {
    /// A plain answer with no tools, for the quick jobs (questions, checks, labels).
    func answer(_ instructions: DMInstructions, _ messages: [DMMessage], maxReply: Int = 1500) async throws -> String {
        try await stream(DMRequest(instructions: instructions, messages: messages, maxReply: maxReply)) { _ in }.text
    }

    func answer(_ instructions: DMInstructions, _ prompt: String, maxReply: Int = 1500) async throws -> String {
        try await answer(instructions, [.table(prompt)], maxReply: maxReply)
    }
}

// MARK: Saving

extension DMPart: Codable {
    private enum Kind: String, Codable { case text, said, picture, toolCall, toolResult, kept }
    private enum Keys: String, CodingKey { case kind, text, by, picture, call, result, kept }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(Kind.self, forKey: .kind) {
        case .text: self = .text(try c.decode(String.self, forKey: .text))
        case .said: self = .said(try c.decode(String.self, forKey: .text), by: try c.decodeIfPresent(String.self, forKey: .by))
        case .picture: self = .picture(try c.decode(DMPicture.self, forKey: .picture))
        case .toolCall: self = .toolCall(try c.decode(DMToolCall.self, forKey: .call))
        case .toolResult: self = .toolResult(try c.decode(DMToolResult.self, forKey: .result))
        case .kept: self = .kept(try c.decode(DMKeptPart.self, forKey: .kept))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .text(let t):
            try c.encode(Kind.text, forKey: .kind); try c.encode(t, forKey: .text)
        case .said(let t, let by):
            try c.encode(Kind.said, forKey: .kind); try c.encode(t, forKey: .text); try c.encodeIfPresent(by, forKey: .by)
        case .picture(let p):
            try c.encode(Kind.picture, forKey: .kind); try c.encode(p, forKey: .picture)
        case .toolCall(let call):
            try c.encode(Kind.toolCall, forKey: .kind); try c.encode(call, forKey: .call)
        case .toolResult(let r):
            try c.encode(Kind.toolResult, forKey: .kind); try c.encode(r, forKey: .result)
        case .kept(let k):
            try c.encode(Kind.kept, forKey: .kind); try c.encode(k, forKey: .kept)
        }
    }
}
