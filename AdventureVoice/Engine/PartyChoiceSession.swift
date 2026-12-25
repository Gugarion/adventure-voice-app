import Foundation

// MARK: Party choice (the rules are in Core/PartyChoice.swift)

extension GameSession {
    /// After a DM turn with shared options at a table with two or more players here, everyone votes on what
    /// the party does instead of the first player to answer deciding for all.
    /// In spotlight mode it's the spotlight player's call: the others lean, react, add an option, and can help or
    /// hinder. If that player isn't here to make it (away, on their own time, or gone from the table), everyone
    /// votes; one who isn't back yet since the story was opened still gets the call. A Snap turn (split-second) and
    /// a check-in have no table round at all.
    func startPartyChoice() {
        guard party.isMultiplayer, party.reaction == nil, !story.chapterComplete,
              let turn = latestDMTurn, let parsed = turn.parsed, parsed.offersTheTable,
              !PartyChoice.answered(since: messages) else { return }
        let decider: UUID?
        switch party.mode {
        case .narrative: decider = nil
        case .spotlight:
            decider = party.player(party.spotlightID).flatMap { $0.present || isAwaited($0.id) ? $0.id : nil }
        default: return
        }
        let voters = party.present.map(\.id)
        guard voters.count > 1 else { return }
        var choice = PartyChoice.start(turn: turn.id, options: parsed.options, voters: voters,
                                       limitMinutes: party.voteLimit, hidden: party.hiddenVotes, decider: decider)
        // Reactions left on these options before the vote opened come along into it.
        let stamp = OptionReactions.stamp(parsed.options.map { (letter: $0.letter, text: $0.text) })
        for (letter, taps) in party.optionReactions.take(turn: turn.id, stamp: stamp) where choice.option(letter) != nil {
            choice.reactions[letter] = taps
        }
        party.choice = choice
        saveParty()
        scheduleChoiceTimer()
    }

    /// Opening the story again: a round still open for the latest turn carries on (its time limit too);
    /// one left from an earlier turn is dropped.
    func resumePartyChoice() {
        guard let c = party.choice else { return }
        // A round opened again on a turn whose vote was already sent (a story stuck that way before) goes too.
        let sent = PartyChoice.answered(since: messages)
        guard c.turn == latestDMTurn?.id, party.mode.hasRounds, !sent else {
            updateParty { $0.choice = nil }
            if !sent { handBack(words(in: c), "The vote closed before this went. Send it again if it still fits:") }
            return
        }
        scheduleChoiceTimer()
        summarizeLongOptions()
    }

    /// Writers not heard from for a while are let go, so the dots and ghost row don't stay up when a phone went
    /// quiet (its app closed, or its "done" got lost on the way).
    func clearStaleWriting() {
        guard var c = party.choice, !c.writing.isEmpty else { return }
        let stale = TypingRules.stale(writing: c.writing, lastHeard: writingHeard, since: sessionOpened, now: Date())
        guard !stale.isEmpty else { return }
        c.writing.removeAll { stale.contains($0) }
        for id in stale { writingHeard[id] = nil }
        updateParty { $0.choice = c }
    }

    /// One player's vote, reaction, added option, stance or Meanwhile move, from any phone.
    func choose(_ typed: ChoiceAction, by id: UUID) {
        let action = typed.cleaned                       // a player's words never pass for the app's [[notes]]
        // Heard from while writing: the dots stay up (TypingRules); any other option move ends the writing.
        switch action {
        case .writing(true): writingHeard[id] = Date()
        case .writing(false), .add, .withdraw: writingHeard[id] = nil
        default: break
        }
        clearStaleWriting()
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
        // The action, not the round as it is now: a turn that fails puts the earlier round back, and this goes on it.
        keepParty { party in
            guard party.choice?.turn == c.turn else { return }
            if c.voters.contains(id), party.choice?.voters.contains(id) == false { party.choice?.voters.append(id) }
            party.choice?.apply(action, by: id)
        }
        if case .add = action { summarizeLongOptions() }
        switch action {
        case .writing, .react, .unvote, .withdraw: break     // nothing new for the DM: a vote that failed still waits
        default: held = false
        }
        settleWaiting()
    }

    /// Sums up each long option for its row, with the quick model and the same key as the story. The whole
    /// text is what the DM gets; until the summary is in (or if it can't be made), the row shows its opening.
    func summarizeLongOptions() {
        guard let c = party.choice, !settings.apiKey.isEmpty else { return }
        for o in c.options where o.needsSummary {
            let key = o.id + "|" + o.text
            guard !summarizing.contains(key) else { continue }
            summarizing.insert(key)
            let asker = settings.asker, text = o.text, id = o.id
            Task { [weak self] in
                let rules = DMInstructions("You write short button labels for the Adventure Together app. Reply with only the label.")
                let said = (try? await asker.answer(rules, ChoiceOption.summaryPrompt(text), maxReply: 100)) ?? ""
                guard let self else { return }
                self.summarizing.remove(key)
                guard let summary = ChoiceOption.cleanSummary(said), var now = self.party.choice else { return }
                if now.setSummary(summary, for: id, of: text) { self.updateParty { $0.choice = now } }
            }
        }
    }

    /// Closes the round once everyone here has voted, once a call's player has picked or isn't here to, or when the
    /// time limit runs out. Someone not back yet since the story was opened is waited for; in a call, only its
    /// player. Without `force`, only `settleWaiting` calls it.
    func settleChoice(force: Bool) {
        guard let c = party.choice, !isBusy, !closed else { return }
        let here = Set(party.present.map(\.id))
        let missed = (c.decider.map { [$0] } ?? c.voters).contains { c.votes[$0.uuidString] == nil && isAwaited($0) }
        guard force || (c.timeUp() && !here.isEmpty) || (!missed && c.isComplete(here: here)) else { return }
        closeChoice(c)
    }

    /// Who votes from the host's phone: the player whose turn it is here, unless they play from a phone of
    /// their own (they vote there); then the host.
    var choiceVoter: UUID? {
        if let a = party.active, playsHere(a.id) { return a.id }
        return party.hostID.flatMap { playsHere($0) ? $0 : nil }
    }

    /// The open round as this phone may show it: a hidden vote is hidden here too, also from the host. Someone whose
    /// own phone only dropped out sees their vote there, not here.
    var choiceShownHere: PartyChoice? {
        let reader = party.player(choiceVoter).flatMap { playsOnOwnPhone($0) ? nil : $0.id }
        return party.choice?.visible(to: reader)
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
        let gone = party.gone(from: c)
        if gone == nil, let w = c.winner(turns: turns, current: current) {
            let o = c.option(w)
            logEvent(.decided, player: o?.author, o?.text ?? "the DM's pick", detail: o?.letter ?? PartyChoice.dmPicks)
        }
        let roster = party
        let text = c.message(name: { roster.label(of: $0, in: c) }, turns: turns, current: current, gone: gone)
        // How it shows in the story, on every phone: kept with the index the message will have.
        let result = c.result(name: { roster.name(of: $0, in: c) }, turns: turns, current: current, gone: gone)
        let chapter = story.chapter, at = messages.count
        let actors = Array(Set(c.votes.keys.compactMap(UUID.init(uuidString:)) + c.meanwhile.keys.compactMap(UUID.init(uuidString:))
                               + c.assists.keys.compactMap(UUID.init(uuidString:))))
        // post() clears the round; if the turn fails, the party (and the round with it, every vote in) is put
        // back, and "Try again" (or coming back to the app) closes it again.
        post(text, actors: actors, carriesWaiting: true, clears: { $0.keepResult(result, chapter: chapter, message: at) },
             onFail: { [weak self] in
            guard let self else { return }
            guard self.party.choice != nil else {        // the others left meanwhile: there's no vote any more
                self.handBack(self.words(in: c), Self.voteClosed)
                return
            }
            self.retryFailed = { [weak self] in self?.settleChoice(force: true) }
        })
        // The spotlight ledger, once the round went (after post, so a failed turn doesn't count it twice). A call its
        // player never made doesn't count as their turn in it.
        if party.choice == nil, gone == nil, let d = c.decider { party.update(d) { $0.spotlights += 1 }; saveParty() }
    }

    /// The vote is open again after a turn that didn't work. If its time ran out meanwhile, someone sends it:
    /// nothing goes to the DM by itself after a failure or a cancel.
    func resumeChoiceTimer() {
        if let ends = party.choice?.ends, ends <= Date() { held = true } else { scheduleChoiceTimer() }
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
            self?.settleWaiting()
        }
    }
}
