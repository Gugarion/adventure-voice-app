import Foundation

/// Talking on a joined phone, the same way as on the host's: the mic with Cancel and Send, a spoken reply held
/// for a moment before it goes, listening automatically after the story is read, and the voice commands.
extension TableGuest {
    /// Called once from init.
    func setUpTalk() {
        talk.onHeard = { [weak self] heard in self?.heard(heard) }
        talk.onKeep = { [weak self] words in self?.keepHeard(words) }
        talk.beforeListening = { [weak self] in self?.narrator.stop() }
        talk.onSending = { [weak self] in self?.narrator.sayBrief("Sending.") }
        talk.onProblem = { [weak self] text in
            guard let self else { return }
            self.notice = text
            if self.talk.handsFree { self.narrator.sayBrief(text) }
        }
        talk.mayListen = { [weak self] in
            guard let self, let s = self.state, s.you != nil else { return false }
            return !self.narrator.isSpeaking && (!s.busy || s.mode.collectsMoves || self.usesCloud)
        }
        // "Downloading the Kokoro voice", "waits for Wi-Fi": without these, a joined phone whose voice wasn't
        // ready just stayed silent, with no word why.
        narrator.onNotice = { [weak self] text in self?.notice = text }
        narrator.onFinished = { [weak self] in
            guard let self, self.talk.handsFree, self.state?.you != nil else { return }
            self.talk.listenAutomatically()
        }
    }

    /// Words that didn't go to the host: they wait in the text box, under anything already there.
    func keep(_ text: String) { draft = TypedText.adding(text, to: draft) }

    /// Spoken words that didn't go. A confessional or a Meanwhile move waits on its own screen, so it never goes to
    /// the whole table from the text box. `why`: the reason they didn't go, which stays on the screen.
    func keepHeard(_ text: String, why: String? = nil) {
        func say(_ where_: String) { notice = [why, where_].compactMap { $0 }.joined(separator: " ") }
        switch VoiceCommand.parse(text) {
        case .confess(let thought):
            confessDraft = TypedText.adding(thought, to: confessDraft)
            say("Your words are kept in Confessional.")
        case .meanwhile(let move) where state?.choice != nil:
            secretDraft = TypedText.adding(move, to: secretDraft)
            say("Your words are kept in Secret move.")
        default:
            if let why { notice = why }
            keep(text)
        }
    }

    /// Sends a move to the host, unless the DM is still busy with the last one (then it goes back in the text box).
    @discardableResult
    func say(_ text: String) -> Bool {
        // Too long for one turn (a long dictation): it waits in the text box to be shortened, never cut.
        if TypedText.isOverLimit(text) {
            notice = TypedText.tooLong
            keep(text)
            return false
        }
        // Still making their character: the words answer the DM's interview.
        if let s = state, let me = s.you, s.interview != nil, (s.creating ?? []).contains(me.id) {
            if s.interviewThinking == true {
                notice = "The DM is still writing the next question. Send it when it arrives."
                keep(text)
                return false
            }
            guard send(.interview(text)) else { keep(text); return false }
            return true
        }
        // Sent now, it would turn up as an idea in the story's first vote.
        if state?.lobby == true {
            notice = "The host hasn't started the story yet."
            keep(text)
            return false
        }
        if let s = state, s.busy && !s.mode.collectsMoves && !usesCloud {
            notice = "The DM is still telling the story. Try again in a moment."
            keep(text)
            return false
        }
        guard send(.say(text)) else { keep(text); return false }
        return true
    }

    /// What the mic heard: a command this phone handles, or a move for the story.
    func heard(_ heard: String) {
        if TypedText.isOverLimit(heard) { keepHeard(heard, why: TypedText.tooLong); return }      // it waits, whole
        let options = state?.entries.last(where: \.dm)?.options ?? []
        let me = state?.you?.id
        let command = VoiceCommand.parse(heard, options: options.map(\.letter), inVote: state?.skipVote != nil,
                                         inCall: me != nil && state?.call?.player == me, inChoice: state?.choice != nil,
                                         confirming: pendingVoiceTakeBack)
        if case .confirm = command {} else { pendingVoiceTakeBack = false }   // a yes only answers the question just asked
        switch command {
        case .repeatLast:
            if let last = state?.entries.last(where: \.dm) { prepareNarrator(); narrator.speakAll(last.spoken ?? last.text) }
        case .handsFreeOff:
            talk.handsFree = false
        case .stopReading:
            narrator.stop()
        case .skip:
            send(.skip)
        case .vote(let yes):
            if state?.skipVote != nil { send(.skipVote(yes)) } else { deliverMove(heard) }
        case .ask(let question):
            if !askAloud(question) { keepHeard(heard, why: notice) }
        case .option(let letter):
            if let o = options.first(where: { $0.letter == letter }) { deliverMove("\(o.letter)) \(o.text)") } else { deliverMove(heard) }
        case .agree:
            say("OK")
        case .dmPicks:
            if state?.choice != nil { send(.choice(.vote(PartyChoice.dmPicks))); Haptics.accepted() } else { deliverMove(heard) }
        case .meanwhile(let move):
            if state?.choice != nil {
                guard send(.choice(.meanwhile(move))) else { keepHeard(heard, why: notice); return }
                narrator.sayBrief("Meanwhile move noted.")
                Haptics.accepted()
            } else {
                deliverMove(heard)
            }
        case .confess(let thought):
            guard send(.confess(thought)) else { keepHeard(heard, why: notice); return }
            narrator.sayBrief("The DM has it.")
            Haptics.accepted()
        case .help:
            prepareNarrator()
            narrator.speakAll(VoiceCommand.spokenHelp(host: false))
        case .undo:
            if state?.takeBack == true {
                pendingVoiceTakeBack = true
                prepareNarrator()
                narrator.speakAll("Take back your last move? Say yes or no.")
            } else {
                narrator.sayBrief("There's nothing to take back.")
            }
        case .paintAgain:
            if state?.canPaint == true, let last = state?.entries.last(where: \.dm) {
                send(.wantPicture(last.id))
                narrator.sayBrief("Asked the host's phone to paint it again.")
            } else {
                narrator.sayBrief("The host's phone isn't painting pictures right now.")
            }
        case .confirm(let yes):
            pendingVoiceTakeBack = false
            if yes { send(.takeBack) } else { narrator.sayBrief("Kept.") }
        case .nextChapter, .resolve, .say:
            deliverMove(heard)          // starting chapters and resolving rounds are the host's
        }
    }

    private func deliverMove(_ text: String) {
        talk.deliver(text, typed: text, review: { [weak self] in self?.keep($0) }) { [weak self] in self?.say(text) }
    }

    /// "Ask the DM ..." said aloud: the answer comes back privately and is read out when it arrives.
    @discardableResult
    func askAloud(_ question: String) -> Bool {
        guard send(.ask(question: question, term: nil)) else { return false }
        askedAloudAfter = state?.you?.inbox.last(where: { $0.question != nil })?.id ?? UUID()
        narrator.sayBrief("Asking the DM.")
        return true
    }

    /// Called with each new state: reads out the answer to a question asked aloud.
    func readAnswerIfAsked(_ s: TableState) {
        guard let before = askedAloudAfter,
              let answer = s.you?.inbox.last(where: { $0.question != nil }), answer.id != before else { return }
        askedAloudAfter = nil
        prepareNarrator()
        narrator.speakAll(answer.text)
    }
}
