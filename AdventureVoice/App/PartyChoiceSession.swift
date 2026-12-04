import Foundation

// MARK: Party choice (the rules are in Core/PartyChoice.swift)

extension GameSession {
    /// After a DM turn with shared options at a table with two or more players here, everyone votes on what
    /// the party does instead of the first player to answer deciding for all.
    /// In spotlight mode it's the spotlight player's call: the others lean, react, add an option, and can help or
    /// hinder. A Snap turn (split-second) and a check-in have no table round at all.
    func startPartyChoice() {
        guard party.isMultiplayer, party.reaction == nil, !story.chapterComplete,
              let turn = latestDMTurn, let parsed = turn.parsed, !parsed.options.isEmpty, parsed.playerOptions.isEmpty,
              parsed.yourCall == nil, !parsed.snap, parsed.reconcile == nil,
              !PartyChoice.answered(since: messages) else { return }
        let decider: UUID?
        switch party.mode {
        case .narrative: decider = nil
        case .spotlight:
            guard let s = party.spotlightID, party.player(s) != nil else { return }
            decider = s
        default: return
        }
        let voters = party.present.map(\.id)
        guard voters.count > 1 else { return }
        party.choice = PartyChoice.start(turn: turn.id, options: parsed.options, voters: voters,
                                         limitMinutes: party.voteLimit, hidden: party.hiddenVotes, decider: decider)
        saveParty()
        scheduleChoiceTimer()
    }

    /// Opening the story again: a round still open for the latest turn carries on (its time limit too);
    /// one left from an earlier turn is dropped.
    func resumePartyChoice() {
        guard let c = party.choice else { return }
        // A round opened again on a turn whose vote was already sent (a story stuck that way before) goes too.
        guard c.turn == latestDMTurn?.id, party.mode.hasRounds, !PartyChoice.answered(since: messages) else {
            updateParty { $0.choice = nil }
            return
        }
        scheduleChoiceTimer()
        settleChoice()
    }

    /// One player's vote, reaction, added option, stance or Meanwhile move, from any phone.
    func choose(_ action: ChoiceAction, by id: UUID) {
        guard var c = party.choice, let p = party.player(id) else { return }
        // A player who came back after it opened gets a vote too.
        if p.present || c.decider == id, !c.voters.contains(id) { c.voters.append(id) }
        guard c.voters.contains(id), c.apply(action, by: id) else {
            if c != party.choice { updateParty { $0.choice = c } }
            return
        }
        switch action {
        case .vote(let option):
            logEvent(.vote, player: id, "choice", detail: c.option(option)?.letter ?? "DM picks")
        case .add(let text):
            logEvent(.added, player: id, text, detail: c.added(by: id)?.letter)
        case .stance(let s):
            logEvent(.stance, player: id, s.label)
        case .meanwhile(let text) where !text.isEmpty:
            logEvent(.meanwhile, player: id, text)
        case .react(let option, let emoji):
            logEvent(.emoji, player: id, emoji, detail: c.option(option)?.letter)
        case .assist(let help, let text) where !text.isEmpty:
            logEvent(.assist, player: id, text, detail: help ? "help" : "hinder")
        case .claim:
            logEvent(.claim, player: id, "my call")
            notice = "\(p.name) says this one is their call."
        case .weighIn:
            logEvent(.claim, player: id, "all weigh in")
            notice = "\(p.name) asked for the whole table to weigh in."
        default:
            break
        }
        updateParty { $0.choice = c }
        settleChoice()
    }

    /// Closes the round once everyone here has voted, or when the time limit runs out.
    func settleChoice(force: Bool = false) {
        guard let c = party.choice, !isBusy else { return }
        let here = Set(party.present.map(\.id))
        guard force || c.isComplete(here: here) || c.timeUp() else { return }
        closeChoice(c)
    }

    /// Who votes from the host's phone: the player whose turn it is here, unless they play from a phone of
    /// their own (they vote there); then the host.
    var choiceVoter: UUID? {
        if let a = party.active, playsHere(a.id) { return a.id }
        return party.hostID.flatMap { playsHere($0) ? $0 : nil }
    }

    /// Whether a player votes and answers from this phone (the host's), rather than from a phone of their own.
    func playsHere(_ id: UUID) -> Bool {
        party.player(id).map { !table.hasPhone($0.id) && $0.deviceID == nil } ?? false
    }

    /// The host's "Go on without them": the round closes with the votes that are in.
    func goOnWithoutThem() { settleChoice(force: true) }

    private func closeChoice(_ c: PartyChoice) {
        choiceTimer?.cancel()
        choiceTimer = nil
        let turns = Dictionary(party.players.map { ($0.id, $0.turns) }, uniquingKeysWith: { a, _ in a })
        let current = party.activeID                       // the player whose turn it is breaks a tie
        if let w = c.winner(turns: turns, current: current) {
            let o = c.option(w)
            logEvent(.decided, player: o?.author, o?.text ?? "the DM's pick", detail: o?.letter ?? PartyChoice.dmPicks)
        }
        let roster = party
        let text = c.message(name: { roster.player($0)?.label ?? "A player" }, turns: turns, current: current)
        let actors = Array(Set(c.votes.keys.compactMap(UUID.init(uuidString:)) + c.meanwhile.keys.compactMap(UUID.init(uuidString:))
                               + c.assists.keys.compactMap(UUID.init(uuidString:))))
        if let d = c.decider { party.update(d) { $0.spotlights += 1 } }     // the spotlight ledger
        // post() clears the round; if the turn fails, the party (and the round with it) is put back.
        post(text, actors: actors, onFail: { [weak self] in self?.scheduleChoiceTimer() })
    }

    func scheduleChoiceTimer() {
        choiceTimer?.cancel()
        choiceTimer = nil
        guard let ends = party.choice?.ends else { return }
        let wait = max(0, ends.timeIntervalSinceNow)
        choiceTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.choiceTimer = nil
            self?.settleChoice()
        }
    }

    /// What the transcript shows for a closed round: the votes and what the party attempts. Meanwhile moves,
    /// Help or Hinder lines and reactions stay between each player and the DM.
    nonisolated static func choicePublicView(_ text: String) -> String {
        let hidden = ["Meanwhile moves", "Table reactions", "Help or hinder"]
        let shown = text.split(separator: "\n").map(String.init)
            .filter { line in !hidden.contains(where: line.hasPrefix) && !line.contains("Write them as reluctant") }
            .map { $0.replacingOccurrences(of: "[[party choice]] ", with: "")
                     .replacingOccurrences(of: ", the quietest player's pick", with: "")
                     .replacingOccurrences(of: ", with the table weighing in", with: "") }
        return shown.joined(separator: " ")
    }
}
