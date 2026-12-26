import Foundation

/// What a new chapter takes over from the one before it, read from that chapter's saved conversation: the last
/// turns the DM told, word for word, and where they took place. Each chapter is its own conversation, so without
/// this the DM starts it from the story notes alone and loses who was standing where and what was just said.
/// GameSession.loadChapter freezes it with the world text (ContextBuilder.frozenWorld).
enum ChapterHandover {
    /// How many of the DM's last turns go over, when they fit the budget (ContextBuilder.Budget.lastScene).
    static let turns = 3

    struct Scene: Hashable {
        /// The story text of the last turns, oldest first, with its {speaker|mood} tags: they say whose line it
        /// is. No options, scene lines or other markers.
        var texts: [String] = []
        /// The place on the latest scene line among them, as the DM wrote it.
        var place: String?
    }

    /// The end of a chapter. A turn split by a tool call is one turn. Session zero (`setup`), Apply now exchanges
    /// and replies wholly out of character aren't part of the story.
    static func lastScene(of messages: [DMMessage], setup: SessionZero.State = .none) -> Scene {
        var told: [String] = []
        var inTurn = false, applying = false
        for (i, m) in messages.enumerated() {
            if m.role == .table {
                if m.texts.isEmpty { continue }         // a tool round's results: the same turn goes on
                applying = ApplyNow.isRequest(m)
                inTurn = false
                continue
            }
            let parts = m.parts.enumerated().compactMap { j, part -> String? in
                guard case .text(let t) = part, !SessionZero.isSetup(message: i, part: j, in: setup) else { return nil }
                return t
            }
            let text = parts.dropFirst().reduce(parts.first ?? "") { ChoiceList.joined($0, $1) }
            guard !applying, !text.isEmpty else { continue }
            if inTurn { told[told.count - 1] = ChoiceList.joined(told[told.count - 1], text) } else { told.append(text) }
            inTurn = true
        }
        let last = told.filter { !isOutOfCharacter($0) }.suffix(turns)
        return Scene(texts: last.map(storyText).filter { !$0.isEmpty },
                     place: last.compactMap { TurnParser.parse($0).scene?.place }.last)
    }

    /// Whether the whole reply is one [out-of-character] block.
    static func isOutOfCharacter(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("["), t.hasSuffix("]") else { return false }
        return TurnParser.withoutOutOfCharacterBrackets(t) == String(t.dropFirst().dropLast())
    }

    /// A turn as the DM wrote it, without its options and markers. What a clash or a check-in tells stays, and so
    /// does a question to a player, without its answers.
    private static func storyText(_ turn: String) -> String {
        var kept: [String] = []
        var inCall = false
        for told in TurnAsides(ApplyNow.withoutChoices(turn)).lines {
            defer {
                if let question = told.question, !question.text.isEmpty {
                    let who = question.players.joined(separator: ", ")
                    kept.append(question.isPrivate ? "(Asked \(who) in private: \(question.text))" : question.text)
                }
            }
            if told.isOnlyAside { continue }
            let line = StoryText.stripTags(told.text).trimmingCharacters(in: .whitespaces)
            if let call = YourCallRules.marker(line) {
                inCall = true
                if !call.text.isEmpty { kept.append(call.text) }
            } else if let clash = TogetherRules.reconcileMarker(line) {
                if !clash.text.isEmpty { kept.append(clash.text) }
            } else if inCall, OptionLine.match(line) != nil {
                continue                                // the check-in's own choices
            } else if TurnParser.isSnapMarker(line) || LobbyRules.isInterviewsMarker(line)
                        || TogetherRules.clockMarker(line) != nil || FateCheck.stakesMarker(line) != nil
                        || TurnParser.parseScene(line) != nil {
                continue
            } else {
                kept.append(told.text)
            }
        }
        return kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
