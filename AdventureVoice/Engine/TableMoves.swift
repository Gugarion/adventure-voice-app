import Foundation

extension TableMove {
    /// The player's move in a message from another phone, or nil for anything else (claims, requests...).
    init?(_ m: TableMessage) {
        switch m {
        case .say(let t): self = .say(t)
        case .secret(let t): self = .secret(t)
        case .react(let a): self = .react(a)
        case .skip: self = .skip
        case .skipVote(let y): self = .skipVote(y)
        case .readInbox: self = .readInbox
        case .ask(let q, let term): self = .ask(question: q, term: term)
        case .present(let h): self = .present(h)
        case .limits(let d, let h, let a): self = .limits(dials: d, hardLines: h, autopilot: a)
        case .objectUndo: self = .objectUndo
        case .agreeUndo: self = .agreeUndo
        case .characterPhoto(let d): self = .characterPhoto(d)
        case .characterLook(let t, let c): self = .characterLook(t, changed: c)
        case .choice(let a): self = .choice(a)
        case .retouch(let e, let f, let o): self = .retouch(entry: e, fix: f, outcome: o)
        case .arc(let card): self = .arc(card)
        case .confess(let t): self = .confess(t)
        case .interview(let t): self = .interview(t)
        case .mood(let e): self = .mood(e)
        case .reactOption(let turn, let letter, let emoji): self = .reactOption(turn: turn, letter: letter, emoji: emoji)
        case .proposeStyle(let s): self = .proposeStyle(s)
        case .styleVote(let y): self = .styleVote(y)
        case .face(let r): self = .face(r)
        case .faceSource(let ofPlayer, let about): self = .faceSource(ofPlayer: ofPlayer, about: about)
        case .takeBack: self = .takeBack
        case .wantPicture(let e): self = .wantPicture(e)
        case .pronounce(let t): self = .pronounce(t)
        case .correct(let t): self = .correct(t)
        case .state, .notice, .picture, .voiceClip, .chapter, .claim, .newPlayer, .wantPictures, .wantVoices, .wantChapter, .display, .leave:
            return nil
        }
    }
}

/// One place where moves from other phones change the story, whichever way they arrived.
extension GameSession {
    /// Words that couldn't be used go back to the player who wrote them, on their own phone, with why.
    func giveBack(_ words: String, to id: UUID, _ why: String, turn: UUID? = nil) {
        if let turn, party.player(id)?.inbox.contains(where: { $0.turn == turn && $0.holds(words) }) == true { return }
        let beat = PrivateBeat(text: why + "\n\n" + words, returned: true, turn: turn)
        keepParty { $0.update(id) { $0.inbox.append(beat) } }
    }

    /// A move made between turns replaces that player's last one. If one was already on its way in a turn that fails,
    /// both are kept.
    private func keepOwnTime(_ moves: WritableKeyPath<Party, [String: String]>, _ text: String, by id: UUID) {
        let key = id.uuidString
        let replaced = party[keyPath: moves][key]
        updateParty { $0[keyPath: moves][key] = text }
        ownTimeHeld = false
        alsoIfPutBack {
            let was = $0[keyPath: moves][key] ?? ""
            // Without the one this replaces, whether it stands alone or after the move that failed.
            let kept = replaced.map { old in was == old ? "" : was.hasSuffix("\n" + old) ? String(was.dropLast(old.count + 1)) : was } ?? was
            $0[keyPath: moves][key] = TypedText.adding(text, to: kept)
        }
    }

    /// Does what TableMoveRules decided. Returns false when the DM is busy and the move has to wait.
    @discardableResult
    func perform(_ action: TableAction) -> Bool {
        if closed || outdated { return false }        // it waits for whoever opens the story next
        switch action {
        case .none:
            break
        case .act(let id, let text):
            let key = RepeatGuard.key("act", player: id, text)
            guard !repeats.isRepeat(key) else { return true }        // already taken: drop the copy
            guard act(as: id, text) else { return false }            // the DM is busy: it comes back later
            repeats.note(key)
        case .secret(let id, let text):
            guard !isBusy, !inLobby, !settings.apiKey.isEmpty else { return false }
            guard repeats.allow(RepeatGuard.key("secret", player: id, text)) else { return true }
            sendSecret(from: id, text)
        case .ownTimeMove(let id, let text):
            logMove(text, by: id)
            keepOwnTime(\.ownTimeMoves, text, by: id)
        case .ownTimeSecret(let id, let text):
            keepOwnTime(\.ownTimeSecrets, text, by: id)
        case .react(let id, let answer):
            react(id, answer)
        case .requestSkip(let id):
            requestSkip(by: id)
        case .ownTimeSkip(let id):
            keepParty { $0.ownTimeSkips.append(id.uuidString) }
            ownTimeHeld = false
        case .voteSkip(let id, let yes):
            voteSkip(id, yes)
        case .ownTimeSkipVote(let id, let yes):
            keepParty { party in
                party.ownTimeSkips.removeAll { $0 == id.uuidString }
                if yes { party.ownTimeSkips.append(id.uuidString) }
            }
        case .markRead(let id):
            markRead(id)
        case .ask(let id, let question, let term):
            guard repeats.allow(RepeatGuard.key("ask", player: id, question + (term ?? ""))) else { break }
            answerQuestion(from: id, question, term: term)
        case .setPresent(let id, let here):
            setPresent(id, here)
            if here { presenceArrived(id) }
        case .setOwnTime(let id, let here):
            guard let p = party.player(id) else { break }
            keepParty { party in
                party.update(id) { pl in pl.ownTime = here }
                party.notes.append(here ? "\(p.name) is playing on their own time again."
                                        : "\(p.name) is taking a break. Keep their character with the group on autopilot.")
            }
            stopAwaiting(id)
        case .limits(let id, let dials, let hardLines, let autopilot):
            keepParty { party in party.update(id) { pl in pl.dials = dials; pl.hardLines = hardLines; pl.autopilot = autopilot } }
        case .objectUndo(let id):
            objectToUndo(by: id)
        case .agreeUndo(let id):
            agreeToUndo(by: id)
        case .characterPhoto(let id, let data):
            pictures.receivePhoto(data, from: id)
        case .characterLook(let id, let text, let changed):
            lookFromPlayer(id, text, changed: changed)
        case .choice(let id, let a):
            choose(a, by: id)
        case .retouch(let id, let entry, let fix, let outcome):
            retouch(entry, fix: fix, outcome: outcome, by: id)
        case .arc(let id, let card):
            setArc(card, for: id)
        case .confess(let id, let text):
            guard repeats.allow(RepeatGuard.key("confess", player: id, text)) else { break }
            confess(text, by: id)
        case .interview(let id, let text):
            interviewAnswerFromPhone(text, by: id)
        case .mood(let id, let emoji):
            moodReact(emoji, by: id)
        case .reactOption(let id, let turn, let letter, let emoji):
            reactToOption(turn: turn, letter: letter, emoji: emoji, by: id)
        case .proposeStyle(let id, let style):
            proposeStyle(style, by: id)
        case .styleVote(let id, let yes):
            voteStyle(id, yes)
        case .face(let id, let recipe):
            setFace(recipe, forPlayer: id)
        case .faceSource(let id, let ofPlayer, let about):
            setFaceSource(ofPlayer: ofPlayer, about: about, forPlayer: id)
        case .takeBack(let id):
            takeBack(by: id)
        case .wantPicture(_, let entry):
            paintForTable(entry)
        case .pronounce(let id, let sounds):
            pronounceFromPlayer(id, sounds)
        case .late(let id, let text):
            giveBack(text, to: id, "The vote closed before this reached the host, so the story doesn't have it. Send it again if it still fits:")
        case .tooLong(let id):
            let who = party.player(id)?.name ?? "A player"
            notice = "\(who) sent something too long for the app to take, so it wasn't used. Ask them to shorten it and send it again."
        case .correct(let id, let text):
            guard repeats.allow(RepeatGuard.key("correct", player: id, text)) else { break }
            addCorrection(text, by: id)
        }
        return true
    }
}
