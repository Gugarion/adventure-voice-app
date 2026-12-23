import Foundation

/// One line of a private character interview between a player and the DM.
struct InterviewLine: Codable, Hashable {
    var dm: Bool
    var text: String
}

/// What a character interview settles: the character, in the DM's words.
struct CharacterDraft: Codable, Hashable {
    var name = ""
    var look = ""
    var summary = ""
    var want = ""
    var flaw = ""
    var line = ""

    var arc: ArcCard { ArcCard(want: want, flaw: flaw, line: line) }
}

/// A player's private character interview: each player makes their character with the DM on their own phone,
/// all at the same time, and the others see only that they're still creating.
struct Interview: Codable, Hashable {
    var lines: [InterviewLine] = []
    var character: CharacterDraft? = nil      // set when the interview is done
    var done: Bool { character != nil }
}

/// Plain rules for starting a story with friends: the lobby, the private interviews and the Bonds round.
enum LobbyRules {
    static let maxAnswerLength = 600

    /// The first message of a story started from the lobby: setup together, characters later.
    static func setupNote(names: [String]) -> String {
        "[[lobby]] Friends are starting this story together: \(names.joined(separator: ", ")). Run session zero for the shared story setup only, one topic per reply with three suggested answers as usual; the table votes on them and can add its own. Skip the player characters (topic 2): each player makes theirs with you in a private interview right after the setup. Include the table style as a topic, with the suggested answers Party (friends steering the story together, the default) and Storybook (longer scenes, watching it unfold), and record the choice with update_party table_style. When the setup topics are done, sum them up in a sentence or two and end that reply with the line [[interviews]] and no options."
    }

    /// `[[interviews]]`: the DM finished the shared setup, so the private interviews start.
    static func isInterviewsMarker(_ line: String) -> Bool {
        line.firstMatch(of: #/^\[\[\s*interviews\s*\]\]$/#.ignoresCase()) != nil
    }

    /// Rules for the interviewing DM. It talks with one player, briefly, and ends with a character block.
    static func interviewRules(player: String, others: [String], lateJoiner: Bool) -> String {
        """
        You are the Dungeon Master of an interactive story in the Adventure Together app, talking privately with one player, \(player), to create their character\(lateJoiner ? ", who is joining a story already under way" : ""). The other players are making theirs at the same time\(others.isEmpty ? "" : " (\(others.joined(separator: ", ")))"), and you'll tie the characters together afterwards.
        - Ask one short question at a time, out of character, warm and brief, written to be read aloud. No markdown. End each question with three suggested answers as A) B) C) lines; the player may answer anything.
        - Cover: who the character is and how they fit the story's setup, what they want, a flaw or fear, a line they won't cross, and how they look (hair, build, clothing, anything distinctive). Four to six questions in all; skip what they've already answered.
        - Stay within the story's setup and content settings below, and never reveal anything from a DM Vault.
        - When you have enough, reply with one sentence welcoming the character, then this block and nothing after it:
        [[character]]
        name: the character's name
        look: one sentence on how they look, for illustrations
        summary: two or three sentences on who they are
        want: what they want most
        flaw: a flaw or fear
        line: a line they won't cross
        """
    }

    /// The character block at the end of a finished interview, if there is one.
    static func parseCharacter(_ text: String) -> CharacterDraft? {
        guard let r = text.range(of: "[[character]]", options: .caseInsensitive) else { return nil }
        var d = CharacterDraft()
        for raw in text[r.upperBound...].split(separator: "\n") {
            let kv = raw.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { continue }
            switch kv[0].lowercased() {
            case "name": d.name = kv[1]
            case "look": d.look = kv[1]
            case "summary": d.summary = kv[1]
            case "want": d.want = kv[1]
            case "flaw": d.flaw = kv[1]
            case "line": d.line = kv[1]
            default: break
            }
        }
        return d.name.isEmpty ? nil : d
    }

    /// An interview line as the player sees it: without the character block.
    static func visible(_ text: String) -> String {
        guard let r = text.range(of: "[[character]]", options: .caseInsensitive) else { return text }
        return String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The character for the DM, one line.
    static func describe(_ d: CharacterDraft, player: String) -> String {
        var s = "\(player) plays \(d.name)"
        if !d.summary.isEmpty { s += ": \(d.summary)" }
        if !d.look.isEmpty { s += " Look: \(d.look)" }
        return s
    }

    /// After everyone's interview: the characters, then the Bonds round and the opening.
    static func bondsMessage(made: [(player: String, draft: CharacterDraft)], unfinished: [String]) -> String {
        var lines = ["[[bonds]] The players made their characters in private interviews:"]
        lines += made.map { "- " + describe($0.draft, player: $0.player) }
        if !unfinished.isEmpty {
            lines.append("- Still to finish: \(unfinished.joined(separator: ", ")). Ask them about their character briefly in the Bonds round.")
        }
        lines.append("Record each character with update_party (character and profile) and give each a visual guide entry with that look. Then run the Bonds round: going round the table, ask each player one question that ties their character to another's (\"Mara, why does Theo owe you his life?\"), in spotlight mode on that player, two rounds at most. Then write the bible with everyone in it and open Chapter 1 with a scene that introduces each character.")
        return lines.joined(separator: "\n")
    }

    private static let lateJoiner = ". They made this character in a private interview."

    static func isLateJoinerNote(_ note: String, player: String) -> Bool {
        note.hasPrefix("\(player) plays ") && note.contains(lateJoiner)
    }

    /// A player who joined a story under way finished their interview: a note for the DM with the next message.
    static func lateJoinerNote(_ d: CharacterDraft, player: String) -> String {
        describe(d, player: player) + lateJoiner + " Record it with update_party and give the character a visual guide entry with that look; ask one Bonds question each way with another character, then write their entrance."
    }
}
