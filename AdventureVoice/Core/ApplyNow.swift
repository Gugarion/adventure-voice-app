import Foundation

/// "Apply now": the host sends what is waiting for the DM (players' "That's not right" corrections, the host's own
/// changes, new table rules) at once, out of turn, instead of with the next move. The DM answers with one short line
/// in [brackets] and, only when the changes made the options on screen wrong, a full replacement set of options.
///
/// The exchange is added to the chapter as two new messages; nothing earlier is edited, because the provider ties
/// its hidden reasoning (and the prompt cache) to the exact history. On screen the reply doesn't make a turn of its
/// own: its line shows as a small note under the turn it answers, and its options take the place of that turn's
/// (GameSession.rebuildEntries), so everything that reads "the current options" reads the new ones.
enum ApplyNow {
    /// The start of the hidden app note that opens the exchange. Also what its restore point says was sent.
    static let tag = "[[apply now]]"

    /// The longest DM note shown; a longer one is cut at a word.
    static let maxNoteLength = 400

    /// Whether a message from the table is the start of an Apply now exchange: the app's own note, never a player's words.
    static func isRequest(_ m: DMMessage) -> Bool {
        m.role == .table && m.parts.contains { if case .text(let t) = $0 { return t.hasPrefix(tag) }; return false }
    }

    /// The hidden note that tells the DM what this message is and how to answer it. The corrections and the host's
    /// changes follow it in the same message, in their usual notes; new table rules come as the standing block.
    static func dmNote(rulesChanged: Bool) -> String {
        var t = tag + " This is not a player's move. The host pressed Apply now to give you the changes in this message at once, out of turn. Do not advance the story or the story clock, and don't end the chapter. Check the changes against the story bible, the world and this chapter. Reply with one short line in [square brackets], written for the players, saying what changed (or, if a correction is wrong, that nothing needed to change and why). Never reveal anything from the DM Vault. Then, only if the changes make the options now on screen wrong or incomplete, give the full replacement set in the normal format (the three A) B) C) lines, or each player's own [[options: key]] blocks in a round that uses them). Otherwise write no options. No scene, no scene line and no speaker tags. You may call save_bible (only the sections that change), update_world, save_looks or change_look to record the corrected facts now. If a check-in ([[your call]]) is waiting, leave it as it is and write no options. This replaces what the notes below say about when and how to answer them."
        if rulesChanged { t += " The host also changed the table rules: the current rules come with this message." }
        return t
    }

    // MARK: Whether the host can press it

    /// Why the button can't be used now, in a few plain words, or nil when it can. `waiting`: corrections, host
    /// changes or changed table rules not yet sent. `busy`: a turn is being written or read aloud.
    static func unavailable(waiting: Bool, busy: Bool, hasKey: Bool, started: Bool, chapterEnded: Bool) -> String? {
        if chapterEnded { return "Begin the next chapter first." }
        if !started { return "The story hasn't started yet." }
        if !hasKey { return "Add your Anthropic API key in Settings first." }
        if busy { return "Wait until the DM has finished the turn and it has been read." }
        if !waiting { return "Nothing is waiting for the DM." }
        return nil
    }

    // MARK: The DM's answer

    struct Reply: Equatable {
        /// The bracketed line, without its brackets, for the small note on screen. Empty when there was none.
        var note: String
        var options: [TurnOption]
        var playerOptions: [PlayerOptions]
        /// What it says to the host about the app: never part of the note, which every phone shows.
        var hostNotes: [String] = []

        /// The answer came with a full set of options, so the ones on screen are replaced.
        var replacesChoices: Bool { options.count >= 3 || !playerOptions.isEmpty }
    }

    /// Reads the DM's answer: its note, and the options it gave, if any (read exactly as a turn's are).
    static func reply(_ text: String) -> Reply {
        let parsed = TurnParser.parse(text, onlyLettered: true)
        let lines = parsed.body.components(separatedBy: "\n")
            .filter { OptionLine.match($0) == nil }                         // a broken set (A and B only) isn't a note
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "[] ").union(.whitespaces)) }
            .filter { !$0.isEmpty }
        var note = lines.joined(separator: " ")
        if note.count > maxNoteLength {
            let cut = note.prefix(maxNoteLength - 3)
            note = (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "..."
        }
        return Reply(note: note, options: parsed.options, playerOptions: parsed.playerOptions, hostNotes: parsed.hostNotes)
    }

    /// A turn's text after the answer: with its options replaced by the answer's when it gave a full set,
    /// otherwise unchanged. The story text, speaker tags and scene line stay as they were. A check-in keeps its own
    /// two answers, and so does a turn that holds only a question (the DM is told to leave them alone).
    static func turnText(_ turn: String, answeredBy replyText: String) -> String {
        let r = reply(replyText), now = TurnParser.parse(turn)
        let onlyAsks = !now.questions.isEmpty && now.options.isEmpty && now.playerOptions.isEmpty
        guard r.replacesChoices, now.yourCall == nil, !onlyAsks else { return turn }
        let kept = withoutChoices(turn).trimmingCharacters(in: .whitespacesAndNewlines)
        let last = kept + "\n\n" + choiceLines(r)
        if TurnParser.parse(last).questions == now.questions { return last }
        // Below a question without answers they'd be read as its answers: they go before the first question.
        var told = "", asks = ""
        for piece in TurnAsides(kept).pieces {
            switch piece {
            case .ask(let s, _): asks += s
            case .story(let s), .moment(let s), .hostNote(let s): if asks.isEmpty { told += s } else { asks += s }
            }
        }
        return told.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + choiceLines(r) + "\n\n" + asks
    }

    /// A turn's text without the lines TurnParser makes into options: the shared ones, also where they are said twice
    /// (ChoiceList), and every player's [[options: key]] block. Lists it keeps in the story text stay, and so do the
    /// moment line, a note to the host and a question with its answers.
    static func withoutChoices(_ text: String) -> String { withoutChoices(text, onlyClosing: false) }

    /// The same for the first part of a turn that goes on: only the shared choices it ends with.
    static func withoutClosingChoices(_ text: String) -> String { withoutChoices(text, onlyClosing: true) }

    private static func withoutChoices(_ text: String, onlyClosing: Bool) -> String {
        let original = text.components(separatedBy: "\n")
        // Read as the parser reads it (the lines stay where they are).
        let asides = TurnAsides(TurnParser.withoutOutOfCharacterBrackets(text)), read = asides.lines
        guard read.count == original.count else { return text }
        var drop = Set<Int>()
        var listed: [(index: Int, line: ChoiceList.Line)] = []
        var owner = OptionOwner(), inCall = false, separate = !asides.questions.isEmpty
        for (i, told) in read.enumerated() {
            if told.isOnlyAside {
                if told.isHostNote { listed.append((i, .note)) }
                continue
            }
            let line = StoryText.stripTags(told.text).trimmingCharacters(in: .whitespaces)
            if TurnParser.optionsMarker(line) != nil {
                owner.beginBlock()
                separate = true
                if !onlyClosing { drop.insert(i) }
                continue
            }
            if YourCallRules.marker(line) != nil { inCall = true; separate = true; continue }
            if TogetherRules.reconcileMarker(line) != nil { separate = true; continue }
            if line.hasPrefix("[[") { continue }                             // the scene line and the app's other markers
            if let m = OptionLine.match(line) {
                if inCall { continue }
                if owner.isOwn(m.letter) {
                    if !onlyClosing { drop.insert(i) }
                    continue
                }
            }
            listed.append((i, .told(line)))
        }
        let choices = ChoiceList.read(listed.map(\.line), separate: separate)
        if !onlyClosing || choices.closing {
            for i in choices.chosen + Array(choices.repeated) { drop.insert(listed[i].index) }
        }
        return original.indices.compactMap { i in
            guard drop.contains(i) else { return original[i] }
            return read[i].aside.isEmpty ? nil : read[i].aside       // on an option's own line
        }.joined(separator: "\n")
    }

    /// The answer's options written back as a turn writes them: the shared ones first, then each player's block.
    static func choiceLines(_ r: Reply) -> String {
        var lines = r.options.map { "\($0.letter)) \($0.text)" }
        for block in r.playerOptions {
            lines.append("[[options: \(block.key)]]")
            lines += block.options.map { "\($0.letter)) \($0.text)" }
        }
        return lines.joined(separator: "\n")
    }
}

extension PartyChoice {
    /// The DM's options of an open round, replaced by Apply now. Options players added stay (with their letters after
    /// the DM's); votes already cast follow the same rule as a new option (`newOptionVotes`): with `.clearAll`
    /// everyone votes again, with `.keep` only votes and reactions on an option whose text changed go. Stances,
    /// Meanwhile moves, Help or Hinder lines and the time limit stay.
    func replacingDMOptions(_ new: [TurnOption]) -> PartyChoice {
        var c = self
        let old = Dictionary(options.filter { $0.author == nil }.map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
        let added = options.filter { $0.author != nil }
        let fresh = new.map { ChoiceOption(id: $0.letter, letter: $0.letter, text: $0.text) }
        let changed = Set(old.keys.filter { id in fresh.first { $0.id == id }?.text != old[id] })
        // Added options keep their place after the DM's, re-lettered if the DM's set is now longer or shorter.
        var next = UInt32(fresh.compactMap { $0.letter.unicodeScalars.first?.value }.max() ?? 64) + 1
        c.options = fresh + added.map { o in
            var o = o
            o.letter = UnicodeScalar(min(next, 90)).map { String(Character($0)) } ?? "Z"
            next += 1
            return o
        }
        switch Self.newOptionVotes {
        case .clearAll: c.votes = [:]
        case .keep: c.votes = c.votes.filter { !changed.contains($0.value) }
        }
        for id in changed { c.reactions[id] = nil }
        return c
    }
}
