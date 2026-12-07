import Foundation

// MARK: Starting with friends: the lobby, private character interviews and the Bonds round
// (the rules are in Core/Lobby.swift)

extension GameSession {
    /// The story is waiting in the lobby for the host to start it.
    var inLobby: Bool { story.lobby == true && messages.isEmpty }

    /// The host starts the story: shared setup first (the table votes on it), characters after.
    func startFromLobby() {
        guard inLobby else { return }
        story.lobby = nil
        store.save(story)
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
        party.interviews[id.uuidString] = Interview()
        saveParty()
        interviewTurn(id)
    }

    /// Opening the story again: any interview whose DM reply was lost asks again.
    func resumeInterviews() {
        for (key, i) in party.interviews where !i.done && (i.lines.last?.dm ?? false) == false {
            if let id = UUID(uuidString: key) { interviewTurn(id) }
        }
    }

    /// A player's answer in their interview.
    func interviewAnswer(_ raw: String, by id: UUID) {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(LobbyRules.maxAnswerLength))
        guard !text.isEmpty, var i = party.interviews[id.uuidString], !i.done, !interviewThinking.contains(id) else { return }
        i.lines.append(InterviewLine(dm: false, text: text))
        updateParty { $0.interviews[id.uuidString] = i }
        interviewTurn(id)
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
        let system: JSON = [
            ["type": "text", "text": .string(rules)],
            ["type": "text", "text": .string(context + (limits.isEmpty ? "" : "\n\n" + limits)), "cache_control": ["type": "ephemeral"]],
        ]
        var messages: [JSON] = [["role": "user", "content": .string("Start my character interview.")]]
        for line in i.lines { messages.append(["role": line.dm ? "assistant" : "user", "content": .string(line.text)]) }
        let client = settings.client
        Task { [weak self] in
            defer { self?.interviewThinking.remove(id) }
            do {
                let reply = try await client.stream(system: system, messages: messages, tools: [], maxTokens: 1500) { _ in }
                let text = reply.content.filter { $0["type"]?.stringValue == "text" }.compactMap { $0["text"]?.stringValue }
                    .joined().trimmingCharacters(in: .whitespacesAndNewlines)
                guard let self, !text.isEmpty, var now = self.party.interviews[id.uuidString] else { return }
                now.lines.append(InterviewLine(dm: true, text: text))
                now.character = LobbyRules.parseCharacter(text)
                self.updateParty { $0.interviews[id.uuidString] = now }
                if let d = now.character { self.interviewDone(id, d) }
            } catch {
                self?.error = "\(p.name)'s character interview stopped: \(error.localizedDescription)"
            }
        }
    }

    /// A finished interview: the character goes on the player, and the Bonds round starts once everyone's done.
    private func interviewDone(_ id: UUID, _ d: CharacterDraft) {
        guard let p = party.player(id) else { return }
        party.update(id) { pl in
            pl.character = d.name
            if pl.profile.isEmpty { pl.profile = d.summary }
        }
        if !party.interviewsStart {
            // Joined a story under way: the DM hears with the next message, and the story never waited.
            // The interview itself goes once their arc card is answered.
            party.notes.append(LobbyRules.lateJoinerNote(d, player: p.name))
            saveParty()
            return
        }
        saveParty()
        finishInterviews()
    }

    /// Once every player here has made their character (or the host goes on), the DM gets them all and runs
    /// the Bonds round. The interviews are deleted then; nothing of them is kept.
    func finishInterviews(force: Bool = false) {
        guard interviewsRunning, !isBusy else { return }
        let here = Set(party.present.map(\.id))
        let open = party.interviews.filter { !$0.value.done }.compactMap { UUID(uuidString: $0.key) }.filter { here.contains($0) }
        guard force || open.isEmpty else { return }
        let made = party.players.compactMap { p in party.interviews[p.id.uuidString]?.character.map { (player: p.name, draft: $0) } }
        let unfinished = party.players.filter { party.interviews[$0.id.uuidString]?.done == false }.map(\.name)
        let saved = party.interviews
        party.interviews = [:]
        party.interviewsStart = false
        saveParty()
        post(LobbyRules.bondsMessage(made: made, unfinished: unfinished), onFail: { [weak self] in
            self?.updateParty { $0.interviews = saved; $0.interviewsStart = true }
        })
    }

    /// The arc card a finished interview suggests for a player, until they fill in their own.
    func suggestedArc(for id: UUID) -> ArcCard? { party.interviews[id.uuidString]?.character?.arc }
}
