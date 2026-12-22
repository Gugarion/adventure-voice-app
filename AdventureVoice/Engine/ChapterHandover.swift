import Foundation

/// What a new chapter takes over from the one before it, read from that chapter's saved conversation: the last
/// turns the DM told, word for word, and where they took place. Each chapter is its own conversation, so without
/// this the DM starts it from the story notes alone and loses who was standing where and what was just said.
/// GameSession.loadChapter freezes it with the world text (ContextBuilder.frozenWorld).
enum ChapterHandover {
    /// How many of the DM's last turns go over, when they fit the budget (ContextBuilder.Budget.lastScene).
    static let turns = 3

    struct Scene: Hashable {
        /// The story text of the last turns, oldest first: no options, scene lines or other markers.
        var texts: [String] = []
        /// The place on the latest scene line among them, as the DM wrote it.
        var place: String?
    }

    /// The end of a chapter. A turn split by a tool call is one turn, and an Apply now exchange isn't a turn.
    static func lastScene(of messages: [DMMessage]) -> Scene {
        var told: [String] = []
        var inTurn = false, applying = false
        for m in messages {
            if m.role == .table {
                if m.texts.isEmpty { continue }         // a tool round's results: the same turn goes on
                applying = ApplyNow.isRequest(m)
                inTurn = false
                continue
            }
            let text = m.texts.joined(separator: "\n")
            guard !applying, !text.isEmpty else { continue }
            if inTurn { told[told.count - 1] += "\n" + text } else { told.append(text) }
            inTurn = true
        }
        let last = told.suffix(turns).map(TurnParser.parse)
        return Scene(texts: last.map(\.body).filter { !$0.isEmpty }, place: last.compactMap { $0.scene?.place }.last)
    }
}
