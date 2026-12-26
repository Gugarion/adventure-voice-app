import Foundation

// Listening on the host's phone: hands-free listening after narration, hearing again once on silence,
// voice commands, and a spoken reply held for a moment before it goes. The stored state is in GameSession.swift.
extension GameSession {
    // MARK: Hands-free

    func narrationFinished() {
        guard phase == .speaking else { return }
        phase = .idle
        platform.makeVoices()
        if skipAfterTurn { skipNow(); return }
        if offerPrivateScreen() { return }
        if handsFreeActive && !story.chapterComplete { listenAutomatically() }
    }

    /// Opens the mic after a short pause and a tone, so it's clear when it starts hearing the room.
    func listenAutomatically(retry: Bool = false) {
        cancelAutoListen()
        if !retry { relistened = false }
        // Never open the mic by itself while the player is in another app.
        guard appPresence() == .active else { return }
        listenSoon = true
        autoListenTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, !Task.isCancelled, self.listenSoon else { return }
            self.listenSoon = false
            guard self.phase == .idle, self.pendingSend == nil, self.privateScreen == nil else { return }
            platform.playListenTone()     // the system's "begin recording" tone
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, self.phase == .idle else { return }
            self.listen(auto: true)
        }
    }

    /// The mic heard nothing: when it opened by itself, listen once more with the tone; then wait for a tap.
    func heardNothing() {
        if phase == .listening { phase = .idle }
        if skipAfterTurn && !isBusy { sendWaitingSkip(); return }
        if autoListening && !relistened && handsFreeActive && phase == .idle {
            relistened = true
            listenAutomatically(retry: true)
        } else {
            relistened = false
            if phase == .idle { platform.makeVoices() }      // nobody is talking: time for it
        }
    }

    func cancelAutoListen() {
        autoListenTask?.cancel()
        autoListenTask = nil
        listenSoon = false
    }

    func listen(auto: Bool = false) {
        cancelAutoListen()
        autoListening = auto
        if !auto { relistened = false }
        keepWaitingWords()
        cancelPendingSend()
        narrator.stop()
        platform.stopMakingVoices()
        Task {
            guard await listener.requestPermissions() else {
                error = "Allow the microphone and speech recognition in Settings to talk to the story."
                return
            }
            do { try listener.start(); phase = .listening; platform.haptic(.micOpens) }
            catch { self.error = error.localizedDescription; phase = .idle }
        }
    }

    /// Stops the mic and throws away what it has heard so far. Nothing is sent. Only changes the phase if it was listening, so tapping the text box while the
    /// story is being read doesn't knock narration's state to idle.
    func stopListening() {
        cancelAutoListen()
        if listener.isListening { listener.stop() }
        if phase == .listening {
            phase = .idle
            sendWaitingSkip()
        }
    }

    /// Cancels the DM's turn that's on its way. The conversation goes back to before it, and the
    /// player's words go back into the text box.
    func cancelTurn() {
        guard turnRunning else { return }
        turnTask?.cancel()
    }

    // MARK: Spoken replies waiting to go

    /// What to do with a reply the mic heard, by the "After I stop talking" setting.
    /// `typed` is what goes in the text box if it's held back.
    func deliverHeard(_ shown: String, typed: String, _ send: @escaping () -> Void) {
        // Hands-free, the player hears that it went.
        let action = { [weak self] in
            if self?.handsFreeActive == true { self?.narrator.sayBrief("Sending.") }
            send()
        }
        switch settings.sendMode {
        case .now:
            action()
        case .review:
            draft = TypedText.adding(typed, to: draft)
        case .hold:
            cancelPendingSend()
            pendingSend = shown
            pendingDraft = typed
            pendingAction = action
            let seconds = max(1, Int(settings.sendHoldSeconds.rounded()))
            pendingSecondsLeft = seconds
            pendingTask = Task { [weak self] in
                for left in stride(from: seconds, to: 0, by: -1) {
                    guard let self, !Task.isCancelled else { return }
                    self.pendingSecondsLeft = left
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                guard let self, !Task.isCancelled else { return }
                self.sendPendingNow()
            }
        }
    }

    func sendPendingNow() {
        guard let action = pendingAction else { return }
        clearPending()
        action()
    }

    /// Drops the held reply. Nothing is sent.
    func cancelPendingSend() { clearPending() }

    /// Moves the held reply into the text box to change it.
    func editPendingSend() {
        guard pendingAction != nil else { return }
        draft = TypedText.adding(pendingDraft, to: draft)
        clearPending()
    }

    /// Something else is about to close the mic or go to the DM: a reply waiting to go, and words still being
    /// heard, move to the text box instead of being lost.
    func keepWaitingWords() {
        if pendingAction != nil { draft = TypedText.adding(pendingDraft, to: draft) }
        if listener.isListening { keepHeard(listener.transcript) }
    }

    /// Spoken words that didn't go. A confessional or a Meanwhile move waits on its own screen, so it never goes to
    /// the whole table from the text box.
    private func keepHeard(_ text: String) {
        switch VoiceCommand.parse(text) {
        case .confess(let thought):
            confessDraft = TypedText.adding(thought, to: confessDraft)
            notice = "Your words are kept in Confessional."
        case .meanwhile(let move) where party.choice != nil && choiceVoter != nil:
            guard let id = choiceVoter else { return }
            secretDrafts[id] = TypedText.adding(move, to: secretDrafts[id] ?? "")
            notice = "Your words are kept in Secret move."
        default:
            draft = TypedText.adding(text, to: draft)
        }
    }

    /// The text box was tapped while a reply waited or the mic was open: the words so far go in the box to finish
    /// by hand.
    func typeInstead() {
        keepWaitingWords()
        cancelPendingSend()
        stopListening()
    }

    func clearPending() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingAction = nil
        pendingSend = nil
        pendingDraft = ""
        pendingSecondsLeft = 0
    }

    /// Skip the rest of the narration and start listening right away.
    /// Stop while the story is read: the reading stops, and that's all. The mic opens only when it's tapped.
    func stopReading() {
        cancelAutoListen()
        narrator.stop()
        if phase == .speaking {
            phase = .idle
            platform.makeVoices()
        }
        sendWaitingSkip()
    }

    func repeatLast() {
        guard let last = latestDMTurn else { return }
        speak(last)
    }

    func speak(_ entry: Entry) {
        guard entry.parsed != nil else { return }
        phase = .speaking
        narrator.speakAll(entry.text)          // the raw text keeps the speaker tags; the scene line is skipped
    }

    func handleHeard(_ heard: String, named: Bool = false) {
        phase = .idle
        relistened = false
        if TypedText.isOverLimit(heard) { keepHeard(heard); notice = TypedText.tooLong; return }
        let options = currentOptions          // the speaker's own options in an encounter or planning round
        let call = pendingCall.flatMap { c in !party.isMultiplayer || playsHere(c.player.id) ? c : nil }
        let command = VoiceCommand.parse(heard, options: options.map(\.letter), inVote: party.skipVote != nil,
                                         inCall: call != nil, inChoice: party.choice != nil, confirming: pendingVoiceUndo != nil)
        if case .confirm = command {} else { pendingVoiceUndo = nil }      // a yes only answers the question just asked
        if handleGroupCommand(command, call: call?.player.id) { return }
        switch command {
        case .repeatLast: repeatLast(); return
        case .handsFreeOff: handsFreeActive = false; return
        case .stopReading: stopReading(); return
        case .skip: requestSkip(by: party.active?.id); return
        case .vote(let yes):
            if party.skipVote != nil, let id = party.active?.id ?? party.hostID { voteSkip(id, yes) }
            return
        case .nextChapter where awaitingNextChapter:
            beginNextChapter(); return
        case .resolve where party.isMultiplayer && party.mode.collectsMoves:
            resolveEncounter(); return
        case .resolve where party.choice != nil:
            goOnWithoutThem(); return
        case .ask(let question):
            askAloud(question); return
        case .paintAgain:
            paintAgainAloud(); return
        case .option(let letter):
            if let o = options.first(where: { $0.letter == letter }) {
                deliverHeard("\(o.letter)) \(o.text)", typed: "\(o.letter)) \(o.text)") { [weak self] in self?.choose(o) }
                return
            }
        default:
            break
        }
        if party.isMultiplayer && !named {
            // "Ana: I open the door", "Ana, B", "this is Ana, ..." switches to that player first.
            if let named = speakerPrefix(heard) {
                setActive(named.0.id)
                handleHeard(named.1, named: true)
                return
            }
        }
        deliverHeard(heard, typed: heard) { [weak self] in self?.send(heard) }
    }

    /// The spoken commands for group moments, help and undo. True when the command was handled here.
    private func handleGroupCommand(_ command: VoiceCommand, call: UUID?) -> Bool {
        switch command {
        case .agree:
            guard let call else { return false }
            answerCall("OK", by: call)
        case .dmPicks:
            guard let v = choiceVoter else { return false }
            choose(.vote(PartyChoice.dmPicks), by: v)
            platform.haptic(.accepted)
        case .meanwhile(let move):
            guard party.choice != nil, let v = choiceVoter else { return false }
            choose(.meanwhile(move), by: v)
            narrator.sayBrief("Meanwhile move noted.")
            platform.haptic(.accepted)
        case .confess(let thought):
            confess(thought, by: party.active?.id)
            narrator.sayBrief("The DM has it.")
            platform.haptic(.accepted)
        case .help:
            phase = .speaking
            narrator.speakAll(VoiceCommand.spokenHelp(host: true))      // listens again afterwards in hands-free
        case .undo:
            guard canUndo, let last = rewindList.last else {
                narrator.sayBrief("There's nothing to undo.")
                return true
            }
            pendingVoiceUndo = last.id
            phase = .speaking
            narrator.speakAll("Undo \(last.label)? Say yes or no.")
        case .confirm(let yes):
            guard let id = pendingVoiceUndo else { return false }
            pendingVoiceUndo = nil
            if yes { requestUndo(to: id) } else { narrator.sayBrief("Kept.") }
        default:
            return false
        }
        return true
    }

    /// "Ask the DM ..." said aloud: the answer is read out, and nothing changes in the story.
    func askAloud(_ question: String) {
        let asker = party.isMultiplayer && party.active?.id != party.hostID ? party.active?.id : nil
        narrator.sayBrief("Asking the DM.")
        Task { [weak self] in
            guard let self else { return }
            do {
                let answer = try await self.askDM(question, asker: asker)
                guard self.phase == .idle else { return }
                self.phase = .speaking
                self.narrator.speakAll(answer)          // listens again afterwards when hands-free is on
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
