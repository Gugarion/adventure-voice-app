import Foundation

// MARK: Your call (check-ins and Retouch) and arc cards; the rules are in Core/YourCall.swift

extension GameSession {
    /// The check-in the story is waiting on: the latest DM turn asks a player before their character acts.
    var pendingCall: (player: PartyPlayer, check: YourCallCheck)? {
        guard let last = entries.last, last.role == .dm, let check = last.parsed?.yourCall else { return nil }
        guard let p = party.find(check.key) ?? (party.isMultiplayer ? nil : party.players.first) else { return nil }
        return (p, check)
    }

    /// The player answered their check-in: OK, one of the alternatives, or their own words.
    /// False when it can't go now: the caller keeps the words.
    @discardableResult
    func answerCall(_ text: String, by id: UUID) -> Bool {
        guard let call = pendingCall, call.player.id == id, !isBusy else { return false }
        guard !settings.apiKey.isEmpty else { error = "Add your Anthropic API key in Settings first."; return false }
        let p = call.player
        let message = YourCallRules.answer(text, by: party.isMultiplayer ? p.label : (p.character.isEmpty ? p.name : p.character),
                                           check: call.check)
        logEvent(.yourCall, player: id, text.isEmpty ? "OK" : text)
        post(message, speaker: party.isMultiplayer ? p : nil, actors: [id], words: text.isEmpty ? "OK" : text)
        return true
    }

    /// The host goes on without the player's answer: the DM goes ahead as it planned.
    func goOnWithCall() {
        guard let call = pendingCall else { return }
        answerCall("OK", by: call.player.id)
    }

    func setYourCall(_ on: Bool) {
        guard party.yourCall != on else { return }
        updateParty { $0.yourCall = on }
    }

    /// Story settings the DM gets with every message in a solo story (a table gets them in its [[party]] note),
    /// and, once, who left when the story went back to one player.
    func soloNotes() -> [DMPart] {
        guard !party.isMultiplayer else { return [] }
        var lines = party.arcLines()
        if !party.yourCall { lines.append("Your call is off in this story: no check-ins.") }
        lines += party.notes.filter(Party.isGoodbye)
        return lines.isEmpty ? [] : [.text("[[app]] " + lines.joined(separator: " "))]
    }

    // MARK: Retouch

    /// Who a Retouch on this phone speaks for: the player whose turn it is here (or the host), or the solo player.
    var retoucher: PartyPlayer? {
        party.isMultiplayer ? choiceVoter.flatMap { party.player($0) } : party.players.first
    }

    /// Whether this passage was revised by a Retouch.
    func isRetouched(_ entry: Entry) -> Bool {
        entry.dmTurn.map { party.retouched.contains(party.retouchKey(chapter: story.chapter, turn: $0)) } ?? false
    }

    func canChangeOutcome(_ entry: Entry) -> Bool {
        YourCallRules.canChangeOutcome(entry: entry.id, latestDM: latestDMTurn?.id, lastEntry: entries.last?.id,
                                       votesIn: !(party.choice?.votes.isEmpty ?? true)) && canUndo
    }

    /// "That's not what Mara would do." A fix to how they were written is applied to the passage at once;
    /// a fix to what happened makes the DM write its latest turn again, asking anyone whose turn it touches.
    func retouch(_ entryID: Int, fix raw: String, outcome: Bool, by id: UUID?) {
        let fix = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if TypedText.isOverLimit(fix) { notice = TypedText.tooLong; return }
        guard party.yourCall, !fix.isEmpty, let entry = entries.first(where: { $0.id == entryID }), entry.role == .dm else { return }
        let p = party.player(id) ?? party.players.first
        let player = p?.name ?? "The player"
        let character = p.map { $0.character.isEmpty ? $0.name : $0.character } ?? "their character"
        logEvent(.retouch, player: p?.id, fix, detail: outcome ? "outcome" : "telling")
        if outcome {
            // The turn's own move, stepping back past any Apply now that followed it.
            guard canChangeOutcome(entry), let point = rewindList.last(where: { $0.applied != true }) else {
                error = "Only the latest turn can change what happened, before anyone acts on it. Your fix will carry forward instead."
                tellDM(YourCallRules.retouchNote(player: player, character: character, fix: fix, outcome: false))
                return
            }
            requestUndo(to: point.id, redo: true, reason: YourCallRules.retouchNote(player: player, character: character, fix: fix, outcome: true))
            return
        }
        notice = "Revising how \(character) was written..."
        Task { [weak self] in
            guard let self else { return }
            do {
                let revised = try await self.rewrite(entry.text, character: character, fix: fix)
                while self.turnRunning {             // a turn that fails would put the old passage back over this one
                    await self.turnTask?.value
                    if self.turnRunning { try await Task.sleep(for: .milliseconds(50)) }
                }
                guard !self.outdated else { return }
                if self.closed, self.store.messages(for: self.story, chapter: self.story.chapter) != self.messages { return }
                guard self.replaceDMText(entry.text, with: revised) else {
                    self.notice = "That passage couldn't be revised in place, so the DM will carry the fix forward."
                    self.tellDM(YourCallRules.retouchNote(player: player, character: character, fix: fix, outcome: false))
                    return
                }
                if let turn = entry.dmTurn {
                    let key = self.party.retouchKey(chapter: self.story.chapter, turn: turn)
                    // Only this chapter's marks are kept; earlier chapters' passages aren't shown any more.
                    let chapter = "\(self.story.chapter)-"
                    if !self.party.retouched.contains(key) {
                        self.updateParty { $0.retouched = $0.retouched.filter { $0.hasPrefix(chapter) } + [key] }
                    }
                }
                self.tellDM(YourCallRules.retouchNote(player: player, character: character, fix: fix, outcome: false))
                self.notice = "Revised."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    /// What a player tells the DM, with the next message: a table note at a table, a hidden note in a solo story.
    /// An undo doesn't lose it (at a table, `YourCallRules.isPlayersNote` has to know it).
    func tellDM(_ note: String) {
        if party.isMultiplayer { keepParty { $0.notes.append(note) } } else { addHostNote(note, typed: true) }
    }

    private func rewrite(_ passage: String, character: String, fix: String) async throws -> String {
        guard !settings.apiKey.isEmpty else { throw DMError(message: "Add your Anthropic API key in Settings first.") }
        let rules = DMInstructions("You revise passages of an interactive story for the Adventure Together app. Stay within the story's content settings. Reply with only the passage.")
        let prompt = YourCallRules.rewritePrompt(passage: passage, character: character, fix: fix)
        let reply = try await settings.asker.stream(DMRequest(instructions: rules, messages: [.table(prompt)], maxReply: 4000)) { _ in }
        if reply.stop == .refused { throw DMError(message: "The DM couldn't revise that. Try saying it another way.") }
        let text = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw DMError(message: "The DM couldn't revise that. Try again.") }
        return text
    }

    /// Swaps a DM turn's text in this chapter's conversation. False when the turn isn't one text block (a turn
    /// split by tool calls), so it can't be swapped cleanly.
    private func replaceDMText(_ old: String, with new: String) -> Bool {
        for i in messages.indices.reversed() where messages[i].role == .dm {
            guard let j = messages[i].parts.firstIndex(of: .text(old)) else { continue }
            messages[i].parts[j] = .text(new)
            store.saveMessages(messages, for: story, chapter: story.chapter)
            saveParty()
            rebuildEntries()
            return true
        }
        return false
    }

    // MARK: Arc cards

    /// The other characters at the table, for an arc card's bonds.
    func arcOthers(for id: UUID) -> [(id: UUID, name: String)] {
        party.players.filter { $0.id != id }.map { (id: $0.id, name: $0.character.isEmpty ? $0.name : $0.character) }
    }

    /// A player who hasn't seen the arc card yet gets it (on their own phone, or here for players on this phone).
    func setArc(_ card: ArcCard?, for id: UUID) {
        guard let p = party.player(id) else { return }
        let changed = p.arc != card
        keepParty { party in
            party.update(id) { $0.arc = card.flatMap { $0.isEmpty ? nil : $0 }; $0.arcOffered = true }
            if !party.interviewsStart, party.interviews[id.uuidString]?.done == true { party.interviews[id.uuidString] = nil }
            if changed, let card, !card.isEmpty, p.arcOffered || p.arc != nil {
                party.notes.append("\(p.name) rewrote \(p.character.isEmpty ? "their character" : p.character)'s arc card.")
            }
        }
        logEvent(.arc, player: id, card.map { $0.isEmpty ? "skipped" : "set" } ?? "skipped")
    }

    /// The local player whose arc card should be offered now, if any: they have a character and haven't seen it.
    var arcToOffer: PartyPlayer? {
        party.players.first { p in
            !p.arcOffered && p.arc == nil && !p.character.isEmpty && !table.hasPhone(p.id) && p.deviceID == nil
                && (p.present || !party.isMultiplayer)
        }
    }
}
