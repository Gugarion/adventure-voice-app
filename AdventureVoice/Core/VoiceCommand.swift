import Foundation

/// Something said aloud that the app acts on itself instead of sending it to the story.
/// The host's phone and joined phones understand the same commands.
enum VoiceCommand: Equatable {
    case repeatLast
    case handsFreeOff
    case stopReading
    case skip
    case vote(Bool)              // in a skip vote: true to skip, false to keep going
    case nextChapter
    case resolve                 // the host goes on with the moves or votes in so far
    case ask(String)             // "ask the DM, who is Mira?"
    case option(String)          // "B", "option bee"
    case agree                   // "OK" to a Your call check-in
    case dmPicks                 // "let the DM pick" in a Party choice
    case meanwhile(String)       // "meanwhile, I pocket the key"
    case confess(String)         // "confessional: she's terrified"
    case help                    // "what can I say?"
    case undo                    // "undo that": asks before it goes back
    case confirm(Bool)           // yes or no, while a question waits for one
    case say(String)             // anything else goes to the story

    /// Commands everyone can say, for the list in Settings and the story menu.
    static let helpLines: [(said: String, does: String)] = [
        ("\"A\", \"B\" or \"C\" (or \"option B\")", "Picks that option"),
        ("\"Repeat\" or \"say that again\"", "Reads the last turn again"),
        ("\"Stop reading\"", "Stops the narration"),
        ("\"Ask the DM\" and a question", "Asks without changing the story; the answer is read out"),
        ("\"OK\" or \"yes\"", "Agrees to a Your call check-in"),
        ("\"Let the DM pick\"", "Your vote in a Party choice: the DM decides"),
        ("\"Meanwhile\" and what you do", "A private move the DM weaves into the same scene"),
        ("\"Confessional\" and a thought", "What your character really thinks, for the DM alone"),
        ("\"Skip this moment\"", "Asks to skip the current moment (everyone votes at a table)"),
        ("\"Vote skip\" or \"keep going\"", "Your vote when someone asked to skip"),
        ("\"Undo that\"", "Takes back your last move, after a yes"),
        ("\"What can I say?\"", "Reads this list"),
        ("\"Go quiet\" or \"hands-free off\"", "Stops listening automatically"),
    ]

    /// Commands only the host's phone acts on.
    static let hostHelp: [(said: String, does: String)] = [
        ("\"Next chapter\"", "Starts the next chapter once one has ended"),
        ("\"Go on without them\"", "The DM goes on with the moves or votes so far"),
    ]

    /// "What can I say?", read aloud: short, the most useful first.
    static func spokenHelp(host: Bool) -> String {
        "You can say A, B or C. Repeat. Stop reading. Ask the DM, then a question. OK, to agree to a check-in. "
            + "Let the DM pick. Meanwhile, then what you do. Confessional, then a thought. Skip this moment. Undo that. "
            + (host ? "Next chapter. Go on without them. " : "") + "And go quiet, to stop listening."
    }

    private static let letters: [String: [String]] = [
        "A": ["a", "hey", "eh", "ay", "aye"],
        "B": ["b", "bee", "be"],
        "C": ["c", "see", "sea", "si"],
    ]

    /// Reads what was heard. `options` are the letters on screen now. `inCall`: a Your call check-in waits on
    /// this player. `inChoice`: a Party choice is open. `confirming`: a yes or no was just asked for.
    static func parse(_ heard: String, options: [String] = [], inVote: Bool = false, inCall: Bool = false,
                      inChoice: Bool = false, confirming: Bool = false) -> VoiceCommand {
        let raw = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = raw.lowercased()
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            .replacingOccurrences(of: "-", with: " ")
        let plain = t.replacingOccurrences(of: "option ", with: "").replacingOccurrences(of: "choice ", with: "")
        if confirming {
            if ["yes", "yeah", "yep", "do it", "undo it", "ok", "okay"].contains(t) { return .confirm(true) }
            if ["no", "nope", "cancel", "never mind", "keep it"].contains(t) { return .confirm(false) }
        }
        if ["repeat", "repeat that", "say that again", "again", "read that again"].contains(t) { return .repeatLast }
        if ["stop listening", "hands free off", "go quiet", "stop hands free"].contains(t) { return .handsFreeOff }
        if ["stop reading", "stop talking", "quiet"].contains(t) { return .stopReading }
        if ["what can i say", "what can i say?", "voice commands", "help", "what are the commands"].contains(t) { return .help }
        if ["undo that", "undo my move", "take that back", "take back my move"].contains(t) { return .undo }
        if ["skip", "skip this", "skip it", "skip this scene", "skip the scene", "skip this moment"].contains(t) { return .skip }
        if inCall, ["ok", "okay", "yes", "yeah", "sounds good", "that's right", "that is right", "go ahead"].contains(t) { return .agree }
        if inChoice, ["let the dm pick", "let the dm decide", "dm's choice", "dm choice", "you pick", "let the d m pick"].contains(t) {
            return .dmPicks
        }
        if inVote {
            if ["vote skip", "yes skip", "skip it", "yes", "i vote skip"].contains(t) { return .vote(true) }
            if ["keep going", "vote keep going", "no", "don't skip", "do not skip", "carry on"].contains(t) { return .vote(false) }
        } else if ["vote skip", "yes skip"].contains(t) {
            return .vote(true)
        } else if ["keep going", "vote keep going", "don't skip"].contains(t) {
            return .vote(false)
        }
        if ["next chapter", "begin the next chapter", "start the next chapter", "begin next chapter", "start next chapter"].contains(t) {
            return .nextChapter
        }
        if ["resolve", "resolve now", "resolve it", "go on without them"].contains(t) { return .resolve }
        for prefix in ["ask the dm", "ask the d m", "ask dm", "question for the dm"] where t.hasPrefix(prefix) {
            let q = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            if !q.isEmpty { return .ask(q) }
        }
        if let m = after(["meanwhile"], in: t, raw: raw) { return .meanwhile(m) }
        if let c = after(["confessional", "confession"], in: t, raw: raw) { return .confess(c) }
        for (letter, sounds) in letters where sounds.contains(plain) && options.contains(letter) { return .option(letter) }
        return .say(raw)
    }

    /// What follows a spoken keyword ("Meanwhile, I pocket the key" gives "I pocket the key"), or nil.
    private static func after(_ words: [String], in lowered: String, raw: String) -> String? {
        for w in words where lowered.hasPrefix(w + " ") || lowered.hasPrefix(w + ",") || lowered.hasPrefix(w + ":") {
            let rest = String(raw.dropFirst(w.count)).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            if !rest.isEmpty { return rest }
        }
        return nil
    }
}
