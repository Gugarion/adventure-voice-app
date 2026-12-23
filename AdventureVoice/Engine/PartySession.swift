import Foundation

// MARK: Multiplayer (several players sharing this phone)

extension GameSession {
    func saveParty() { store.saveParty(party, for: story) }

    var isBusy: Bool { phase == .thinking || turnRunning }     // also while the DM's words are still coming in

    /// Changes the party and saves it. Every change outside the session goes through here.
    func updateParty(_ change: (inout Party) -> Void) {
        change(&party)
        saveParty()
    }

    /// A change a player made, which has nothing to do with the turn the DM may be writing: if that turn fails and
    /// the party is put back as it was, the change is made again on top. Nothing a player said is lost with it.
    func keepParty(_ change: @escaping (inout Party) -> Void) {
        playerChanges.append(change)             // the list empties as a turn starts
        updateParty(change)
    }

    /// The party as it was before a turn that failed, with what players changed since.
    func putPartyBack(_ before: Party) {
        party = before
        for change in playerChanges { change(&party) }
        playerChanges = []
        saveParty()
    }

    /// Sends the moves that players on their own time made this round (they ride along in the table note).
    func sendOwnTimeRound(actors: [UUID]) {
        post("The players on their own time have moved.", actors: actors)
    }

    /// A move from a player on their own phone. Returns false if the DM is busy and it wasn't taken.
    @discardableResult
    func act(as id: UUID, _ text: String) -> Bool {
        guard let p = party.player(id) else { return false }
        if inLobby || interviewsRunning { return false }       // it waits for the host, or for everyone's character
        if let call = pendingCall {
            // A check-in waits on its own player; anyone else's move waits for it.
            guard call.player.id == id, !isBusy, !settings.apiKey.isEmpty else { return false }
            answerCall(text, by: id)
            return true
        }
        if let rc = pendingReconcile {
            guard rc.players.contains(where: { $0.id == id }) else { return false }   // the rest wait for the clash
            reconcileMove(text, by: id)
            return true
        }
        if party.mode.collectsMoves && party.reaction == nil {
            // The turn that's coming in may close this round, and the moves with it: this one waits.
            guard !isBusy else { return false }
            declare(id, text)
            return true
        }
        if let c = party.choice, party.reaction == nil {
            if let a = PartyChoice.interpret(text, options: c.options) {
                if case .add(let idea) = a, c.decider == id {
                    // The spotlight player saying what they do is their decision, not just another option.
                    choose(.add(idea), by: id)
                    if let o = party.choice?.added(by: id) { choose(.vote(o.id), by: id) }
                } else {
                    choose(a, by: id)
                }
            }
            return true
        }
        if let s = snapPlayer, s != id { return false }        // a Snap is one player's moment: the rest wait
        guard !isBusy, !settings.apiKey.isEmpty else { return false }
        post(text, speaker: p, actors: [id])
        return true
    }

    /// The options for a DM turn on this phone: in an encounter or planning round where the DM gave each player
    /// their own, the options of the player whose turn it is here; otherwise the shared A) B) C).
    func options(for entry: Entry) -> [TurnOption] {
        guard let parsed = entry.parsed else { return [] }
        guard !parsed.playerOptions.isEmpty else { return parsed.options }
        guard party.isMultiplayer, let p = party.active else { return parsed.options.isEmpty ? parsed.playerOptions[0].options : parsed.options }
        return parsed.options(for: p.optionKeys)
    }

    /// Whose options those are, when they're one player's own.
    func optionsOwner(for entry: Entry) -> PartyPlayer? {
        guard let parsed = entry.parsed, party.isMultiplayer, let p = party.active,
              parsed.playerOptions.contains(where: { p.optionKeys.contains($0.key) }) else { return nil }
        return p
    }

    var currentOptions: [TurnOption] { latestDMTurn.map { options(for: $0) } ?? [] }

    /// The name said before a player's own options when they're read aloud.
    func optionsHeader(_ key: String) -> String {
        guard let p = party.find(key) else { return key.capitalized }
        return p.character.isEmpty ? p.name : p.character
    }

    func setActive(_ id: UUID) {
        party.activeID = id
        saveParty()
    }

    // MARK: Players

    func addPlayer(_ p: PartyPlayer) {
        let wasEmpty = party.players.isEmpty
        var notes: [String] = []
        if party.players.count == 1, let host = party.players.first {
            notes.append("\(Party.nowMultiplayer) \(host.name) has been playing so far. Record who plays which character with update_party.")
        }
        // A newcomer without a character makes one in a private interview (with everyone else at the start of
        // the story; on their own in a story under way). In the lobby it waits until the setup is done.
        let settingUp = store.bible(for: story).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let interview = !wasEmpty && p.character.isEmpty && !messages.isEmpty && (!settingUp || interviewsRunning)
        if !wasEmpty && !p.character.isEmpty {
            notes.append("\(p.name) just joined the table, playing \(p.character). Bring them in with a short entrance.")
        } else if !wasEmpty && !interview && !messages.isEmpty {
            notes.append("\(p.name) just joined the table while the story is being set up. Include them in the setup; if the setup isn't heading for private interviews, run a short session zero for their character in [brackets] and record it with update_party.")
        } else if interview && !interviewsRunning {
            notes.append("\(p.name) just joined the table and is making a character in a private interview; you'll hear about it soon. Keep the scene open for them.")
        }
        keepParty { [notes] party in
            party.players.append(p)
            party.notes += notes
            if party.activeID == nil { party.activeID = p.id }
        }
        if interview {
            if interviewsRunning { keepParty { $0.interviews[p.id.uuidString] = Interview() }; interviewTurn(p.id) }
            else { startLateInterview(p.id) }
        }
        linkCharacters()                            // their character's story-guide entry, for their reaction faces
    }

    /// The story's player character: their name from the bible and, if they have one, their visual guide key.
    var mainCharacter: (name: String, key: String)? {
        guard let name = StoryStore.mainCharacter(in: store.bible(for: story)) else { return nil }
        let first = name.split(separator: " ").first.map(String.init)?.lowercased() ?? ""
        let entry = visualGuide.entries.first { $0.kind == "character" && ($0.name.lowercased() == name.lowercased() || $0.key == first) }
        return (entry?.name ?? name, entry?.key ?? "")
    }

    static var hostName: String {
        get { UserDefaults.standard.string(forKey: "table.hostName") ?? "Me" }
        set { UserDefaults.standard.set(newValue, forKey: "table.hostName") }
    }

    /// A story with no party yet starts with the host (this phone) playing the main character.
    func ensureHost() {
        guard party.players.isEmpty else { return }
        let main = mainCharacter
        party.players = [PartyPlayer(name: Self.hostName, character: main?.name ?? "", characterKey: main?.key ?? "")]
        party.activeID = party.players.first?.id
        saveParty()
    }

    /// "This is me": that player plays the main character and becomes the host.
    func makeHost(_ id: UUID, withMainCharacter: Bool) {
        guard let i = party.players.firstIndex(where: { $0.id == id }) else { return }
        var p = party.players.remove(at: i)
        if withMainCharacter {
            let main = mainCharacter
            for j in party.players.indices where party.players[j].character == main?.name {
                party.players[j].character = ""
                party.players[j].characterKey = ""
            }
            p.character = main?.name ?? p.character
            p.characterKey = main?.key ?? p.characterKey
            party.notes.append("\(p.name) plays \(p.character.isEmpty ? "the story's main character" : p.character), the character played so far.")
        }
        party.players.insert(p, at: 0)
        if party.isMultiplayer { party.notes.append("\(p.name)'s phone is the host.") }
        Self.hostName = p.name
        saveParty()
    }

    /// The host wasn't in the list yet: add them, playing the main character, at the top.
    func addHost(named name: String) {
        let main = mainCharacter
        let p = PartyPlayer(name: name, character: main?.name ?? "", characterKey: main?.key ?? "")
        keepParty { party in
            for j in party.players.indices where party.players[j].character == main?.name {
                party.players[j].character = ""
                party.players[j].characterKey = ""
            }
            party.players.insert(p, at: 0)
            if party.isMultiplayer {
                party.notes.append("\(name) plays \(p.character.isEmpty ? "the story's main character" : p.character), the character played so far, from the host phone. Anyone else who was listed as playing that character needs a character of their own.")
            }
            if party.activeID == nil { party.activeID = p.id }
        }
        Self.hostName = name
    }

    func updatePlayer(_ p: PartyPlayer) {
        if p.id == party.hostID, !p.name.isEmpty { Self.hostName = p.name }
        guard let old = party.player(p.id) else { return }
        keepParty { party in
            party.renameArrival(old.name, to: p.name)
            party.update(p.id) { $0.takeEdits(from: old, to: p) }
        }
        linkCharacters()                            // a new character: their reaction faces follow it
    }

    func removePlayer(_ id: UUID) {
        guard let p = party.player(id) else { return }
        let opened = !messages.isEmpty || story.chapter > 1
        keepParty { party in
            party.players.removeAll { $0.id == id }
            if party.activeID == id { party.activeID = party.present.first?.id }
            let unheard = party.dropArrival(of: p.name)
            if !unheard, opened, !party.players.isEmpty {    // in a story gone solo, soloNotes sends it
                party.notes.append(Party.goodbye(p))
            }
        }
        declarations[id] = nil
        if let file = p.photo, CharacterPhotoRules.isPhotoFile(file) {     // a photo still waiting for their character
            try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
        }
        if party.isMultiplayer {
            settleWaiting()
        } else {                                         // nobody left to wait for: the words go back to the text box
            for move in declarations.values { draft = TypedText.adding(move, to: draft) }
            declarations = [:]
            stopPlanTimer()
            finishInterviews()
        }
    }

    func setPresent(_ id: UUID, _ present: Bool) {
        guard let p = party.player(id), p.present != present else { return }
        keepParty { party in
            party.update(id) { $0.present = present }
            party.notes.append(present
                ? "\(p.name) is back. Catch them up in a sentence or two, then bring up anything held for them."
                : "\(p.name) stepped away. Keep their character with the group on autopilot.")
            if !present, party.activeID == id { party.activeID = party.present.first?.id }
        }
        if !present { declarations[id] = nil }
        if !present { presenceDeparted(id, .away) }      // told on every phone if they don't come back soon
        settleWaiting()                                  // nothing ever waits on someone who left
    }

    func setMode(_ mode: Party.Mode) {
        guard party.mode != mode else { return }
        party.mode = mode
        party.notes.append("The table switched to \(mode.rawValue) mode.")
        if !mode.collectsMoves { declarations = [:] }
        if !mode.isOneShot { party.planSpan = nil; stopPlanTimer() }
        if !mode.hasRounds { party.choice = nil; choiceTimer?.cancel(); choiceTimer = nil }
        saveParty()
        if mode.hasRounds && party.choice == nil && !isBusy { startPartyChoice() }
    }

    /// The host's "Ask everyone first": the next stretch of story time waits until every player here has said
    /// what they'll do, so one player's long action can't move the clock past the others.
    func askEveryoneFirst() {
        guard party.mode != .plan else { return }
        declarations = [:]
        party.mode = .plan
        party.notes.append("The host started a planning round: everyone here is saying what they'll do next, and their plans will arrive together. Don't move the story clock until then.")
        saveParty()
        if handsFreeActive, let first = party.present.first { cue("Planning round. \(first.name), what will you do?") }
    }

    /// The host's optional time limit for votes and planning rounds, in minutes. Nil waits for everyone.
    func setVoteLimit(_ minutes: Int?) { updateParty { $0.voteLimit = minutes.map { max(1, min(60, $0)) } } }

    func setHiddenVotes(_ on: Bool) { updateParty { $0.hiddenVotes = on } }

    /// "The screen plays the sound", for a table with a shared screen in the room (SharedScreen).
    func setScreenSound(_ on: Bool) { updateParty { $0.screenSound = on } }

    func stopPlanTimer() {
        planTimer?.cancel()
        planTimer = nil
        planEnds = nil
    }

    func setCeiling(_ dial: ContentDial, _ level: Int?) {
        party.ceiling[dial.rawValue] = level
        saveParty()
    }

    // MARK: Encounter mode

    /// Records one player's move this round, then moves on to the next player, or resolves once everyone is in.
    func declare(_ id: UUID, _ text: String) {
        declarations[id] = text
        heldByCancel = false
        logMove(text, by: id)
        if party.mode.isOneShot && planTimer == nil, let minutes = party.voteLimit,
           !TableMoveRules.roundReady(party, declared: Set(declarations.keys)) {
            // With a host time limit, the first plan starts the clock for the others; when it runs out, the DM
            // gets what's in. Without one, the round waits for everyone (or the host's Go on).
            let seconds = minutes * 60
            planEnds = Date().addingTimeInterval(Double(seconds))
            planTimer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                while !Task.isCancelled, self?.isBusy == true { try? await Task.sleep(nanoseconds: 500_000_000) }
                guard !Task.isCancelled else { return }
                self?.planTimer = nil
                self?.planEnds = nil
                self?.resolveEncounter()
            }
        }
        if let next = TableMoveRules.waitingFor(party, declared: Set(declarations.keys)).first {
            party.activeID = next.id
            saveParty()
            if handsFreeActive { cue("\(next.name), what do you do?") }
        } else {
            resolveEncounter()
        }
    }

    func undeclare(_ id: UUID) { declarations[id] = nil }

    /// Sends this round's moves together, even if not everyone has declared.
    func resolveEncounter() {
        guard !declarations.isEmpty, !isBusy, !closed, hasKey() else { return }
        if let clash = pendingReconcile {                    // the clash goes first, by itself; the round follows it
            if clash.players.contains(where: { declarations[$0.id] != nil }) {
                settleReconcile(force: true)
            } else {
                notice = "Waiting for " + clash.players.map(\.name).joined(separator: " and ") + " to settle the clash."
            }
            return
        }
        let moves = declarations
        let text = TableMoveRules.roundMessage(party, moves: moves)
        declarations = [:]
        stopPlanTimer()
        party.activeID = party.present.first?.id
        if party.mode.isOneShot {
            // A planning round or montage is one-shot: afterwards the table goes back to playing freely.
            let span = party.planSpan, mode = party.mode
            party.mode = .narrative
            party.planSpan = nil
            post(text, actors: Array(moves.keys), onFail: { [weak self] in
                self?.putMovesBack(moves)
                self?.updateParty { $0.mode = mode; $0.planSpan = span }
            })
            return
        }
        post(text, actors: Array(moves.keys), onFail: { [weak self] in self?.putMovesBack(moves) })
    }

    /// The moves of a round that didn't reach the DM, together with whatever players declared since.
    func putMovesBack(_ moves: [UUID: String]) {
        for (id, move) in moves where party.player(id) != nil {
            declarations[id] = TypedText.adding(declarations[id] ?? "", to: move)
        }
    }

    // MARK: Reaction beats

    static let reactionAnswers = ["goes along", "objects", "wants to do something else"]

    func react(_ id: UUID, _ answer: String) {
        guard let asked = party.reaction else { return }
        logEvent(.reaction, player: id, answer)
        // "Something else": they'll say what, and their next message carries everyone's reactions.
        let other = answer == Self.reactionAnswers[2]
        keepParty { p in
            guard p.reaction?.proposal == asked.proposal else { return }
            p.reaction?.answers[id.uuidString] = answer
            if other { p.activeID = id }
        }
        if !other { settleReaction() }
    }

    /// Tells the DM once everyone has reacted. While a turn is coming in it waits for its end (`settleWaiting`).
    func settleReaction() {
        guard let r = party.reaction, !r.answers.isEmpty, !isBusy, !closed else { return }
        let waiting = r.players.filter { pid in
            r.answers[pid.uuidString] == nil && (party.player(pid)?.present ?? false)
        }
        if waiting.isEmpty && !r.answers.values.contains(Self.reactionAnswers[2]) {
            post("Everyone has reacted.")
        }
    }

    /// What the players finished while the DM was busy, now that the turn is over: a skip, the interviews, everyone's
    /// reactions, a clash's answers, a round with every move in, a vote with everyone's say. At most one of them
    /// goes; it makes the DM busy again.
    func settleWaiting() {
        guard !isBusy, !closed, !heldByCancel else { return }
        if skipAfterTurn {
            if phase != .speaking { skipNow() }          // still being read: narrationFinished does it
            return
        }
        finishInterviews()
        settleReaction()
        if pendingReconcile != nil {
            settleReconcile()                            // only the players in the clash answer; the round waits
        } else if TableMoveRules.roundReady(party, declared: Set(declarations.keys)) {
            resolveEncounter()
        }
        settleChoice()
    }

    // MARK: Skip and secrets

    /// Asks to move past a moment. Alone, or with only one person here live, it skips right away.
    /// Otherwise the players who are here vote, and who asked stays hidden.
    func requestSkip(by id: UUID?) {
        guard !inLobby else { return }                         // nothing to skip yet
        let voters = party.present.map(\.id)
        guard party.isMultiplayer, voters.count > 1 else { skipNow(); return }
        if party.skipVote != nil {
            if let id { voteSkip(id, true) }
            return
        }
        var vote = SkipVote(voters: voters)
        vote.ends = party.voteLimit.map { Date().addingTimeInterval(Double($0) * 60) }
        if let id, voters.contains(id) { vote.votes[id.uuidString] = true }
        updateParty { $0.skipVote = vote }
        skipTimer?.cancel()
        skipTimer = nil
        if let ends = vote.ends {
            skipTimer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(0, ends.timeIntervalSinceNow) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.settleSkipVote(timeUp: true)
            }
        }
        settleSkipVote(timeUp: false)
    }

    func voteSkip(_ id: UUID, _ yes: Bool) {
        guard var v = party.skipVote, v.voters.contains(id) else { return }
        logEvent(.vote, player: id, "skip", detail: yes ? "yes" : "no")
        v.votes[id.uuidString] = yes
        updateParty { $0.skipVote = v }
        settleSkipVote(timeUp: false)
    }

    /// Decides the vote once enough players have answered or the time is up.
    func settleSkipVote(timeUp: Bool) {
        guard let v = party.skipVote else { return }
        // A player who left stops counting, so the vote never waits on someone who isn't here.
        let here = Set(party.present.map(\.id))
        var vote = v
        vote.voters = v.voters.filter { here.contains($0) }
        let keep = Set(vote.voters.map(\.uuidString))
        vote.votes = v.votes.filter { entry in keep.contains(entry.key) }
        guard let skip = vote.outcome(timeUp: timeUp || (vote.ends.map { $0 <= Date() } ?? false)) else {
            if vote != v { updateParty { $0.skipVote = vote } }
            return
        }
        skipTimer?.cancel()
        skipTimer = nil
        updateParty { $0.skipVote = nil }
        guard skip else { notice = "The table voted to keep going."; return }
        if isBusy {
            skipAfterTurn = true
            notice = "The table voted to skip. It happens after this turn."
        } else {
            notice = "The table voted to skip."
            skipNow()
        }
    }

    /// Moves past the moment, without saying who asked or why.
    func skipNow() {
        guard !closed else { return }
        if isBusy {
            skipAfterTurn = true
            notice = "The skip happens after this turn."
            return
        }
        skipAfterTurn = false
        post("[[skip]] Someone at the table wants to skip this moment. Move past it or fade out now, without asking who or why, and keep it out of the story from here on.")
    }

    func openSecret(for id: UUID) { privateScreen = PrivateScreen(playerID: id, composing: true) }

    /// A move only the DM and that player know about.
    func sendSecret(from id: UUID, _ typed: String) {
        guard let p = party.player(id) else { return }
        if inLobby { notice = "Start the story from the lobby first."; return }
        // Whatever can't go now stays on the private screen, which closes only once the move is on its way.
        if TypedText.isOverLimit(typed) { notice = TypedText.tooLong; return }
        if party.choice == nil && isBusy { notice = "The DM is still writing. Send it when the turn arrives."; return }
        if party.choice == nil && settings.apiKey.isEmpty { notice = "Add your Anthropic API key in Settings first."; return }
        if let c = party.choice, !p.present, c.decider != id, !c.voters.contains(id) {
            notice = "The table is voting without \(p.name). Send it when the vote is over."; return
        }
        let text = TypedText.clean(typed)
        privateScreen = nil
        // Only what's going now leaves the screen's draft, and before an earlier move's words can come back to it.
        func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let kept = secretDrafts[id], trimmed(TypedText.clean(kept)) == trimmed(text) { secretDrafts[id] = nil }
        sendingAgain(text, by: id)
        // During a Party choice a secret move is that player's Meanwhile move, so it doesn't end the vote.
        if party.choice != nil { choose(.meanwhile(text), by: id); return }
        postSecret("[[secret from \(p.name)]] \(p.label) does this in secret, so only they and the DM know: " + TypedText.marked(text, by: p.label), from: id, words: text)
    }

    /// When it fails, "Try again" sends the same words once more, without showing them to whoever holds the phone.
    private func postSecret(_ message: String, from id: UUID, words: String, away: Bool? = nil) {
        let away = away ?? !playsHere(id)         // now: that phone may be gone by the time it fails
        post(message, actors: [id], words: words, away: away, onFail: { [weak self] in
            guard let self else { return }
            if self.error != nil { self.error = "A secret move didn't go through. Try again sends it once more." }
            self.unsent = UnsentMove(player: id, words: words, secret: true, away: away)
            self.retryFailed = { [weak self] in
                self?.unsent = nil                // the retry carries the words
                self?.postSecret(message, from: id, words: words, away: away)
            }
        })
    }

    /// The words of a move that failed are on their way once more, typed or tapped again by the same player: they
    /// don't come back as well.
    func sendingAgain(_ words: String, by id: UUID?) {
        if let u = unsent, u.player == id, u.words == words { unsent = nil }
    }

    /// Saves the unsent words once the typing pauses.
    func unsentChanged() {
        guard unsentSave == nil else { return }
        unsentSave = Task { try? await Task.sleep(for: .seconds(0.5)); self.saveUnsent() }
    }

    func saveUnsent() {
        unsentSave?.cancel()
        unsentSave = nil
        let now = UnsentWords(draft: draft, secrets: secretDrafts, confessions: confessDrafts,
                              moves: [unsent, sending].compactMap { $0 }, turnStart: sending == nil ? nil : sendingFrom)
        guard now != savedUnsent else { return }
        savedUnsent = now
        store.saveUnsentWords(now, for: story)
    }

    /// "Try again" wasn't used, or the turn was stopped: the words go back to whoever wrote them, and nobody else
    /// sees them.
    func giveBackUnsent() {
        guard let u = unsent else { return }
        unsent = nil
        retryFailed = nil
        repeats = RepeatGuard()                  // the same words may be sent again
        giveBack(u)
        saveUnsent()                             // it isn't waiting any more: opening the story doesn't give it back again
    }

    func giveBack(_ u: UnsentMove) {
        // Its player has left the table meanwhile: the host gets the words, unless they were a secret.
        if let id = u.player, party.player(id) == nil {
            if u.secret { notice = "A secret move from a player who left didn't go." }
            else { draft = TypedText.adding(draft, to: u.words) }
            return
        }
        if u.away, let id = u.player {
            giveBack(u.words, to: id, "This didn't reach the DM. Send it again if it still fits:")
        } else if u.secret, let id = u.player {
            secretDrafts[id] = TypedText.adding(secretDrafts[id] ?? "", to: u.words)
            notice = "A move didn't go. Its words are kept in Secret move."
        } else {
            draft = TypedText.adding(draft, to: u.words)
        }
    }

    // MARK: Private messages

    /// Shows the pass-the-phone screen if a player here has private messages waiting.
    @discardableResult
    func offerPrivateScreen() -> Bool {
        guard party.isMultiplayer, privateScreen == nil,
              let p = party.present.first(where: { !$0.unread.isEmpty && !table.hasPhone($0.id) && $0.deviceID == nil }) else { return false }
        privateScreen = PrivateScreen(playerID: p.id)
        return true
    }

    func markRead(_ id: UUID) {
        let seen = Set((party.player(id)?.unread ?? []).map(\.id))      // not one that comes later
        guard !seen.isEmpty else { return }
        keepParty { $0.update(id) { p in for i in p.inbox.indices where seen.contains(p.inbox[i].id) { p.inbox[i].read = true } } }
    }

    /// Closes the private screen and shows the next player's, or carries on.
    func closePrivateScreen() {
        if let s = privateScreen, !s.composing { markRead(s.playerID) }
        privateScreen = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)       // let the sheet close first
            if !offerPrivateScreen(), handsFreeActive, phase == .idle, !story.chapterComplete { listenAutomatically() }
        }
    }

    /// Says a short line in the narrator's voice, then listens again when hands-free is on.
    func cue(_ text: String) {
        keepWaitingWords()
        cancelPendingSend()
        listener.stop()
        phase = .speaking
        narrator.speakAll(text)
    }

    // MARK: Helpers

    /// "Ana: I open the door", "Ana, B" or "this is Ana, ..." -> (Ana, "I open the door").
    func speakerPrefix(_ heard: String) -> (PartyPlayer, String)? {
        var s = heard.trimmingCharacters(in: .whitespaces)
        for lead in ["this is ", "it's ", "its "] where s.lowercased().hasPrefix(lead) { s = String(s.dropFirst(lead.count)) }
        let lower = s.lowercased()
        let names = party.players.flatMap { p in [p.name, p.character].filter { !$0.isEmpty }.map { ($0.lowercased(), p) } }
            .sorted { $0.0.count > $1.0.count }
        for (name, p) in names where lower.hasPrefix(name) {
            var rest = s.dropFirst(name.count)
            guard let first = rest.first, ":,. ".contains(first) else { continue }
            if rest.lowercased().hasPrefix(" here") { rest = rest.dropFirst(5) }
            let words = rest.trimmingCharacters(in: CharacterSet(charactersIn: ":,.").union(.whitespaces))
            return words.isEmpty ? nil : (p, words)
        }
        return nil
    }

    /// What the transcript shows for a player message: a secret move leaves no line, a skip names no one.
    nonisolated static func publicView(of text: String) -> String {
        if text.hasPrefix("[[skip]]") { return "Someone asked to skip this moment." }
        if text.hasPrefix("[[party choice]]") { return PartyChoice.publicSummary(text) }
        if text.hasPrefix("[[your call]]") { return YourCallRules.publicView(text) }
        if text.hasPrefix("[[secret from ") { return "" }      // nothing: that there was one is a secret too
        return text
    }
}
