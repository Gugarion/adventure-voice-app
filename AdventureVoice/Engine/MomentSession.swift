import Foundation

// MARK: Snap moments and Confessionals

extension GameSession {
    /// A Snap: the latest DM turn is a split-second moment for one player, so only they answer. One who isn't here
    /// holds nobody back (unless they just aren't back yet since the story was opened).
    var snapPlayer: UUID? {
        guard party.isMultiplayer, let last = entries.last, last.role == .dm, last.parsed?.snap == true else { return nil }
        guard let p = party.player(party.spotlightID) ?? party.active, p.present || isAwaited(p.id) else { return nil }
        return p.id
    }

    /// "What is Mara really thinking?" Told to the DM alone, never shown to the table; it feeds the
    /// character's arc and the chapter's recap.
    func confess(_ raw: String, by id: UUID?) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if TypedText.isOverLimit(text) { notice = TypedText.tooLong; return }
        let p = party.player(id) ?? party.players.first
        let who = p.map { $0.character.isEmpty ? $0.name : $0.character } ?? "The player's character"
        logEvent(.confessional, player: p?.id, text)
        tellDM("\(YourCallRules.confessional)\(p?.name ?? "the player"), for you alone: what \(who) is really thinking is \"\(text)\". Never reveal it directly; let it colour \(who)'s scenes, and use it for their arc.")
        if p.map({ playsHere($0.id) }) ?? true { notice = "The DM has it. Only the DM knows." }
    }

    /// This chapter's confessionals from one player, oldest first, so they can see what they told the DM.
    func confessionals(by id: UUID?) -> [String] {
        store.events(for: story).filter { $0.kind == .confessional && $0.chapter == story.chapter && $0.player == id }.map(\.text)
    }
}

// MARK: Together: reconciliation

extension GameSession {
    /// A reconciliation the story is waiting on: two moves clashed, and only those players answer.
    var pendingReconcile: (players: [PartyPlayer], text: String)? {
        guard party.isMultiplayer, let last = entries.last, last.role == .dm, let r = last.parsed?.reconcile else { return nil }
        let players = r.keys.compactMap { party.find($0) }
        return players.contains(where: \.present) ? (players, r.text) : nil      // with none of them here, the story goes on
    }

    /// The answers in so far to the clash on the DM's latest turn.
    var clashAnswers: [UUID: String] { answers(to: latestDMTurn?.parsed?.reconcile) }

    func answers(to clash: Reconciliation?) -> [UUID: String] {
        let ids = Set((clash?.keys ?? []).compactMap { party.find($0)?.id })
        return declarations.filter { ids.contains($0.key) }
    }

    /// The DM's new turn is in. An unsent answer to the clash before it (`answered`) isn't a move in the next round,
    /// and a move made before a new clash isn't an answer to that one. Their players get the words back.
    func returnClashMoves(answered: [UUID: String], turn: UUID? = nil) {
        for (id, move) in answered where declarations[id] == move {
            declarations[id] = nil
            giveBack(move, to: id, "The story moved on before this answer went. Send it again if it still fits:", turn: turn)
        }
        for (id, move) in clashAnswers {
            declarations[id] = nil
            giveBack(move, to: id, "You made this move before the clash. Send it again if it still fits:", turn: turn)
        }
    }

    /// One clashing player's answer. Once every one of them who is here has answered, they go to the DM together.
    func reconcileMove(_ text: String, by id: UUID) {
        guard let rc = pendingReconcile, rc.players.contains(where: { $0.id == id }) else { return }
        declarations[id] = text
        held = false
        logMove(text, by: id)
        let waiting = rc.players.filter { $0.present && declarations[$0.id] == nil }
        if let next = waiting.first(where: { playsHere($0.id) }) { party.activeID = next.id; saveParty() }
        settleWaiting()
    }

    /// Sends the clash's answers once everyone in it who is here has given one. While the DM is busy they wait
    /// for the end of that (`settleWaiting`).
    func settleReconcile(force: Bool = false) {
        guard let rc = pendingReconcile, !isBusy, !closed,
              rc.players.contains(where: { declarations[$0.id] != nil }),
              force || !rc.players.contains(where: { ($0.present || isAwaited($0.id)) && declarations[$0.id] == nil }),
              hasKey() else { return }
        let moves = rc.players.compactMap { p in declarations[p.id].map { (label: p.label, move: $0) } }
        let kept = declarations.filter { move in rc.players.contains { $0.id == move.key } }
        post(TogetherRules.reconcileMessage(moves, clash: rc.text), actors: Array(kept.keys), carriesWaiting: true,
             round: kept, onFail: { [weak self] in
            if self?.party.isMultiplayer == true { self?.retryFailed = { [weak self] in self?.settleReconcile(force: true) } }
        })
    }
}

// MARK: Table mood and the Crawl

extension GameSession {
    func setTableMood(_ on: Bool) { updateParty { $0.tableMood = on; if !on { $0.mood = [:] } } }

    /// An emoji on the DM's latest turn. Only a few per player count, so spamming does nothing.
    func moodReact(_ emoji: String, by id: UUID) {
        guard party.tableMood, party.player(id) != nil, !emoji.isEmpty, emoji.count <= 2 else { return }
        var list = party.mood[id.uuidString] ?? []
        guard list.count < Crawl.moodPerPlayer else { return }
        list.append(emoji)
        logEvent(.emoji, player: id, emoji, detail: "turn")
        updateParty { $0.mood[id.uuidString] = list }
    }

    /// The highlights of the chapter on the Play screen, for the card at its end here and on joined phones. They're
    /// asked for with every change on screen, so the log is read again only when it or the players changed.
    var chapterHighlights: [String] {
        let from = HighlightsSource(chapter: story.chapter, log: logVersion, players: party.players.map { [$0.id.uuidString, $0.name] })
        if let last = lastHighlights, last.from == from { return last.lines }
        let lines = ChapterPages.highlights(story.chapter, party: party, log: store.events(for: story), zero: sessionZero)
        lastHighlights = (from, lines)
        return lines
    }

    struct HighlightsSource: Equatable {
        let chapter: Int
        let log: Int
        let players: [[String]]
    }
}

// MARK: Table styles

extension GameSession {
    /// Proposes a new table style. In the lobby, or with only one player here, it changes at once; otherwise
    /// the players here vote, with no clock, and more than half decides.
    func proposeStyle(_ style: TableStyle, by id: UUID?) {
        guard style != party.style, party.styleVote == nil else { return }
        let voters = party.present.map(\.id)
        if inLobby || voters.count < 2 { applyStyle(style); return }
        var vote = SkipVote(voters: voters)
        if let id, voters.contains(id) { vote.votes[id.uuidString] = true }
        updateParty { $0.styleVote = vote; $0.proposedStyle = style }
        settleStyleVote()
    }

    func voteStyle(_ id: UUID, _ yes: Bool) {
        guard var v = party.styleVote, v.voters.contains(id) else { return }
        v.votes[id.uuidString] = yes
        logEvent(.vote, player: id, "style", detail: yes ? "yes" : "no")
        updateParty { $0.styleVote = v }
        settleStyleVote()
    }

    /// Decides the style vote once more than half agree or disagree, everyone has voted, or the host decides now.
    func settleStyleVote(now: Bool = false) {
        guard var v = party.styleVote, let style = party.proposedStyle else { return }
        let here = Set(party.present.map(\.id))
        v.voters = v.voters.filter { here.contains($0) }
        guard let yes = v.outcome(timeUp: now) else { updateParty { $0.styleVote = v }; return }
        updateParty { $0.styleVote = nil; $0.proposedStyle = nil }
        if yes { applyStyle(style) } else { notice = "The table kept the \(party.style.label) style." }
    }

    private func applyStyle(_ style: TableStyle) {
        updateParty { p in
            p.style = style
            if p.isMultiplayer { p.notes.append("The table switched to the \(style.label) style.") }
        }
        notice = "Table style: \(style.label)."
    }
}
