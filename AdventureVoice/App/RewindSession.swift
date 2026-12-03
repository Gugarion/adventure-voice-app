import Foundation

// MARK: Undo: step the story back to just before a move (always linear, no branches, no redo)

extension GameSession {
    /// Messages that aren't a player's own words, so they aren't given back in the text box when undone.
    static func isHiddenMove(_ text: String) -> Bool {
        ["[[", "Begin Chapter", "Moves this round:", "Plans for ", "The players on their own time have moved."]
            .contains { text.hasPrefix($0) }
    }

    func refreshRewind() { rewindList = store.rewindEntries(for: story) }

    var canUndo: Bool { !rewindList.isEmpty && phase != .thinking && !turnRunning && undoProposal == nil }

    /// The state just before a move, taken as it goes to the DM. The first chapter's opening has none.
    func makeRestorePoint(text: String, speaker: PartyPlayer?, actors: [UUID], hostNotes notes: [String])
        -> (point: RestorePoint, bible: String, universeBible: String?)? {
        var meta = story
        var count = messages.count
        var last = messages.last.map { RewindRules.digest($0) }
        var label = RewindRules.label(text, speaker: speaker?.label)
        if text.hasPrefix("Begin Chapter") && messages.isEmpty {
            // Stepping back before a chapter's opening returns to the end of the chapter before.
            guard story.chapter > 1 else { return nil }
            meta.chapter -= 1
            meta.chapterComplete = true
            let before = store.messages(for: story, chapter: meta.chapter)
            count = before.count
            last = before.last.map { RewindRules.digest($0) }
            label = "Start of chapter \(story.chapter)"
        }
        let bible = store.bible(for: story)
        let universe = store.universe(story.universeID).map { store.universeBible($0) }
        let point = RestorePoint(label: label, move: Self.isHiddenMove(text) ? nil : text, speakerID: speaker?.id, actors: actors,
                                 sent: text, story: meta, messageCount: count, lastMessage: last,
                                 bible: RewindRules.digest(bible), universeBible: universe.map { RewindRules.digest($0) },
                                 party: party, guide: visualGuide, lore: lore, pronunciations: pronunciations,
                                 illustrations: illustrations, hostNotes: notes)
        return (point, bible, universe)
    }

    /// The turn worked, so its restore point is kept.
    func keepPendingPoint() {
        guard let p = pendingPoint else { return }
        pendingPoint = nil
        store.addRestorePoint(p.point, bible: p.bible, universeBible: p.universeBible, for: story)
        refreshRewind()
    }

    /// Players on other phones, who are asked before the story steps back.
    var othersAtTable: Bool {
        party.isMultiplayer && party.players.contains { $0.id != party.hostID && (table.hasPhone($0.id) || $0.deviceID != nil) }
    }

    /// Steps back to before a move. With other phones at the table, they get 15 seconds to object first.
    /// `redo`: the same move goes to the DM again for a new reply, instead of being given back.
    func requestUndo(to id: UUID, redo: Bool = false) {
        guard canUndo, let entry = rewindList.first(where: { $0.id == id }) else { return }
        guard othersAtTable else { performUndo(id, redo: redo); return }
        undoProposal = UndoProposal(pointID: id, label: "before \u{201C}\(entry.label)\u{201D}", redo: redo)
        undoTimer?.cancel()
        undoTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(UndoProposal.seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, let p = self.undoProposal else { return }
            self.undoProposal = nil
            self.performUndo(p.pointID, redo: p.redo)
        }
    }

    /// The host doesn't want to wait for objections: step back now.
    func undoNow() {
        guard let p = undoProposal else { return }
        undoTimer?.cancel()
        undoTimer = nil
        undoProposal = nil
        performUndo(p.pointID, redo: p.redo)
    }

    /// A player objected (or the host changed their mind): nothing is undone.
    func objectToUndo(by id: UUID?) {
        guard undoProposal != nil else { return }
        undoTimer?.cancel()
        undoTimer = nil
        undoProposal = nil
        if let p = party.player(id), id != party.hostID {
            notice = "\(p.name) objected, so the story wasn't stepped back."
        }
    }

    /// Puts everything back to just before the move and forgets every move after it.
    func performUndo(_ id: UUID, redo: Bool) {
        guard phase != .thinking, !turnRunning else { return }
        guard let found = store.restorePoint(id, for: story) else {
            error = "That point can't be restored any more."
            return
        }
        let point = found.point
        let chapterMessages = point.story.chapter == story.chapter ? messages : store.messages(for: story, chapter: point.story.chapter)
        guard RewindRules.matches(chapterMessages, count: point.messageCount, lastDigest: point.lastMessage) else {
            error = "The story has changed since then, so it can't step back that far."
            return
        }
        stopAll()
        var meta = point.story
        meta.title = story.title                    // the player's own settings for the story stay
        meta.narratorVoice = story.narratorVoice
        meta.universeID = story.universeID
        let universe = found.universeBible ?? store.universe(story.universeID).map { store.universeBible($0) }
        restore(TurnSnapshot(story: meta, bible: found.bible, universeBible: universe, guide: point.guide, lore: point.lore,
                             pronunciations: point.pronunciations,
                             frameworkNotes: try? String(contentsOf: store.frameworkNotesURL, encoding: .utf8)))
        store.saveMessages(Array(chapterMessages.prefix(point.messageCount)), for: story, chapter: story.chapter)
        store.removeChapters(after: story.chapter, for: story)
        // Pictures made after this point are unlinked, not deleted; Free up space removes them later.
        illustrations = point.illustrations
        store.saveIllustrations(illustrations, for: story)
        hostNotes = point.hostNotes
        store.saveHostNotes(hostNotes, for: story)
        declarations = [:]
        repeats = RepeatGuard()                     // a move given back may be sent again straight away
        stopPlanTimer()
        skipTimer?.cancel()
        party = RewindRules.mergeParty(current: party, saved: point.party)
        saveParty()
        store.dropRestorePoints(from: id, for: story)
        refreshRewind()
        loadChapter()
        phase = .idle
        let who = point.speakerID.flatMap { party.player($0) }
        if redo {
            if point.sent.hasPrefix("Begin Chapter") && story.chapterComplete {
                beginNextChapter()
            } else {
                post(point.sent, speaker: who, actors: point.actors)
            }
            return
        }
        notice = "Stepped back to before \(point.label)."
        if let move = point.move {
            if let who, who.id != party.hostID, table.hasPhone(who.id) || who.deviceID != nil {
                notice = "Stepped back. \(who.name)'s move was taken back; they can send it again."
            } else {
                if let who { party.activeID = who.id; saveParty() }
                draft = move
            }
        }
    }
}
