import Foundation

/// Session zero (the setup talk with the DM before a new story begins) is kept apart from Chapter 1.
///
/// It runs at the start of Chapter 1's conversation and stays there, so the DM keeps everything that was said
/// for the rest of the chapter (its frozen bible is still the empty one it started with). Only what the players
/// see changes: the play screen folds the setup away under its own heading once the story begins, other phones
/// and Ask the DM see Chapter 1 only, the chapter's highlights skip the setup votes, and the Library and the
/// story menu say "Session zero" while it runs. Nothing is stored for it: the line between the two is found in
/// the conversation each time, so stories from before this rule, undo and Go back further all just work.
enum SessionZero {
    /// The first piece of the conversation that belongs to Chapter 1: message `message`, from part `part` on.
    struct Start: Equatable {
        var message: Int
        var part: Int
    }

    enum State: Equatable {
        case none            // not Chapter 1, or a story that began with a bible of its own (an imported one)
        case running         // the setup is still going: everything so far is session zero
        case ended(Start)    // the story has begun

        var isRunning: Bool { self == .running }
    }

    /// Where session zero ends in Chapter 1's conversation. The story begins at the DM's first save_bible call
    /// that wasn't refused
    /// (the end of session zero writes the bible, then the first scene), or at its first text with a scene line
    /// if it began without saving. `bibleWasEmpty` is whether the chapter started with an empty bible (its frozen
    /// copy): a story that came with a bible of its own (an imported one) has no session zero.
    static func state(chapter: Int, messages: [DMMessage], bibleWasEmpty: Bool) -> State {
        guard chapter == 1, bibleWasEmpty else { return .none }
        var refused = Set<String>()
        for m in messages {
            for case .toolResult(let r) in m.parts where r.isError { refused.insert(r.callID) }
        }
        for (i, m) in messages.enumerated() where m.role == .dm {
            for (j, part) in m.parts.enumerated() {
                switch part {
                case .toolCall(let call) where call.name == "save_bible" && !refused.contains(call.id):
                    return .ended(Start(message: i, part: j + 1))
                case .text(let t) where TurnParser.parse(t).scene != nil:
                    return .ended(Start(message: i, part: j))
                default: continue
                }
            }
        }
        return .running
    }

    /// Whether part `part` of message `message` is session zero.
    static func isSetup(message: Int, part: Int, in state: State) -> Bool {
        switch state {
        case .none: return false
        case .running: return true
        case .ended(let s): return message < s.message || (message == s.message && part < s.part)
        }
    }

    /// The table events that belong to the chapter's highlights: in Chapter 1, none from the setup. An event's
    /// `turn` is how many messages the chapter had when it happened.
    static func chapterEvents(_ log: [TableEvent], chapter: Int, state: State) -> [TableEvent] {
        switch state {
        case .none: return log
        case .running: return log.filter { $0.chapter != chapter }
        case .ended(let s): return log.filter { $0.chapter != chapter || $0.turn > s.message }
        }
    }

    /// What the Library and the story menu call where the story is: "Session zero" while it runs.
    static func label(chapter: Int, complete: Bool, setup: Bool) -> String {
        setup && chapter == 1 ? "Session zero" : "Chapter \(chapter)" + (complete ? " complete" : "")
    }
}
