import Foundation

// MARK: Starting with friends: the lobby, private character interviews and the Bonds round
// (the rules are in Core/Lobby.swift)

extension GameSession {
    /// The story is waiting in the lobby for the host to start it.
    var inLobby: Bool { story.lobby == true && messages.isEmpty }

    /// The host starts the story: shared setup first (the table votes on it), characters after.
    func startFromLobby() {
        guard inLobby else { return }
        // The lobby itself ends with the DM's first reply (runTurn), so a start that fails can be tried again.
        let names = party.present.map(\.name)
        let quick = story.openingNote ?? ""
        post(("Begin Chapter 1. " + quick).trimmingCharacters(in: .whitespaces)
             + (names.count > 1 ? "\n" + LobbyRules.setupNote(names: names) : ""))
    }

    /// Story-start interviews are running, so the story waits for them.
    var interviewsRunning: Bool { party.interviewsStart && !party.interviews.isEmpty }

    /// The DM finished the shared setup with [[interviews]]: every player here starts their private interview.
    func startInterviewsIfAsked() {
        guard party.isMultiplayer, !party.interviewsStart, latestDMTurn?.parsed?.startsInterviews == true else { return }
        var list = party.interviews                    // anyone already interviewing carries on
        for p in party.present where p.character.isEmpty && list[p.id.uuidString] == nil { list[p.id.uuidString] = Interview() }
        guard !list.isEmpty else { return }
        updateParty { $0.interviews = list; $0.interviewsStart = true }
        for id in list.keys.compactMap(UUID.init(uuidString:)) { interviewTurn(id) }
        finishInterviews()                             // everyone might already have a character
    }

    /// A player who joins a story under way makes their character in an interview of their own.
    func startLateInterview(_ id: UUID) {
        guard party.interviews[id.uuidString] == nil else { return }
        keepParty { $0.interviews[id.uuidString] = Interview() }
        interviewTurn(id)
    }

    /// Opening the story again: any interview whose DM reply was lost asks again.
    func resumeInterviews() {
        for (key, i) in party.interviews where !i.done && (i.lines.last?.dm ?? false) == false {
            if let id = UUID(uuidString: key) { interviewTurn(id) }
        }
    }

    /// A player's answer in their interview. False when it can't be taken now: the caller keeps the words.
    @discardableResult
    func interviewAnswer(_ raw: String, by id: UUID) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !TypedText.isOverLimit(text), var i = party.interviews[id.uuidString], !i.done,
              !interviewThinking.contains(id) else { return false }
        i.lines.append(InterviewLine(dm: false, text: text))
        keepParty { [i] in $0.interviews[id.uuidString] = i }
        interviewTurn(id)
        return true
    }

    /// An answer from another phone. One that arrives while the DM is still writing waits for it.
    func interviewAnswerFromPhone(_ text: String, by id: UUID) {
        interviewWaiting[id, default: []].append(text)
        if !interviewThinking.contains(id) { takeWaitingAnswers(id) }
    }

    /// The answers that waited for the DM go in now, each as its own line. If the character was finished
    /// meanwhile, their player hears that the words weren't used.
    private func takeWaitingAnswers(_ id: UUID) {
        let waiting = (interviewWaiting.removeValue(forKey: id) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !waiting.isEmpty else { return }
        if var i = party.interviews[id.uuidString], !i.done {
            i.lines += waiting.map { InterviewLine(dm: false, text: $0) }
            keepParty { [i] in $0.interviews[id.uuidString] = i }
            interviewTurn(id)
        } else {
            giveBack(waiting.joined(separator: "\n\n"), to: id,
                     "Your character was finished before this arrived, so it isn't part of them yet. "
                     + "Tell the DM in the story if it matters:")
        }
    }

    /// Asks the DM for the next interview question (or the finished character).
    func interviewTurn(_ id: UUID) {
        guard let p = party.player(id), let i = party.interviews[id.uuidString], !i.done, !interviewThinking.contains(id),
              !settings.apiKey.isEmpty else { return }
        interviewThinking.insert(id)
        let others = party.players.filter { $0.id != id }.map(\.name)
        let late = !party.interviewsStart
        let rules = LobbyRules.interviewRules(player: p.name, others: others, lateJoiner: late)
        let context = askContext(asker: id)
        let limits = [p.hardLines.isEmpty ? nil : "Hard lines for this player: \(p.hardLines)."].compactMap { $0 }.joined()
        let instructions = DMInstructions([
            .init(text: rules),
            .init(text: context + (limits.isEmpty ? "" : "\n\n" + limits), reuse: .minutes),
        ])
        var messages: [DMMessage] = [.table("Start my character interview.")]
        for line in i.lines { messages.append(line.dm ? DMMessage(.dm, [.text(line.text)]) : .table(line.text)) }
        let dm = settings.dm
        Task { [weak self] in
            defer {
                self?.interviewThinking.remove(id)
                self?.takeWaitingAnswers(id)
            }
            do {
                let text = try await dm.answer(instructions, messages).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let self, !text.isEmpty, var now = self.party.interviews[id.uuidString] else { return }
                now.lines.append(InterviewLine(dm: true, text: text))
                now.character = LobbyRules.parseCharacter(text)
                self.keepParty { [now] in $0.interviews[id.uuidString] = now }
                if let d = now.character { self.interviewDone(id, d) }
            } catch {
                self?.error = "\(p.name)'s character interview stopped: \(error.localizedDescription)"
            }
        }
    }

    /// A finished interview: the character goes on the player, and the Bonds round starts once everyone's done.
    private func interviewDone(_ id: UUID, _ d: CharacterDraft) {
        guard let p = party.player(id) else { return }
        keepParty {
            $0.update(id) { pl in
                pl.character = d.name
                if pl.profile.isEmpty { pl.profile = d.summary }
            }
        }
        if !party.interviewsStart {
            // Joined a story under way: the DM hears with the next message, and the story never waited.
            // The interview itself goes once their arc card is answered.
            keepParty { $0.notes.append(LobbyRules.lateJoinerNote(d, player: p.name)) }
            return
        }
        saveParty()
        heldByCancel = false
        settleWaiting()
    }

    /// Once every player here has made their character (or the host goes on), the DM gets them all and runs
    /// the Bonds round. The interviews are deleted then; nothing of them is kept.
    func finishInterviews(force: Bool = false) {
        guard interviewsRunning, !isBusy, !closed else { return }
        let here = Set(party.present.map(\.id))
        let open = party.interviews.filter { !$0.value.done }.compactMap { UUID(uuidString: $0.key) }
            .filter { here.contains($0) || isAwaited($0) }
        guard force || open.isEmpty, hasKey() else { return }
        let made = party.players.compactMap { p in party.interviews[p.id.uuidString]?.character.map { (player: p.name, draft: $0) } }
        let unfinished = party.players.filter { party.interviews[$0.id.uuidString]?.done == false }.map(\.name)
        let saved = party.interviews
        party.interviews = [:]
        party.interviewsStart = false
        saveParty()
        post(LobbyRules.bondsMessage(made: made, unfinished: unfinished), carriesWaiting: true, onFail: { [weak self] in
            self?.updateParty { $0.interviews.merge(saved) { now, _ in now }; $0.interviewsStart = true }
            self?.retryFailed = { [weak self] in self?.finishInterviews(force: true) }
        })
    }

    /// The arc card a finished interview suggests for a player, until they fill in their own.
    func suggestedArc(for id: UUID) -> ArcCard? { party.interviews[id.uuidString]?.character?.arc }
}
