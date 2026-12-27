import Foundation

/// The table's event log (TableLog): written as things happen, trimmed when the story steps back.
extension GameSession {
    func logEvent(_ kind: TableEvent.Kind, player: UUID?, _ text: String, detail: String? = nil, turn: Int? = nil) {
        let e = TableEvent(chapter: story.chapter, turn: turn ?? messages.count, kind: kind, player: player, text: text, detail: detail)
        store.saveEvents(TableLog.appending(e, to: store.events(for: story)), for: story)
        logVersion += 1
    }

    /// A player's move, with the option letter it picked from the latest DM turn, if any.
    func logMove(_ text: String, by player: UUID?, turn: Int? = nil) {
        guard !Self.isHiddenMove(text) else { return }
        var options: [TurnOption] = []
        if let turn = latestDMTurn?.parsed {
            if let p = player.flatMap({ party.player($0) }) {
                options = turn.options(for: [p.characterKey, p.character, p.name])
            } else {
                options = turn.options
            }
        }
        logEvent(.move, player: player, text, detail: TableLog.optionLetter(text, options: options), turn: turn)
    }

    /// The options of the DM turn that just finished, shared and each player's own.
    func logOptions() {
        guard let turn = latestDMTurn?.parsed else { return }
        if !turn.options.isEmpty { logEvent(.options, player: nil, TableLog.optionsText(turn.options)) }
        for block in turn.playerOptions {
            let who = party.players.first { [$0.characterKey, $0.character, $0.name].map { $0.lowercased() }.contains(block.key) }
            logEvent(.options, player: who?.id, TableLog.optionsText(block.options))
        }
    }

    /// A turn that failed takes its move out of the log again.
    func unlogTurn(from turn: Int) {
        store.saveEvents(TableLog.steppedBack(store.events(for: story), chapter: story.chapter, turn: turn), for: story)
        logVersion += 1
    }

    /// The story stepped back to `turn` messages into `chapter`: the events from then on go, and the undo is noted.
    func logUndo(to chapter: Int, turn: Int, label: String, reason: String?) {
        var log = TableLog.steppedBack(store.events(for: story), chapter: chapter, turn: turn)
        log = TableLog.appending(TableEvent(chapter: chapter, turn: turn, kind: .undo, player: party.hostID, text: label, detail: reason), to: log)
        store.saveEvents(log, for: story)
        logVersion += 1
    }
}
