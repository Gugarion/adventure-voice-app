import Foundation

struct SceneLine: Hashable {
    var scene: String
    var cast: [String]
    var place: String?
    var shot: String? = nil         // close-up, medium or wide (SceneShotRules)
    var focus: [String] = []        // those in the cast the moment is about; only they get reference pictures
    var view: String? = nil         // wide shots: one of the place's views (PlateRules.viewID), painted from that spot
}

struct ParsedTurn: Hashable {
    var body: String                         // narration to show (options and scene line removed)
    var speech: [SpeechMark] = []            // who says which words of it, from the speaker tags
    var options: [TurnOption]                // the shared A) B) C)
    var scene: SceneLine?
    var playerOptions: [PlayerOptions] = []  // encounter and planning rounds: each player's own options
    var yourCall: YourCallCheck? = nil       // a check-in: the DM asks a player before their character acts
    var snap = false                         // a split-second moment: only the spotlight player answers
    var startsInterviews = false             // the shared setup is done: each player makes a character privately
    var reconcile: Reconciliation? = nil     // two moves clashed: only these players answer, with their own options
    var clock: String? = nil                 // a split scene's story-time countdown, "the guards return in 3 minutes"
    var stakes: FateStakes? = nil            // the next move's outcome is in doubt: the app may draw a fate check for it
    var moment: MomentLine? = nil            // how the table answers this turn, as the DM wrote it (MomentRules)
    var questions: [AskLine] = []            // put to named players, each with its own answers; never in the body
    var hostNotes: [String] = []             // about the app, for the host only: beside the text, never read aloud

    /// The whole table got the same options: none written for one player, and no question put to some of them.
    var offersTheTable: Bool {
        !options.isEmpty && playerOptions.isEmpty && yourCall == nil && !snap && reconcile == nil
            && moment?.kind != .everyone && !(moment?.kind == .call && moment?.quick == true)
    }

    /// The options for a player, found by any of their keys (character key, character or player name),
    /// or the shared ones when this turn has none for them.
    func options(for keys: [String]) -> [TurnOption] {
        let wanted = Set(keys.map { $0.lowercased() })
        return playerOptions.first { wanted.contains($0.key) }?.options ?? options
    }
}

/// Says whose a lettered line is while a turn is read. A player's block holds one A): a second one begins the options
/// for everyone else, which the DM sometimes writes after the blocks. Taken as one list the two would make no clean
/// set, and the whole table would read that player's options in the story text.
struct OptionOwner {
    private var inBlock = false, begun = false

    mutating func beginBlock() { inBlock = true; begun = false }
    mutating func endBlock() { inBlock = false }

    /// Whether the line belongs to the player's block being read. Otherwise it's for the whole table.
    mutating func isOwn(_ letter: String) -> Bool {
        if letter == "A", begun { inBlock = false }
        if inBlock, letter == "A" { begun = true }
        return inBlock
    }
}

/// One player's options in an encounter or planning round: `[[options: key]]` followed by A) B) and maybe C).
struct PlayerOptions: Hashable {
    var key: String                          // lowercased, as the DM wrote it
    var options: [TurnOption]
}

struct TurnOption: Codable, Hashable {
    var letter: String
    var text: String

    /// The option a reply picked ("B) Run", possibly after a speaker's name), or nil for anything typed freely.
    static func picked(_ options: [TurnOption], reply: String) -> TurnOption? {
        options.first { reply.contains("\($0.letter)) \($0.text)") }
    }

    /// The option of a reply that's only its letter ("b", "B.", "Mira: B"), or nil.
    static func bare(_ options: [TurnOption], reply: String) -> TurnOption? {
        let said = reply.range(of: ": ", options: .backwards).map { reply[$0.upperBound...] } ?? reply[...]
        let letter = said.trimmingCharacters(in: CharacterSet(charactersIn: " \n().")).uppercased()
        return options.first { $0.letter == letter }
    }
}

enum TurnParser {
    private enum Line { case text(String, [SpeechMark]), note }

    /// The turn while it streams in: no speaker tag still being written, and nothing from the first marker on.
    static func live(_ raw: String) -> ParsedTurn {
        var s = raw.components(separatedBy: "[[")[0]
        if let open = s.lastIndex(of: "{"), !s[open...].contains("}") { s = String(s[..<open]) }
        return parse(s, whole: false)
    }

    /// `onlyLettered`: only A) B) C) are choices, any other list is text (an answer to Apply now may list what it did).
    static func parse(_ text: String, onlyLettered: Bool = false) -> ParsedTurn { parse(text, whole: true, onlyLettered: onlyLettered) }

    private static func parse(_ text: String, whole isWhole: Bool, onlyLettered: Bool = false) -> ParsedTurn {
        var lines: [Line] = []
        var scene: SceneLine?
        var blocks: [(key: String, options: [(String, String)])] = []
        var owner = OptionOwner()
        var call: YourCallCheck?
        var snap = false
        var interviews = false
        var reconcile: Reconciliation?
        var clock: String?
        var stakes: FateStakes?

        let asides = TurnAsides(withoutOutOfCharacterBrackets(text, whole: isWhole), whole: isWhole)
        for told in asides.lines {
            if told.isOnlyAside {
                if told.isHostNote { lines.append(.note) }
                continue
            }
            let (raw, speech) = SpeechMarks.line(told.text) // {speaker|mood} tags never show
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let key = optionsMarker(line) { blocks.append((key, [])); owner.beginBlock(); continue }
            if let m = YourCallRules.marker(line) { call = YourCallCheck(key: m.key, text: m.text); continue }
            if isSnapMarker(line) { snap = true; continue }
            if line.hasPrefix(DirectorNote.noteTag) { continue }        // for the DM alone, should it ever repeat it
            if LobbyRules.isInterviewsMarker(line) { interviews = true; continue }
            if let r = TogetherRules.reconcileMarker(line) {
                reconcile = Reconciliation(keys: r.keys, text: r.text)
                if !r.text.isEmpty {                                          // the clash is part of the story
                    let part = (raw as NSString).range(of: r.text, options: .backwards)
                    lines.append(.text(r.text, part.location == NSNotFound ? [] : SpeechMarks.marks(speech, in: part)))
                }
                continue
            }
            if let c = TogetherRules.clockMarker(line) { clock = c; continue }
            if let s = FateCheck.stakesMarker(line) { stakes = s; continue }
            if let s = parseScene(line) { scene = s; continue }
            if let m = OptionLine.match(line) {
                let letter = m.letter, optionText = m.text
                if call != nil {
                    call?.alternatives.append(TurnOption(letter: letter, text: optionText))
                } else if owner.isOwn(letter) {
                    blocks[blocks.count - 1].options.append((letter, optionText))
                } else {
                    lines.append(.text(raw, []))
                }
                continue
            }
            lines.append(.text(raw, speech))
        }
        let listed = lines.map { line -> ChoiceList.Line in
            switch line {
            case .text(let t, _): return .told(t)
            case .note: return .note
            }
        }
        let separate = onlyLettered || !blocks.isEmpty || call != nil || reconcile != nil || !asides.questions.isEmpty
        let choices = ChoiceList.read(listed, separate: separate, whole: isWhole)
        var bodyLines: [(text: String, speech: [SpeechMark])] = []
        var tookOut = false                                     // what stood here isn't shown, nor are its blank lines
        for (i, line) in lines.enumerated() {
            guard case .text(let t, let speech) = line, !choices.chosen.contains(i), !choices.repeated.contains(i) else {
                tookOut = true
                continue
            }
            if t.trimmingCharacters(in: .whitespaces).isEmpty {
                if tookOut, bodyLines.last?.text.trimmingCharacters(in: .whitespaces).isEmpty != false { continue }
            } else {
                tookOut = false
            }
            bodyLines.append((text: t, speech: speech))
        }
        var players: [PlayerOptions] = []
        for b in blocks {
            let letters = b.options.map(\.0)
            if letters == ["A", "B"] || letters == ["A", "B", "C"], !players.contains(where: { $0.key == b.key }) {
                players.append(PlayerOptions(key: b.key, options: b.options.map { TurnOption(letter: $0.0, text: $0.1) }))
            } else {
                bodyLines += b.options.map { (text: "\($0.0)) \($0.1)", speech: []) }
            }
        }
        let whole = bodyLines.map { $0.text }.joined(separator: "\n")
        let body = whole.trimmingCharacters(in: .whitespacesAndNewlines)
        let blank = whole.unicodeScalars.prefix { CharacterSet.whitespacesAndNewlines.contains($0) }
        var at = -String(String.UnicodeScalarView(blank)).utf16.count
        var speech: [SpeechMark] = []
        for line in bodyLines {
            speech += line.speech.map { SpeechMark(key: $0.key, start: $0.start + at, length: $0.length) }
            at += line.text.utf16.count + 1
        }
        let buttons = choices.chosen.compactMap { i -> String? in
            guard case .text(let t, _) = lines[i] else { return nil }
            return ChoiceList.mark(t)?.text
        }.enumerated().map { TurnOption(letter: ChoiceList.letter($0.offset), text: $0.element) }
        return ParsedTurn(body: body, speech: speech, options: buttons, scene: scene, playerOptions: players, yourCall: call, snap: snap,
                          startsInterviews: interviews, reconcile: reconcile, clock: clock, stakes: stakes, moment: asides.moment,
                          questions: asides.questions, hostNotes: asides.hostNotes)
    }

    /// Out-of-character replies (session zero, recaps) come wrapped in [square brackets]. The brackets are for the
    /// DM's own bookkeeping; on screen they'd only cling to the first word and the last option ("...Landing]").
    /// Removes the opening bracket and the one that closes it, leaving [[scene: ...]] lines and a note to the host
    /// (TurnAsides) alone. `whole`: false while the turn is still being written.
    static func withoutOutOfCharacterBrackets(_ text: String, whole: Bool = true) -> String {
        let chars = Array(text)
        guard let first = chars.firstIndex(where: { !$0.isWhitespace }), chars[first] == "[",
              first + 1 >= chars.count || chars[first + 1] != "[",
              !TurnAsides.mayOpenHostNote(String(chars[first...]), whole: whole) else { return text }
        var depth = 0, i = first + 1, close: Int?
        while i < chars.count {
            if chars[i] == "[" && i + 1 < chars.count && chars[i + 1] == "[" {      // skip a whole [[...]]
                if let end = text.range(of: "]]", range: text.index(text.startIndex, offsetBy: i)..<text.endIndex) {
                    i = text.distance(from: text.startIndex, to: end.upperBound)
                    continue
                }
                break
            }
            if chars[i] == "[" { depth += 1 }
            if chars[i] == "]" {
                if depth == 0 { close = i; break }
                depth -= 1
            }
            i += 1
        }
        var out = chars
        if let close { out.remove(at: close) }
        out.remove(at: first)
        return String(out)
    }

    /// A turn as another phone reads it aloud: speaker tags kept, without the options written for other players
    /// (`keys`: this phone's player's), without the scene line, which names who is in the picture, and without the
    /// moment line and any question to a player. `whole`: false while the turn is still being written.
    static func spoken(_ text: String, keys: [String], whole: Bool = true) -> String {
        let mine = Set(keys.map { $0.lowercased() })
        var out: [String] = [], owner = OptionOwner(), ownBlock = false, hasOwn = false, inCall = false, inScene = false
        for told in TurnAsides(text, whole: whole).lines where !told.isOnlyAside {
            let tagged = told.text
            let line = StoryText.stripTags(tagged).trimmingCharacters(in: .whitespaces)
            if inScene {
                if line.contains("]]") { inScene = false }
                continue
            }
            if line.hasPrefix(DirectorNote.noteTag) { continue }
            if line.hasPrefix("[[") {
                if let key = optionsMarker(line) {
                    owner.beginBlock()
                    inCall = false
                    ownBlock = mine.contains(key)
                    if !ownBlock { continue }
                    hasOwn = true
                } else if YourCallRules.marker(line) != nil {
                    owner.endBlock()
                    inCall = true               // the options after it are that question's
                } else if line.firstMatch(of: #/(\[\[|\|)\s*scene\s*:/#.ignoresCase()) != nil {
                    inScene = !line.contains("]]")
                    continue
                }
            }
            // Only options this phone doesn't show go: another player's, and the table's for someone with their own.
            // Anything else after them is told to everyone, as on screen.
            if let m = OptionLine.match(line), !inCall, owner.isOwn(m.letter) ? !ownBlock : hasOwn { continue }
            out.append(tagged)
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    /// `[[snap]]`: a split-second moment for the spotlight player alone.
    static func isSnapMarker(_ line: String) -> Bool {
        line.firstMatch(of: #/^\[\[\s*snap\s*\]\]$/#.ignoresCase()) != nil
    }

    /// `[[options: mira]]` starts one player's options; returns the key, lowercased.
    static func optionsMarker(_ line: String) -> String? {
        guard let m = line.firstMatch(of: #/^\[\[\s*options\s*:\s*([^\]]+?)\s*\]\]$/#.ignoresCase()) else { return nil }
        let key = String(m.1).lowercased()
        return key.isEmpty ? nil : key
    }

    /// [[scene: ... | shot: medium | focus: a | cast: a, b | place: c | view: d]]
    static func parseScene(_ line: String) -> SceneLine? {
        guard line.hasPrefix("[["), let end = line.range(of: "]]") else { return nil }
        let inner = line[line.index(line.startIndex, offsetBy: 2)..<end.lowerBound]
        var scene = "", cast: [String] = [], place: String?, shot: String?, focus: [String] = [], view: String?
        func keys(_ s: String) -> [String] {
            s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        }
        for part in inner.split(separator: "|") {
            let kv = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { continue }
            switch kv[0].lowercased() {
            case "scene": scene = kv[1]
            case "cast": cast = keys(kv[1])
            case "focus": focus = keys(kv[1])
            case "shot": shot = kv[1].isEmpty ? nil : kv[1].lowercased()
            case "place": place = kv[1].isEmpty ? nil : kv[1].lowercased()
            case "view": view = kv[1].isEmpty ? nil : kv[1].lowercased()
            default: break
            }
        }
        // Focus people are in view too, whether or not the DM listed them in the cast, and come first.
        cast = focus + cast.filter { !focus.contains($0) }
        return scene.isEmpty ? nil : SceneLine(scene: scene, cast: cast, place: place, shot: shot, focus: focus, view: view)
    }
}
