import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class QuestionTests: XCTestCase {
    private let ana = PartyPlayer(name: "Ana", character: "Mira", characterKey: "mira")
    private let ben = PartyPlayer(name: "Ben", character: "Kit Marlow", characterKey: "kit")
    private let tess = PartyPlayer(name: "Tess")

    private let asked = """
        The cellar door closes behind you.
        [[ask: kit | private | otherwise: you say nothing]] Do you tell her what you saw?
        A) Tell her
        B) Change the subject
        [[moment: choice]]
        A) Go up
        B) Go down
        C) Wait
        """

    private func table(_ change: (inout Party) -> Void = { _ in }) -> Party {
        var p = Party()
        p.players = [ana, ben, tess]
        change(&p)
        return p
    }

    private func read(_ text: String, _ party: Party) -> QuestionRules.Reading {
        QuestionRules.questions(for: TurnParser.parse(text), party: party, chapter: 2, turn: 9)
    }

    private func question(_ text: String = "Do you tell her?", to players: [PartyPlayer]? = nil, otherwise: String? = "you say nothing",
                          isPrivate: Bool = false) -> AskedQuestion {
        AskedQuestion(chapter: 2, turn: 9, asked: (players ?? [ben]).map(\.id), text: text,
                      answers: [TurnOption(letter: "A", text: "Tell her."), TurnOption(letter: "B", text: "Not yet")],
                      otherwise: otherwise, isPrivate: isPrivate)
    }

    private func called(_ id: UUID) -> String { [ana, ben, tess].first { $0.id == id }?.name ?? "?" }

    // MARK: Reading it

    func testAQuestionAndItsAnswersAreReadApartFromTheTable() {
        let turn = TurnParser.parse(asked)
        XCTAssertEqual(turn.questions, [AskLine(players: ["kit"], text: "Do you tell her what you saw?",
                                                answers: [TurnOption(letter: "A", text: "Tell her"), TurnOption(letter: "B", text: "Change the subject")],
                                                otherwise: "you say nothing", isPrivate: true)])
        XCTAssertEqual(turn.body, "The cellar door closes behind you.")
        XCTAssertEqual(turn.options.map(\.text), ["Go up", "Go down", "Wait"])
        XCTAssertEqual(turn.moment, MomentLine(kind: .choice))
        XCTAssertTrue(turn.offersTheTable)
    }

    func testTheHeaderIsForgiving() {
        func only(_ text: String) -> AskLine? { TurnParser.parse(text).questions.first }
        XCTAssertEqual(only("**[[Ask: Ben, {tess}, ben]]** Who goes first?"), AskLine(players: ["ben", "tess"], text: "Who goes first?"))
        XCTAssertEqual(only("[[ask: ben | otherwise you wait.]] Go?"), AskLine(players: ["ben"], text: "Go?", otherwise: "you wait"))
        XCTAssertEqual(only("[[ask: ben | secret]] Go?")?.isPrivate, true)
        XCTAssertEqual(only("[[ask: ben | otherwise:]] Go?"), AskLine(players: ["ben"], text: "Go?"))
        XCTAssertEqual(only("[[ask: ben\nGo?"), AskLine(players: ["ben"], text: "Go?"))
        XCTAssertEqual(only("[[ask: ben]]\nDo you\ngo?"), AskLine(players: ["ben"], text: "Do you go?"))
    }

    func testASecondListOfAnswersIsTheTablesOwn() {
        let turn = TurnParser.parse("Rain.\n[[ask: ben]] Go?\nA) Yes\nB) No\n\nA) Climb\nB) Dig\nC) Rest")
        XCTAssertEqual(turn.questions.first?.answers.map(\.text), ["Yes", "No"])
        XCTAssertEqual(turn.options.map(\.text), ["Climb", "Dig", "Rest"])
        XCTAssertEqual(turn.body, "Rain.")
    }

    func testAQuestionWithoutAnswersEndsWithItsParagraph() {
        let turn = TurnParser.parse("Rain.\n[[ask: ben]] What do you look like now?\n\nThunder.")
        XCTAssertEqual(turn.questions, [AskLine(players: ["ben"], text: "What do you look like now?")])
        XCTAssertEqual(turn.body.components(separatedBy: "\n").filter { !$0.isEmpty }, ["Rain.", "Thunder."])
    }

    func testAPlayersOwnOptionsAfterAQuestionStayTheirs() {
        let turn = TurnParser.parse("Rain.\n[[ask: ben]] Go?\nA) Yes\nB) No\n[[options: mira]]\nA) Climb\nB) Dig")
        XCTAssertEqual(turn.questions.first?.answers.count, 2)
        XCTAssertEqual(turn.playerOptions.map(\.key), ["mira"])
    }

    func testOnlyTheWordItselfStartsAQuestion() {
        for told in ["[[Moments later]] The door opens.", "The [[asking price]] is ten coins.", "[[asking price: ten]]",
                     "She keeps [[asking for a private word]] with you.", "He [[asks\nBen]] twice.",
                     "[[\nAsk the guard about the gate.\nA) Wait\nB) Go\nC) Hide"] {
            let turn = TurnAsides(told)
            XCTAssertEqual(turn.story, told)
            XCTAssertEqual(turn.questions, [], told)
            XCTAssertNil(turn.moment, told)
            for size in 1...4 { XCTAssertEqual(AsideFilter.all(told, by: size), told, "in pieces of \(size)") }
        }
        XCTAssertEqual(TurnParser.parse("[[asks: ben | private]] Go?").questions, [AskLine(players: ["ben"], text: "Go?", isPrivate: true)])
        XCTAssertEqual(TurnParser.parse("[[asks ben | private]] Go?").questions, [AskLine(players: ["ben"], text: "Go?", isPrivate: true)])
        XCTAssertEqual(TurnParser.parse("[[asks ben, private]] Go?").questions, [AskLine(players: ["ben"], text: "Go?", isPrivate: true)])
        XCTAssertEqual(TurnParser.parse("[[asks ben, privately]] Go?").questions, [AskLine(players: ["ben"], text: "Go?", isPrivate: true)])
        XCTAssertEqual(TurnParser.parse("[[ask ben]] Go?").questions, [AskLine(players: ["ben"], text: "Go?")])
        XCTAssertEqual(TurnParser.parse("Rain.\n[[Moments: choice]]").moment, MomentLine(kind: .choice))
    }

    func testWindowsLineEndsAreLineEnds() {
        XCTAssertEqual(AskLine(reading: "ask: ben\r\nGo?\r\nA) Yes\r\nB) No"),
                       AskLine(players: ["ben"], text: "Go?", answers: [TurnOption(letter: "A", text: "Yes"), TurnOption(letter: "B", text: "No")]))
    }

    // MARK: Private

    func testPrivateAmongTheNamesCounts() {
        for header in ["ben, private", "private, ben", "ben, {private}", "ben, privately", "ben privately", "privately, ben",
                       "ben, private.", "ben, (private)", "ben (private)", "ben, private only", "ben {private}", "ben, secret",
                       "privately: ben"] {
            let asked = TurnParser.parse("[[ask: \(header)]] Go?").questions
            XCTAssertEqual(asked, [AskLine(players: ["ben"], text: "Go?", isPrivate: true)], header)
        }
        for line in ["[[ask: ben, tess (private)]]", "[[ask: ben, tess {private}]]", "[[ask privately: ben, tess]]",
                     "[[asking ben, tess, private]]", "[[asked privately: ben, tess]]"] {
            XCTAssertEqual(TurnParser.parse(line + " Go?").questions,
                           [AskLine(players: ["ben", "tess"], text: "Go?", isPrivate: true)], line)
        }
        XCTAssertEqual(TurnParser.parse("[[ask: ben, ben (private)]] Go?").questions,
                       [AskLine(players: ["ben"], text: "Go?", isPrivate: true)])
        XCTAssertEqual(TurnParser.parse("[[ask: private jones]] Go?").questions,
                       [AskLine(players: ["private jones"], text: "Go?", isPrivate: true)])
    }

    /// Any form of the word before a name and "private" is a question, so nothing of it is told.
    func testAPrivateQuestionIsNeverTakenForStory() {
        for line in ["[[asking ben, private]]", "[[asked ben, private]]", "[[asking ben, (private)]]", "[[asks ben, secret]]",
                     "[[asks ben privately]]", "[[asking ben privately]]"] {
            let text = "Rain.\n" + line + " Do you tell her?\nA) Yes\nB) No"
            let turn = TurnAsides(text)
            XCTAssertEqual(turn.questions.map(\.isPrivate), [true], line)
            XCTAssertFalse(turn.story.contains("tell her"), line)
            for size in 1...4 { XCTAssertFalse(AsideFilter.all(text, by: size).contains("tell her"), "\(line) in pieces of \(size)") }
        }
    }

    func testWordsOfTheStoryAreNoPrivateQuestion() {
        for line in ["[[asks Ben, secret in hand]]", "[[asking for a private word]]", "[[asked, in secret tones]]"] {
            let turn = TurnAsides("She " + line + " and waits.")
            XCTAssertEqual(turn.questions, [], line)
            XCTAssertTrue(turn.story.contains("and waits"), line)
        }
    }

    func testPrivateAfterTheOtherwiseCounts() {
        for end in [", private", ", privately.", " (private)"] {
            XCTAssertEqual(TurnParser.parse("[[ask: ben | otherwise: you say nothing\(end)]] Go?").questions,
                           [AskLine(players: ["ben"], text: "Go?", otherwise: "you say nothing", isPrivate: true)], end)
        }
        XCTAssertEqual(TurnParser.parse("[[ask: ben | otherwise: you keep it private]] Go?").questions,
                       [AskLine(players: ["ben"], text: "Go?", otherwise: "you keep it private")])
    }

    /// A scene line broken over two lines is still the scene line, not the question's words.
    func testABrokenSceneLineEndsAQuestion() {
        let turn = TurnAsides("[[ask: ben]] Go?\n[[shot: wide |\nscene: a road]]")
        XCTAssertEqual(turn.questions, [AskLine(players: ["ben"], text: "Go?")])
        XCTAssertTrue(turn.story.contains("scene: a road"))
    }

    /// However the storyteller breaks the lines, nothing of a private block is told, whole or in pieces.
    func testNoPartOfAPrivateBlockIsLeftBehind() {
        let asks = ["Rain.\n[[ask: kit | private]] ", "Rain.\n[[asks kit, private]] "]
        let blocks = [
            "Do you tell her?\nA) Tell her\nB) Not yet, and\nkeep the secret",
            "Do you tell her?\nA) Tell her\nB) Not yet\nC) Leave\nD) Lie about the secret",
            "Do you tell her?\nA) Tell her\n\nB) Not yet\n\nC) Leave\n\nD) Lie about the secret",
            "Do you tell her about [[the secret]]?\nA) Tell her\nB) Not yet",
            "Do you tell her about [[the secret scene]] or [[Snapdragon]]?",
            "Do you tell her about [[the secret: a key]] or the [[view]]?",
            "She asks about\n[[the secret]] again. Do you tell her?\nA) Tell her\nB) Not yet",
            "Do you tell her about [[place: the secret mill]]?\nA) Tell her\nB) Not yet",
            "Do you tell her about [[view: the secret | cast: kit]]?",
        ]
        for (ask, block) in asks.flatMap({ ask in blocks.map { (ask, $0) } }) {
            for (after, told) in [("", ""), ("\n\nThunder.", "Thunder."), ("\n[[snap]]", "[[snap]]"),
                                  (" [[scene: a road | cast: kit]]", "[[scene: a road | cast: kit]]"),
                                  ("\n[[shot: wide | scene: a road]]", "[[shot: wide | scene: a road]]")] {
                for lineEnd in ["\n", "\r\n"] {
                    let text = (ask + block + after).replacingOccurrences(of: "\n", with: lineEnd)
                    let story = TurnAsides(text).story
                    XCTAssertEqual(story.split(whereSeparator: \.isWhitespace).joined(separator: " "), told.isEmpty ? "Rain." : "Rain. " + told, text)
                    XCTAssertEqual(TurnParser.parse(text).questions.count, 1, text)
                    for size in [1, 2, 3, 7] { XCTAssertEqual(AsideFilter.all(text, by: size), story, "\(text) in pieces of \(size)") }
                }
            }
        }
        XCTAssertEqual(TurnParser.parse(asks[0] + blocks[0]).questions.first?.answers.map(\.text), ["Tell her", "Not yet, and keep the secret"])
        XCTAssertEqual(TurnParser.parse(asks[0] + blocks[1]).questions.first?.answers.map(\.text), ["Tell her", "Not yet", "Leave"])
        XCTAssertEqual(TurnParser.parse(asks[0] + blocks[3]).questions.first?.text, "Do you tell her about [[the secret]]?")
    }

    /// Brackets that were never closed end with their line; one in an answer closes nothing.
    func testABracketInAnAnswerClosesNothing() {
        for answers in [["Tell her", "Take [the key]"], ["Take [the key]", "Tell her"]] {
            let text = "Rain.\n[[ask: kit | private\nGo?\nA) \(answers[0])\nB) \(answers[1])"
            XCTAssertEqual(TurnAsides(text).story, "Rain.\n")
            let asked = TurnParser.parse(text).questions
            XCTAssertEqual(asked.map(\.players), [["kit"]])
            XCTAssertEqual(asked.first?.isPrivate, true)
            XCTAssertEqual(asked.first?.text, "Go?")
            XCTAssertEqual(asked.first?.answers.map(\.text), answers)
        }
    }

    func testAPrivateQuestionIsNeverInTheSharedText() {
        let midLine = "The cellar door closes. [[ask: kit | private]] Do you tell her what you saw?\nA) Tell her\nB) Change the subject"
        for text in [asked, midLine, "[" + midLine + "]"] {
            let shared = [TurnParser.parse(text).body, TurnParser.spoken(text, keys: []), TurnParser.spoken(text, keys: ["mira"]),
                          TurnParser.live(text).body, TurnAsides(text).story]
            for told in shared {
                XCTAssertTrue(told.contains("cellar door closes"), text)
                for secret in ["ask", "kit", "tell her", "Tell her", "Change the subject"] {
                    XCTAssertFalse(told.contains(secret), "\(secret) in: \(told)")
                }
            }
        }
    }

    func testAPrivateQuestionIsNeverReadAloud() {
        let whole = TurnAsides(asked).story
        for size in [1, 2, 3, 5, 7, 16, 1000] {
            let told = AsideFilter.all(asked, by: size)
            XCTAssertEqual(told, whole, "in pieces of \(size)")
            XCTAssertFalse(told.contains("tell her"))
        }
    }

    func testNothingOfAQuestionShowsWhileItIsWritten() {
        for end in asked.indices {
            let sofar = String(asked[..<end])
            let told = TurnParser.spoken(sofar, keys: [], whole: false)
            XCTAssertFalse(told.contains("tell her") || told.contains("Tell her") || told.contains("ask") || told.contains("subject"), sofar)
        }
    }

    func testAPrivateAnswerShowsOnlyToItsPlayer() {
        var q = question(to: [ben, tess], isPrivate: true)
        q.replies = [ben.id.uuidString: .picked("A"), tess.id.uuidString: .words("I lie.")]
        let bens = QuestionRules.visible(q, to: ben.id)
        XCTAssertEqual(bens?.asked, [ben.id])
        XCTAssertEqual(bens?.replies, [ben.id.uuidString: .picked("A")])
        XCTAssertNil(QuestionRules.visible(q, to: ana.id))
        XCTAssertNil(QuestionRules.visible(q, to: nil))
        q.isPrivate = false
        XCTAssertEqual(QuestionRules.visible(q, to: ana.id), q)
        XCTAssertEqual(QuestionRules.visible(q, to: nil), q)
    }

    func testAClosedPrivateQuestionShowsOnlyToItsPlayer() {
        var q = question(isPrivate: true)
        q.replies = [ben.id.uuidString: .picked("A")]
        XCTAssertEqual(QuestionRules.resultLines(for: q, reader: ben.id, name: called), [], "still open")
        q.closed = true
        XCTAssertEqual(QuestionRules.resultLines(for: q, reader: ben.id, name: called), ["You answered: A) Tell her."])
        XCTAssertEqual(QuestionRules.resultLines(for: q, reader: ana.id, name: called), [])
        XCTAssertEqual(QuestionRules.resultLines(for: q, reader: nil, name: called), [])
    }

    func testAPrivateHeldDecisionShowsNoWords() {
        let secret = QuestionRules.heldDecision(question(otherwise: nil, isPrivate: true))
        XCTAssertTrue(secret.contains("Do you tell her?"))
        XCTAssertEqual(QuestionRules.heldShown(secret), "A private question")
        let open = QuestionRules.heldDecision(question(otherwise: nil))
        XCTAssertEqual(open, "Do you tell her?")
        XCTAssertEqual(QuestionRules.heldShown(open), open)
    }

    // MARK: Who is asked

    func testAQuestionGoesToThePlayersItNames() {
        let reading = read("[[ask: Kit Marlow, tess]] Who goes first?", table())
        XCTAssertEqual(reading.questions.map(\.asked), [[ben.id, tess.id]])
        XCTAssertEqual(reading.questions.first?.chapter, 2)
        XCTAssertEqual(reading.questions.first?.turn, 9)
        XCTAssertEqual(reading.notes, [])
    }

    func testABadQuestionIsDroppedNotShown() {
        let away = table { $0.players[1].present = false }
        let ownTime = table { $0.players[1].ownTime = true }
        let cases: [(String, Party, [UUID], [String])] = [
            ("[[ask: x]] Go?", table(), [], ["Your question to 'x' was dropped: nobody plays that character."]),
            ("[[ask: x, tess]] Go?", table(), [tess.id], ["Your question to 'x' was dropped: nobody plays that character."]),
            ("[[ask: kit]] Go?", away, [], ["Your question to Ben (Kit Marlow) was dropped: Ben is away. Their autopilot decides."]),
            ("[[ask: kit, tess]] Go?", away, [tess.id], ["Your question to Ben (Kit Marlow) was dropped: Ben is away. Their autopilot decides."]),
            ("[[ask: kit]] Go?", ownTime, [], ["Your question to Ben (Kit Marlow) was dropped: Ben plays on their own time. Their autopilot decides."]),
            ("[[ask: tess]] Go?\n\n[[ask: tess]] Stay?", table(), [tess.id], ["One question per player per turn: the second to Tess was dropped."]),
            ("[[ask: tess]]", table(), [], [QuestionRules.noText]),
            ("[[ask: tess]] ?\nA) Yes\nB) No", table(), [], [QuestionRules.noText]),
            ("[[ask]] Go?", table(), [], [QuestionRules.noPlayer]),
        ]
        for (text, party, asked, notes) in cases {
            let reading = read("Rain.\n" + text, party)
            XCTAssertEqual(reading.questions.flatMap(\.asked), asked, text)
            XCTAssertEqual(reading.notes, notes, text)
            XCTAssertEqual(TurnParser.parse("Rain.\n" + text).body, "Rain.", text)
        }
    }

    func testAloneTheFirstQuestionIsThePlayersOwn() {
        let text = "[[ask: x | private]] Go?\n\n[[ask: y]] Stay?"
        let solo = read(text, table { $0.players = [$0.players[0]] })
        XCTAssertEqual(solo.questions.map(\.asked), [[ana.id]])
        XCTAssertEqual(solo.questions.map(\.text), ["Go?"])
        XCTAssertEqual(solo.questions.map(\.isPrivate), [false])
        XCTAssertEqual(solo.notes, [])
        let nobody = read(text, Party())
        XCTAssertEqual(nobody.questions.map(\.asked), [[]])
        XCTAssertNotNil(QuestionRules.waiting(for: nil, in: nobody.questions))
    }

    func testAQuestionWaitsOnlyForWhoWasAskedAndHasNotReplied() {
        var q = question(to: [ben, tess])
        XCTAssertEqual(QuestionRules.waiting(for: ben.id, in: [q]), q)
        XCTAssertNil(QuestionRules.waiting(for: ana.id, in: [q]))
        q.replies[ben.id.uuidString] = .later
        XCTAssertNil(QuestionRules.waiting(for: ben.id, in: [q]))
        XCTAssertEqual(QuestionRules.waiting(for: tess.id, in: [q]), q)
        q.closed = true
        XCTAssertNil(QuestionRules.waiting(for: tess.id, in: [q]))
    }

    // MARK: Replies

    func testALetterAnswersTheQuestionNotTheTable() {
        let q = question()
        XCTAssertEqual(QuestionRules.reply("a", to: q), .picked("A"))
        XCTAssertEqual(QuestionRules.reply(" B) ", to: q), .picked("B"))
        XCTAssertEqual(QuestionRules.reply("A) Tell her.", to: q), .picked("A"))
        XCTAssertNil(QuestionRules.reply("C", to: q), "the table may have a C; the question hasn't")
        XCTAssertNil(QuestionRules.reply("  ", to: q))
        XCTAssertEqual(QuestionRules.reply(" I tell her half. ", to: q), .words("I tell her half."))
    }

    func testWhatTheStorytellerReads() {
        var q = question("Do you tell her what you saw in the cellar?")
        func line(_ reply: QuestionReply?, steppedAway: Bool = false, inNewChapter: Bool = false, solo: Bool = false) -> String {
            q.replies = reply.map { [ben.id.uuidString: $0] } ?? [:]
            return QuestionRules.answersLine(q, of: ben.id, name: "Ben", steppedAway: steppedAway, inNewChapter: inNewChapter, solo: solo)
        }
        XCTAssertEqual(line(.picked("A")), "Ben: A) Tell her.")
        XCTAssertEqual(line(.picked("B")), "Ben: B) Not yet.")
        XCTAssertEqual(line(.words("I tell her, but not about the key.")), "Ben: \"I tell her, but not about the key.\"")
        XCTAssertEqual(line(.otherwise), "Ben: you say nothing.")
        XCTAssertEqual(line(nil), "Ben gave no answer, so: you say nothing.")
        XCTAssertEqual(line(nil, steppedAway: true), "Ben stepped away without answering, so: you say nothing.")
        XCTAssertEqual(line(.picked("A"), inNewChapter: true), "Ben was asked \"Do you tell her what you saw in the cellar?\": A) Tell her.")
        XCTAssertEqual(line(nil, inNewChapter: true),
                       "Ben was asked \"Do you tell her what you saw in the cellar?\". Ben gave no answer, so: you say nothing.")
        q.isPrivate = true
        XCTAssertEqual(line(.picked("A")), "(private) Ben: A) Tell her.")
        q.isPrivate = false
        q.otherwise = nil
        for reply in [nil, QuestionReply.later] {
            XCTAssertEqual(line(reply), "Ben hasn't decided; it waits for Ben (decisions waiting). Ask again in a later scene, not this one.")
            XCTAssertEqual(line(reply, solo: true), "Ben hasn't decided; it waits for Ben. Ask again in a later scene, not this one.")
        }
    }

    func testWhatThePlayersReadAfterwards() {
        var q = question("Do you tell her the truth", otherwise: "you change the subject")
        q.closed = true
        func lines(_ reply: QuestionReply?, for reader: UUID?) -> [String] {
            q.replies = reply.map { [ben.id.uuidString: $0] } ?? [:]
            return QuestionRules.resultLines(for: q, reader: reader, name: called)
        }
        XCTAssertEqual(lines(.picked("A"), for: ana.id), ["Ben was asked: Do you tell her the truth. Answer: A) Tell her."])
        XCTAssertEqual(lines(.words("Half of it"), for: nil), ["Ben was asked: Do you tell her the truth. Answer: Half of it"])
        XCTAssertEqual(lines(nil, for: ana.id), ["Ben gave no answer, so: you change the subject."])
        XCTAssertEqual(lines(nil, for: ben.id), ["The story went on. So: you change the subject."])
        XCTAssertEqual(lines(.otherwise, for: ben.id), ["You answered: you change the subject."])
        q.otherwise = nil
        XCTAssertEqual(lines(.later, for: ana.id), ["It waits for Ben."])
        XCTAssertEqual(lines(.later, for: ben.id), ["This one still waits for you."])
        q.asked = []
        q.replies = [AskedQuestion.key(nil): .picked("A")]
        XCTAssertEqual(QuestionRules.resultLines(for: q, reader: nil, solo: true, name: called), ["You answered: A) Tell her."])
    }
}
