import Foundation

// MARK: Apply now: what is waiting for the DM goes at once, out of turn (the rules are in Core/ApplyNow.swift)

extension GameSession {
    /// Something is waiting for the DM: a player's correction, a change from the host, or new table rules.
    var waitingForDM: Bool { !party.corrections.isEmpty || !hostNotes.isEmpty || rulesWaiting }

    /// Why the host can't use Apply now right now, or nil when they can. Only the host's phone runs a session, and
    /// no move from another phone sends it (TableMoveRules has none), so it spends only the host's own DM use.
    var applyNowBlocked: String? {
        ApplyNow.unavailable(waiting: waitingForDM,
                             busy: phase == .thinking || phase == .speaking || turnRunning || undoProposal != nil,
                             hasKey: !settings.apiKey.isEmpty, started: !inLobby && latestDMTurn != nil,
                             chapterEnded: story.chapterComplete)
    }

    /// Sends everything waiting to the DM in one out-of-turn message. Its answer shows as a small note under the
    /// latest turn, and replaces that turn's options (and clears the votes on them) only if it gave new ones. It is
    /// not a move: no fate check, no turn counted for the usage meter or a player, no picture. If it fails, nothing
    /// is lost: the waiting items, the options and the votes stay as they were, and the error shows as usual.
    func applyNow() {
        guard applyNowBlocked == nil, !closed, !outdated else { return }
        keepWaitingWords()
        cancelPendingSend()
        cancelAutoListen()
        listener.stop()
        error = nil
        // Undo right after it puts back the options before it and the waiting items with them.
        var saved = makeRestorePoint(text: ApplyNow.tag, speaker: nil, actors: [], hostNotes: hostNotes)
        saved.point.label = "Apply now"
        saved.point.rulesWaiting = rulesWaiting ? true : nil
        let before = takeSnapshot()
        var t = TurnOnItsWay(id: saved.point.id, chapter: story.chapter, count: messages.count,
                             last: messages.last.map { RewindRules.digest($0) }, opening: "", story: story, party: party)
        t.applyNow = true
        t.frameworkNotes = before.frameworkNotes
        t.hostNotes = hostNotes
        t.typedNotes = saved.point.typedNotes ?? []
        t.rulesWaiting = rulesWaiting
        t.held = held
        let hostBlock: [DMPart] = hostNotes.isEmpty ? [] : [.text(
            "[[host note]] The host of this game, speaking out of game, asks for these changes:\n"
            + hostNotes.map { "- " + $0 }.joined(separator: "\n"))]
        let corrections: [DMPart] = StorySoFar.dmNote(party.corrections).map { [.text($0)] } ?? []
        let message = DMMessage(.table, [.text(ApplyNow.dmNote(rulesChanged: rulesWaiting))] + hostBlock + corrections)
        t.opening = RewindRules.digest(message)
        guard begin(t, saved) else {
            settle { putBack(t) }
            error = Self.notSaved
            return
        }
        hostNotes = []
        store.saveHostNotes([], for: story)
        updateParty { $0.corrections = [] }
        rulesWaiting = false
        messages.append(message)
        turnFromHost = true
        let table = party.isMultiplayer
        turnRunning = true
        turnTask = Task { await runApply(t, table: table) }
    }

    private func runApply(_ t: TurnOnItsWay, table: Bool) async {
        let endBackground = platform.beginBackgroundTime("Apply now")
        defer { endBackground() }
        phase = .thinking
        let started = Date()
        var firstWords: Date?
        do {
            // The answer isn't narration: it isn't streamed onto the screen or to the voices.
            messages = try await TurnEngine(provider: settings.dm).run(
                instructions: instructions(table: table), messages: messages,
                tools: DMTools.tools(multiplayer: table), requireNarration: true,
                standing: standingBlock(telling: false),
                onText: { _ in if firstWords == nil { firstWords = Date() } },
                onReply: { reply in if let used = reply.conversationSize { story.contextTokens = used } },
                runTool: { call, invalid, truncated in runTool(call, invalid: invalid, truncated: truncated, for: t) },
                onMessages: { messages = $0 },
                onToolRound: { saveToolRound(of: t) })
            guard isStillWaiting(for: t) else { cameTooLate(); return }
            // A DM call, so the stats count it like any reply; the usage meter counts only turns.
            recordTurn(started: started, firstWords: firstWords, outcome: .ok)
            store.saveMessages(messages, for: story, chapter: story.chapter)
            phase = .idle
            turnRunning = false
            settle { land(onItsWay ?? t) }
            settleWaiting()
        } catch {
            guard isStillWaiting(for: t) else { cameTooLate(); return }
            recordTurn(started: started, firstWords: firstWords, outcome: StatsOutcome.of(error))
            phase = .idle
            turnRunning = false
            settle { putBack(onItsWay ?? t) }
            store.sweepRestorePoints(keeping: nil, for: story)
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !cancelled { self.error = error.localizedDescription }
            if cancelled {
                settleWaiting()
            } else {                                    // sending more now would only fail again
                dropSkip()
                retryFailed = { [weak self] in                         // what's waiting goes after it
                    guard let self else { return }
                    if self.phase == .speaking { self.stopReading() }
                    if self.applyNowBlocked == nil { self.applyNow() } else { self.settleWaiting() }
                }
                turnFailed = true
            }
        }
    }

    /// The latest turn's options were replaced: an open round takes the new ones and everyone votes again (the rule
    /// for a new option); a round that no longer fits (each player now has their own options) closes; and a turn
    /// that now has shared options opens one. Reactions on options that are gone are dropped.
    func choicesReplaced(by turnID: UUID) {
        if let c = party.choice, let turn = latestDMTurn, c.turn == turn.id {
            if let parsed = turn.parsed, parsed.options.count == 3, parsed.playerOptions.isEmpty {
                updateParty { $0.choice = c.replacingDMOptions(parsed.options) }
            } else {
                choiceTimer?.cancel()
                choiceTimer = nil
                updateParty { $0.choice = nil }
                handBack(words(in: c), Self.voteClosed, turn: turnID)
            }
        } else {
            startPartyChoice()
        }
        tidyOptionReactions()
        logOptions()
    }
}
