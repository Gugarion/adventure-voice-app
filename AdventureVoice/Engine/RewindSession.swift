import Foundation

// MARK: Undo: step the story back to just before a move (always linear, no branches, no redo)

extension GameSession {
    /// What goes to the DM for players on their own time; their moves are in the party.
    nonisolated static let ownTimeRound = "The players on their own time have moved."

    /// Messages that aren't a player's own words, so they aren't given back in the text box when undone.
    nonisolated static func isHiddenMove(_ text: String) -> Bool {
        ["[[", "Begin Chapter", "Moves this round:", "Plans for ", "Montage lines for ", "Reconciliation", ownTimeRound,
         "Everyone has reacted."]
            .contains { text.hasPrefix($0) }
    }

    func refreshRewind() {
        rewindList = store.rewindEntries(for: story).map { var e = $0; e.label = RewindRules.shown(e.label); return e }
    }

    var canUndo: Bool { !rewindList.isEmpty && phase != .thinking && !turnRunning && undoProposal == nil }

    /// The state just before a move, taken as it goes to the DM. The first chapter's opening has none.
    func makeRestorePoint(text: String, speaker: PartyPlayer?, actors: [UUID], hostNotes notes: [String],
                          words: String? = nil)
        -> (point: RestorePoint, bible: String, universeBible: String?) {
        var meta = story
        var count = messages.count
        var last = messages.last.map { RewindRules.digest($0) }
        var label = RewindRules.label(text, speaker: speaker?.label)
        if text.hasPrefix("Begin Chapter") && messages.isEmpty && story.chapter > 1 {
            // Stepping back before a chapter's opening returns to the end of the chapter before.
            meta.chapter -= 1
            meta.chapterComplete = true
            let before = store.messages(for: story, chapter: meta.chapter)
            count = before.count
            last = before.last.map { RewindRules.digest($0) }
            label = "Start of chapter \(story.chapter)"
        }
        let bible = store.bible(for: story)
        let universe = store.universe(story.universeID).map { store.universeBible($0) }
        let base = store.universe(story.universeID).flatMap { store.baseNotes(for: story, in: $0) }
        let point = RestorePoint(label: label, move: Self.isHiddenMove(text) ? nil : text, speakerID: speaker?.id, actors: actors,
                                 sent: text, story: meta, messageCount: count, lastMessage: last,
                                 bible: RewindRules.digest(bible), universeBible: universe.map { RewindRules.digest($0) },
                                 baseNotes: base.map { RewindRules.digest($0) },
                                 party: party, guide: visualGuide, world: world, pronunciations: pronunciations,
                                 illustrations: illustrations, hostNotes: notes,
                                 typedNotes: typedNotes.filter(notes.contains), words: words)
        return (point, bible, universe)
    }

    /// Players playing from their own phones (nearby or over iCloud), who are asked before their turns are undone.
    var onOwnPhones: Set<UUID> {
        Set(party.players.filter { $0.id != party.hostID && (table.hasPhone($0.id) || $0.deviceID != nil) }.map(\.id))
    }

    /// A turn that carried one player's move from a phone of their own, also if that phone has gone since.
    private func cameFromAway(_ p: RestorePoint) -> Bool {
        guard let id = p.speakerID ?? p.actors.first, id != party.hostID else { return false }
        return p.away == true || onOwnPhones.contains(id)
    }

    /// Steps back to before a move. Players whose turns it takes back, on their own phones, are asked first,
    /// with no clock; over only the host's own turns it goes ahead at once.
    /// `redo`: the same move goes to the DM again for a new reply, instead of being given back.
    /// `reason`: why, if the host said; the DM gets it as feedback.
    /// `by`: a player taking back their own move; the host is asked too, and the player counts as agreeing.
    func requestUndo(to id: UUID, redo: Bool = false, reason: String = "", by player: UUID? = nil) {
        guard canUndo, let i = rewindList.firstIndex(where: { $0.id == id }) else { return }
        if redo, !hasKey() { return }               // before anyone is asked
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let actors = rewindList[i...].map { e -> [UUID] in
            guard let p = store.restorePoint(e.id, for: story)?.point else { return [] }
            return [p.speakerID].compactMap { $0 } + p.actors
        }
        var asking = RewindRules.playersToAsk(actors, host: party.hostID, onOwnPhone: onOwnPhones)
        var agreed: [UUID] = []
        if let player {
            if let host = party.hostID, host != player, !asking.contains(host) { asking.append(host) }
            if asking.contains(player) { agreed.append(player) }
        }
        var proposal = UndoProposal(pointID: id, label: "before \u{201C}\(rewindList[i].label)\u{201D}", redo: redo,
                                    reason: why.isEmpty ? nil : why, asking: asking, agreed: agreed)
        proposal.by = player
        guard !proposal.waitingOn.isEmpty else { performUndo(proposal); return }
        undoProposal = proposal
    }

    /// The latest restore point before a move this player made, if there's one to go back to.
    func lastMove(by player: UUID) -> UUID? {
        rewindList.last { $0.speakerID == player }?.id
    }

    /// "Take back my last move", from any player: it goes through the same asking as an undo, with the host asked too.
    func takeBack(by player: UUID) {
        guard let p = party.player(player) else { return }
        guard canUndo, let point = lastMove(by: player) else {
            notice = "\(p.name)'s last move can't be taken back right now."
            return
        }
        requestUndo(to: point, reason: "\(p.name) took back their move.", by: player)
    }

    /// A player agreed to step back. Once everyone asked has, it happens.
    func agreeToUndo(by id: UUID) {
        guard var p = undoProposal, p.asking.contains(id), !p.agreed.contains(id) else { return }
        p.agreed.append(id)
        if p.waitingOn.isEmpty {
            undoProposal = nil
            performUndo(p)
        } else {
            undoProposal = p
        }
    }

    /// A player said no (or the host changed their mind): nothing is undone.
    func objectToUndo(by id: UUID?) {
        guard undoProposal != nil else { return }
        undoProposal = nil
        if let p = party.player(id), id != party.hostID {
            notice = "\(p.name) said no, so the story wasn't stepped back."
        }
    }

    private func performUndo(_ p: UndoProposal) { performUndo(p.pointID, redo: p.redo, reason: p.reason, typed: p.by == nil) }

    /// Puts everything back to just before the move and forgets every move after it.
    /// `typed`: the reason is a person's own words, not the app's ("Kit took back their move.").
    func performUndo(_ id: UUID, redo: Bool, reason: String? = nil, typed: Bool = true) {
        guard phase != .thinking, !turnRunning else { return }
        guard let found = store.restorePoint(id, for: story) else {
            error = "That point can't be restored any more."
            return
        }
        if redo, !hasKey() { return }               // nothing is taken back for a reply that can't come
        let point = found.point
        // What Apply now sent after this point goes back to waiting: the corrections and changes were about the story
        // as it stood, and the DM's saves of them are undone with everything else. (Stepping back to an Apply now's
        // own point puts back what was waiting then, with the options before it.)
        let carried = rewindList.drop { $0.id != id }.dropFirst().filter { $0.applied == true }
            .compactMap { store.restorePoint($0.id, for: story)?.point }
        let chapterMessages = point.story.chapter == story.chapter ? messages : store.messages(for: story, chapter: point.story.chapter)
        guard RewindRules.matches(chapterMessages, count: point.messageCount, lastDigest: point.lastMessage,
                                  older: store.olderMessages(for: story, chapter: point.story.chapter),
                                  read: ClaudeWire.storedMessage) else {
            error = "The story has changed since then, so it can't step back that far."
            return
        }
        stopAll()
        skipAfterTurn = false                       // it was for a turn that's undone
        awaited = []
        var meta = point.story
        meta.title = story.title                    // the player's own settings for the story stay
        meta.narratorVoice = story.narratorVoice
        meta.universeID = story.universeID
        let gone = rewindList.drop { $0.id != id }.map(\.id)
        let universe = store.universe(story.universeID).map { store.universeBible($0, without: gone, for: story) }
        restore(TurnSnapshot(story: meta, bible: found.bible, universeBible: universe, guide: point.guide, world: point.worldToRestore ?? world,
                             pronunciations: Pronunciation.steppedBack(to: point.pronunciations, from: pronunciations),
                             frameworkNotes: try? String(contentsOf: store.frameworkNotesURL, encoding: .utf8),
                             // The table rules and theme are the table's settings, not the story's state: they stay as
                             // they are now. (Left out, a step back used to delete them.)
                             tableRules: store.tableRules(for: story), tableTheme: store.tableTheme(for: story)))
        fillBodies()                                // the looks may be from before it was done
        // An Update from universe after this point is forgotten.
        steppedBack(to: point.created, notes: point.story.universeID == story.universeID ? store.baseNotes(at: point, for: story) : nil)
        store.saveMessages(Array(chapterMessages.prefix(point.messageCount)), for: story, chapter: story.chapter)
        store.removeChapters(after: story.chapter, for: story)
        // Pictures made after this point are unlinked, not deleted; Free up space removes them later. A turn whose
        // saved picture was replaced since keeps the one it has now (RepaintRules.restore).
        illustrations = RepaintRules.restore(saved: point.illustrations, current: illustrations) { [store, story] file in
            FileManager.default.fileExists(atPath: store.imageURL(file, story: story).path)
        }
        store.saveIllustrations(illustrations, for: story)
        let undone = rewindList.drop { $0.id != id }.dropFirst().compactMap { store.restorePoint($0.id, for: story)?.point }
        // Changes that people wrote wait again, those that went with an undone turn too. The app's own notes since
        // then are about what's undone.
        let typedSince = undone.flatMap { $0.typedNotes ?? [] } + typedNotes.filter(hostNotes.contains)
        hostNotes = point.hostNotes
        typedNotes = point.typedNotes ?? []
        for note in typedSince where !typedNotes.contains(note) {
            typedNotes.append(note)
            if !hostNotes.contains(note) { hostNotes.append(note) }
        }
        store.saveHostNotes(hostNotes, for: story)
        settling = true                             // what's written is out of its place until it's handed back
        let moves = declarations                    // for a turn that's undone: back to their players, below
        let partyNow = party
        declarations = [:]
        repeats = RepeatGuard()                     // a move given back may be sent again straight away
        stopPlanTimer()
        skipTimer?.cancel()
        choiceTimer?.cancel()
        choiceTimer = nil
        party = RewindRules.mergeParty(current: party, saved: point.party)
        if !redo {
            party.reaction?.answers = [:]           // everyone reacts again, or it would go straight back to the DM
        }
        if !party.interviewsStart && (!redo || party.reaction == nil) { held = false }   // what failed before starts over
        if party.interviewsStart && !partyNow.interviewsStart { held = true }            // someone sends the characters again
        ownTimeHeld = !party.ownTimeMovers.isEmpty  // back as they were: they go when someone sends them
        if point.messageCount == 0, point.story.chapter == 1 { party.notes.removeAll(where: Party.isGoodbye) }   // the DM has met nobody yet
        // What players told the DM goes back to waiting too, whichever undone turn took it along.
        for p in undone {
            party.corrections += p.party.corrections.filter { c in !party.corrections.contains { $0.id == c.id } }
            party.notes += p.party.notes.filter { YourCallRules.isPlayersNote($0) && !party.notes.contains($0) }
        }
        for p in carried {
            hostNotes += p.hostNotes.filter { !hostNotes.contains($0) }
        }
        if !carried.isEmpty { store.saveHostNotes(hostNotes, for: story) }
        rulesWaiting = rulesWaiting || ([point] + carried).contains { $0.rulesWaiting == true }
        saveParty()
        // What players wrote for the turns that are gone, each text once: into votes (theirs went to the DM, or back
        // to their players since) and on their own time. What's still in the party goes from there.
        let resent = redo && point.sent.hasPrefix("[[party choice]]") ? point.party.choice : nil
        // Rounds and secret moves count too; what a redo sends again isn't given back.
        var back = moves
        func give(_ text: String, to id: UUID) {
            // What they already got back since then is still in their inbox.
            if party.player(id)?.inbox.contains(where: {
                $0.returned == true && $0.created > point.created && $0.holds(text)
            }) == true { return }
            back[id] = TypedText.adding(text, to: back[id] ?? "")
        }
        for gone in (redo ? [] : [point]) + undone {
            for (id, move) in gone.round ?? [:] { give(move, to: id) }
            // A move typed on this phone goes back in the text box instead (below), for the turn stepped back to.
            guard gone.round == nil, let own = gone.words ?? gone.move, let id = gone.speakerID ?? gone.actors.first,
                  gone.move == nil || cameFromAway(gone),
                  !(gone.sent.hasPrefix("[[your call]]") && YourCallRules.isOK(own)) else { continue }
            if party.player(id) != nil {
                give(own, to: id)
            } else if gone.move != nil, gone.id != point.id {
                // Its player was removed since: the host gets the words, unless they were a secret (`move` is nil then).
                draft = TypedText.adding(own, to: draft)
            }
        }
        var parties: [Party] = undone.map(\.party)
        if resent == nil { parties.insert(point.party, at: 0) }
        parties.append(partyNow)
        for was in parties {
            for (id, texts) in was.choice.map({ pieces(in: $0) }) ?? [:] { texts.forEach { give($0, to: id) } }
            for p in party.players {
                let key = p.id.uuidString
                for (then, now) in [(was.ownTimeMoves[key], party.ownTimeMoves[key]), (was.ownTimeSecrets[key], party.ownTimeSecrets[key])] {
                    if let then, then != now { give(then, to: p.id) }
                }
            }
        }
        handBack(back, "The story stepped back before this move went. Send it again if it still fits:")
        settling = false
        saveUnsent()
        if !redo { store.dropRestorePoints(from: id, for: story) }      // a redo needs them until it's on its way
        logUndo(to: point.story.chapter, turn: point.messageCount, label: point.label, reason: reason)
        refreshRewind()
        loadChapter()
        phase = .idle
        // Why the host stepped back goes to the DM with the next turn (the new reply, for a redo).
        if let reason { addHostNote(RewindRules.reasonNote(reason, label: "\u{201C}\(point.label)\u{201D}", redo: redo), typed: typed) }
        let who = point.speakerID.flatMap { party.player($0) }
        if redo {
            // The options before it are open, also if the new reply doesn't come.
            if party.choice == nil { startPartyChoice() }
            if point.sent == ApplyNow.tag {
                applyNow()                          // the same waiting items, for a new answer
            } else if point.sent.hasPrefix("Begin Chapter") && story.chapterComplete {
                beginNextChapter()
            } else {
                // If it fails, a vote is open again with everything in it, and a round's moves wait again (`putBack`).
                var after: (() -> Void)?
                var clears: ((inout Party) -> Void)?
                if let vote = resent {
                    updateParty { $0.choice = vote }
                    let roster = party
                    let turns = Dictionary(party.players.map { ($0.id, $0.turns) }, uniquingKeysWith: { a, _ in a })
                    let result = vote.result(name: { roster.name(of: $0, in: vote) }, turns: turns, current: party.activeID,
                                             gone: point.party.gone(from: vote))
                    let chapter = story.chapter, at = messages.count
                    clears = { $0.keepResult(result, chapter: chapter, message: at) }
                    after = { [weak self] in
                        guard let self else { return }
                        guard self.party.isMultiplayer, self.party.choice != nil else {
                            self.updateParty { $0.choice = nil }
                            self.handBack(self.words(in: vote), "")
                            return
                        }
                        self.retryFailed = { [weak self] in self?.settleChoice(force: true) }
                    }
                } else if point.sent.hasPrefix("[[bonds]]") {
                    clears = { $0.interviews = [:]; $0.interviewsStart = false }
                    after = { [weak self] in
                        self?.retryFailed = { [weak self] in self?.finishInterviews(force: true) }
                    }
                } else if point.round != nil {
                    after = {}
                }
                let alone = [Self.ownTimeRound, "[[skip]]", "[[secret from ", "[[your call]]"]    // nothing waits on these
                post(point.sent, speaker: who, actors: point.actors, words: point.words, away: point.away,
                     carriesWaiting: Self.isHiddenMove(point.sent) && !alone.contains { point.sent.hasPrefix($0) },
                     round: point.round, clears: clears, onFail: after)
            }
            store.dropRestorePoints(from: id, for: story)
            refreshRewind()
            return
        }
        startPartyChoice()                          // the table votes again on the turn it's back at
        notice = "Stepped back to before \(point.label)."
        if let move = point.move {
            if let who, cameFromAway(point) {
                notice = "Stepped back. \(who.name)'s move was taken back; they can send it again."
            } else {
                if let who { party.activeID = who.id; saveParty() }
                draft = TypedText.adding(draft, to: move)
            }
        }
    }
}
