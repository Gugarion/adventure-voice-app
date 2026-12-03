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
    case say(String)             // anything else goes to the story

    /// The commands, for the list in Settings.
    static let help: [(said: String, does: String)] = [
        ("\"A\", \"B\" or \"C\" (or \"option B\")", "Picks that option"),
        ("\"Repeat\" or \"say that again\"", "Reads the last turn again"),
        ("\"Ask the DM\" and a question", "Asks without changing the story; the answer is read out"),
        ("\"Skip this scene\"", "Asks to skip the current moment (everyone votes at a table)"),
        ("\"Vote skip\" or \"keep going\"", "Your vote when someone asked to skip"),
        ("\"Next chapter\"", "Starts the next chapter once one has ended (host)"),
        ("\"Resolve\" or \"Go on without them\"", "The DM goes on with the moves or votes so far (host)"),
        ("\"Go quiet\" or \"hands-free off\"", "Stops listening automatically"),
        ("\"Stop reading\"", "Stops the narration"),
    ]

    private static let letters: [String: [String]] = [
        "A": ["a", "hey", "eh", "ay", "aye"],
        "B": ["b", "bee", "be"],
        "C": ["c", "see", "sea", "si"],
    ]

    /// Reads what was heard. `options` are the letters on screen now.
    static func parse(_ heard: String, options: [String] = [], inVote: Bool = false) -> VoiceCommand {
        let raw = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = raw.lowercased()
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            .replacingOccurrences(of: "-", with: " ")
        let plain = t.replacingOccurrences(of: "option ", with: "").replacingOccurrences(of: "choice ", with: "")
        if ["repeat", "repeat that", "say that again", "again", "read that again"].contains(t) { return .repeatLast }
        if ["stop listening", "hands free off", "go quiet", "stop hands free"].contains(t) { return .handsFreeOff }
        if ["stop reading", "stop talking", "quiet"].contains(t) { return .stopReading }
        if ["skip", "skip this", "skip it", "skip this scene", "skip the scene"].contains(t) { return .skip }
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
        for (letter, sounds) in letters where sounds.contains(plain) && options.contains(letter) { return .option(letter) }
        return .say(raw)
    }
}
