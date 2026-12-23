import Foundation

/// A turn on its way ends in one of two ways, whether the app stayed open or was closed in the middle of it: it
/// lands, or it's put back. Both work from its record (`TurnOnItsWay`), and doing either twice changes nothing.
extension GameSession {
    /// Changes that belong together: the unsent words, with the turn's record, are saved once, at the end. The app
    /// closing halfway finds the record as it was, and starts over.
    func settle(_ work: () -> Void) {
        settling = true
        work()
        settling = false
        saveUnsent()
    }

    /// The saved story still waits for this turn. It doesn't if the story was deleted, or opened again meanwhile:
    /// then this session's answer comes too late, and it writes nothing more.
    func isStillWaiting(for t: TurnOnItsWay) -> Bool {
        store.unsentWords(for: story).turn?.id == t.id
    }

    /// The turn's record is saved, before anything it takes along is cleared on disk.
    func begin(_ t: TurnOnItsWay, _ saved: (point: RestorePoint, bible: String, universeBible: String?)) {
        store.writeRestorePoint(saved.point, bible: saved.bible, universeBible: saved.universeBible, for: story)
        onItsWay = t
        settling = false
        saveUnsent()
    }

    func saveToolRound(of t: TurnOnItsWay) {
        guard isStillWaiting(for: t) else { turnTask?.cancel(); return }
        store.saveMessages(messages, for: story, chapter: story.chapter)
    }

    /// A tool of this turn, unless the story went on without it: then it changes nothing.
    func runTool(_ call: DMToolCall, invalid: Set<String>, truncated: Bool, for t: TurnOnItsWay) -> DMToolResult {
        guard isStillWaiting(for: t) else {
            turnTask?.cancel()
            return DMToolRules.result(id: call.id, "The story went on without this turn. Nothing was saved.", error: true)
        }
        return runTool(call, invalid: invalid, truncated: truncated)
    }

    /// The answer came too late for this session.
    func cameTooLate() {
        outdated = true
        onItsWay = nil
        liveText = ""
        narrator.stop()
        phase = .idle
        turnRunning = false
    }

    /// The DM's answer is saved with the story: what's left is clearing up. Call it inside `settle`.
    func land(_ t: TurnOnItsWay) {
        onItsWay = nil
        // Apply now never ends the chapter, whatever a save said.
        if t.applyNow, !t.story.chapterComplete { story.chapterComplete = false }
        if !t.applyNow { story.lobby = nil }         // the story is under way, whoever's words started it
        store.save(story)
        if !t.applyNow {
            finishUniverseUpdate()                   // an update's Undo lasts until the next turn
            if party.isMultiplayer { party.roundStarted = Date(); saveParty() }
        }
        if t.listed { store.listRestorePoint(t.id, for: story) }
        refreshRewind()
        if t.applyNow {
            let all = messages
            messages = Array(all.prefix(t.count))
            rebuildEntries()
            let before = latestDMTurn?.parsed
            messages = all
            rebuildEntries()
            if latestDMTurn?.parsed != before { choicesReplaced(by: t.id) }
            if latestDMTurn?.parsed?.reconcile != before?.reconcile {
                returnClashMoves(answered: answers(to: before?.reconcile), turn: t.id)
            }
            return
        }
        liveText = ""
        rebuildEntries()
        logOptions()
        returnClashMoves(answered: t.leftFromClash, turn: t.id)
        if declarations.isEmpty && !party.interviewsStart { held = false }   // nothing is left of what waited
        handBack(t.wordsInVote, Self.voteClosed, turn: t.id)
    }

    static let voteClosed = "The vote closed before this went. Send it again if it still fits:"

    /// The story as it was before the turn, with what players changed since. The player's own words (`t.move`) are
    /// left to the caller, which knows where they wait. Call it inside `settle`.
    func putBack(_ t: TurnOnItsWay) {
        onItsWay = nil                               // what's handed back below isn't part of the turn
        messages = Array(messages.prefix(t.count))
        store.saveMessages(messages, for: story, chapter: t.chapter)
        putBackStory(t)
        if !t.applyNow { unlogTurn(from: t.count) }
        party = t.party
        saveParty()
        hostNotes = t.hostNotes + hostNotes.filter { !t.hostNotes.contains($0) }
        typedNotes = t.typedNotes + typedNotes.filter { !t.typedNotes.contains($0) }
        store.saveHostNotes(hostNotes, for: story)
        rulesWaiting = t.rulesWaiting || rulesWaiting
        rebuildEntries()
        if !t.applyNow {
            held = t.carriesWaiting || t.held
            ownTimeHeld = !party.ownTimeMovers.isEmpty
            if !party.isMultiplayer || party.mode.collectsMoves || pendingReconcile != nil {
                putMovesBack(t.roundMoves, of: t.roundOf)
            } else {
                handBack(t.roundMoves, "This move didn't reach the DM. Send it again if it still fits:")
            }
        }
        if party.choice != nil { resumeChoiceTimer() } else { handBack(t.wordsInVote, Self.voteClosed) }
    }

    /// What the DM's tools saved during the turn. The story's own name, narrator and universe are the player's, and
    /// stay. The universe's bible and the framework notes are shared with other stories: they go back only if they
    /// are still as this turn left them.
    private func putBackStory(_ t: TurnOnItsWay) {
        var s = takeSnapshot()
        var meta = t.story
        meta.title = story.title
        meta.narratorVoice = story.narratorVoice
        meta.universeID = story.universeID
        s.story = meta
        s.tableRules = t.tableRules
        s.tableTheme = t.tableTheme
        if let left = t.savedFramework, left == s.frameworkNotes.map({ RewindRules.digest($0) }) {
            s.frameworkNotes = t.frameworkNotes
        }
        if let saved = store.restorePoint(t.id, for: story) {
            s.bible = saved.bible
            s.guide = saved.point.guide
            s.world = saved.point.worldToRestore ?? s.world
            s.pronunciations = saved.point.pronunciations
            if let left = t.savedUniverse, left == s.universeBible.map({ RewindRules.digest($0) }) {
                s.universeBible = saved.universeBible ?? s.universeBible
            }
        }
        restore(s)
    }

    /// The app closed in the middle of a turn. Nothing goes to the DM again until someone sends it.
    func pickUpTurn(_ t: TurnOnItsWay) {
        switch t.outcome(messages, chapter: story.chapter) {
        case .landed:
            land(t)
            justLanded = !t.applyNow
        case .onItsWay:
            putBack(t)
            if party.choice != nil || !declarations.isEmpty || party.interviewsStart { held = true }
            if let move = t.move { giveBack(move) }
            openingHeld = messages.isEmpty
        case .elsewhere:
            onItsWay = nil
            if let move = t.move { giveBack(move) }
            handBack(t.roundMoves, "This move didn't reach the DM. Send it again if it still fits:", turn: t.id)
            handBack(t.wordsInVote, Self.voteClosed, turn: t.id)
        }
    }
}
