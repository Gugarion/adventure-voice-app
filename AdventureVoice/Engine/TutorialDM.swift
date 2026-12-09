import Foundation

/// The tutorial's DM: answers from the turns written in advance (Core/TutorialStory.swift, Core/KingdomTutorial.swift)
/// instead of asking an AI service. It reads the whole conversation each time and replays the player's moves from
/// the opening, so it keeps nothing of its own and undo, step back and "new reply" work as in a real story. When a
/// scene saves something (the kingdom tutorial's realm, houses and looks), it first calls the real tools, which the
/// app runs as it would a real DM's, then tells the scene once their results are back.
struct TutorialDM: DMProvider {
    static let provider = "Tutorial"
    /// What the tutorial's settings give as the API key, so the session sends turns at all. It never leaves the phone.
    static let key = "tutorial"

    enum Job { case story, questions, review }
    var job: Job = .story
    var script: TutorialScript = TutorialStory.script
    /// The pause between pieces of a reply, so it streams in like a real DM's (none in tests).
    var pace: UInt64 = 30_000_000

    static let questionsNote = "[In the tutorial the DM can't answer questions. In a real story, ask anything and the DM answers without moving the story on.]"

    var info: DMModelInfo { DMModelInfo(provider: Self.provider, model: "scripted", contextLimit: 200_000, replyLimit: 32000) }

    func stream(_ request: DMRequest, onText: @escaping @MainActor (String) -> Void) async throws -> DMReply {
        let text: String
        switch job {
        case .questions:
            text = Self.questionsNote
        case .review:
            // Review everything, answered by the kingdom tutorial's reviewer from what the request shows.
            text = KingdomTutorial.review(Self.requestText(request))
        case .story:
            let reply = script.reply(after: Self.moves(request.messages))
            if !reply.tools.isEmpty, request.toolsAllowed, !Self.answersTools(request.messages) {
                let calls = reply.tools.enumerated().map { i, t in
                    DMPart.toolCall(DMToolCall(id: "tutorial-\(request.messages.count)-\(i)", name: t.name, input: t.input))
                }
                return DMReply(message: DMMessage(.dm, calls), stop: .toolUse)
            }
            text = reply.turn
        }
        for piece in Self.pieces(text) {
            try Task.checkCancellation()
            await onText(piece)
            if pace > 0 { try await Task.sleep(nanoseconds: pace) }
        }
        return DMReply(message: DMMessage(.dm, [.text(text)]), stop: .finished)
    }

    /// Whether the conversation ends with the results of the tools this DM just called: then it tells the scene.
    static func answersTools(_ messages: [DMMessage]) -> Bool {
        guard let last = messages.last, last.role == .table else { return false }
        return last.parts.contains { if case .toolResult = $0 { return true }; return false }
    }

    /// Everything a request says, for the scripted reviewer.
    static func requestText(_ request: DMRequest) -> String {
        request.messages.map(\.text).joined(separator: "\n")
    }

    /// The player's moves since the chapter began, oldest first: their own words in each message from the table.
    /// The app's hidden notes and chapter starts aren't moves.
    static func moves(_ messages: [DMMessage]) -> [String] {
        var moves: [String] = []
        for m in messages where m.role == .table {
            let said = m.parts.compactMap { part -> String? in
                if case .said(let t, _) = part { return t }
                return nil
            }
            if let move = said.last {
                moves.append(move)
            } else if m.text.hasPrefix("Begin Chapter") {
                moves = []
            }
        }
        return moves
    }

    /// A reply in a few words at a time, the way a real DM's streams in.
    static func pieces(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        var words = 0
        for ch in text {
            current.append(ch)
            if ch == " " || ch == "\n" {
                words += 1
                if words == 4 { out.append(current); current = ""; words = 0 }
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}

extension GameSession {
    /// This session plays the tutorial story with the scripted DM: no friends can join it and nothing is sent.
    var isTutorial: Bool { settings.dm.info.provider == TutorialDM.provider }

    /// What the latest entry means to a guided tour: a DM turn arrived, or the player sent a move (one of the
    /// options they were offered, or their own words).
    var tourEvent: TourEvent? {
        guard let last = entries.last else { return nil }
        if last.role == .dm { return .turnArrived }
        let offered = entries.last(where: { $0.role == .dm && $0.id < last.id })?.parsed?.options ?? []
        return TourRules.event(forMove: last.text, offered: offered)
    }
}
