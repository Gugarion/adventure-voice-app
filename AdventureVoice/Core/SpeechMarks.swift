import Foundation

/// Whose words a stretch of a turn's shown text is. Counted in UTF-16 units of `ParsedTurn.body`, which itself
/// stays as it is, so copying, asking and older phones aren't affected.
struct SpeechMark: Codable, Hashable {
    var key: String          // the speaker's key, lowercased; "?1", "?2" for someone this phone may not know
    var start: Int
    var length: Int
    var end: Int { start + length }

    enum CodingKeys: String, CodingKey { case key = "k", start = "s", length = "n" }
}

/// Finds who says what from the DM's speaker tags, by the same rules the voices follow (Narrator.enqueue).
enum SpeechMarks {
    /// One line without its tags (the same text as StoryText.stripTags), and the marks in it. A new line always
    /// goes back to the narrator, so each line stands alone.
    static func line(_ tagged: String) -> (text: String, marks: [SpeechMark]) {
        guard tagged.contains("{") else { return (tagged, []) }
        var out = "", marks: [SpeechMark] = [], speaker: String?
        var from = tagged.startIndex
        func add(_ piece: Substring) {
            if let speaker { marks += spoken(piece, by: speaker, at: out.utf16.count) }
            out += piece
        }
        for tag in tagged.matches(of: #/\{([A-Za-z0-9_\- ]{1,40})(\|[^{}\n]{0,60})?\}/#) {
            add(tagged[from..<tag.range.lowerBound])
            let key = tag.output.1.trimmingCharacters(in: .whitespaces).lowercased()
            speaker = key.isEmpty || key == "narrator" || key == "dm" ? nil : key
            from = tag.range.upperBound
        }
        add(tagged[from...])
        return (out, marks)
    }

    /// Words that start with a quotation mark: only what's inside quotes is the character's ("she said" isn't).
    /// Without quotes, all of it is.
    private static func spoken(_ piece: Substring, by key: String, at offset: Int) -> [SpeechMark] {
        guard let first = piece.firstIndex(where: { !$0.isWhitespace && $0 != "*" }),
              let last = piece.lastIndex(where: { !$0.isWhitespace }) else { return [] }
        func mark(_ a: String.Index, _ b: String.Index) -> SpeechMark {
            SpeechMark(key: key, start: offset + piece.utf16.distance(from: piece.startIndex, to: a),
                       length: piece.utf16.distance(from: a, to: b))
        }
        guard piece[first] == "\"" || piece[first] == "\u{201C}" else { return [mark(first, piece.index(after: last))] }
        var marks: [SpeechMark] = [], open: String.Index?
        for i in piece[first...last].indices {
            if let start = open {
                guard piece[i] == "\"" || piece[i] == "\u{201D}" else { continue }
                marks.append(mark(start, piece.index(after: i)))
                open = nil
            } else if piece[i] == "\"" || piece[i] == "\u{201C}" {
                open = i
            }
        }
        if let open { marks.append(mark(open, piece.index(after: last))) }     // a quote still coming in
        return marks
    }

    /// The marks as a phone may have them: a speaker it may not know becomes "?1", "?2" within the turn, so neither
    /// their name nor their key goes along.
    static func known(_ marks: [SpeechMark], to names: [String: String]) -> [SpeechMark] {
        var strangers: [String] = []
        return marks.map { m in
            guard names[m.key] == nil else { return m }
            if !strangers.contains(m.key) { strangers.append(m.key) }
            return SpeechMark(key: "?\((strangers.firstIndex(of: m.key) ?? 0) + 1)", start: m.start, length: m.length)
        }
    }

    /// The marks that fall in one part of a line, counted from that part's beginning.
    static func marks(_ marks: [SpeechMark], in part: NSRange) -> [SpeechMark] {
        marks.compactMap { m in
            SpeechLines.part(of: NSRange(location: m.start, length: m.length), start: part.location, length: part.length)
                .map { SpeechMark(key: m.key, start: $0.location, length: $0.length) }
        }
    }

    // MARK: Speakers other phones may not know, in the text they read aloud

    /// What a speaker's key becomes for phones that may not know them. The same every time within a story, so the
    /// text and the list of voices agree even when they're sent apart.
    static func alias(_ key: String, story: UUID) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325                    // FNV-1a
        for byte in (story.uuidString + key.lowercased()).utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return "someone-" + String(hash, radix: 16)
    }

    /// A turn's tagged text with the keys of speakers outside `names` replaced by their alias.
    static func hidingSpeakers(_ tagged: String, except names: [String: String], story: UUID) -> String {
        guard tagged.contains("{") else { return tagged }
        var out = "", from = tagged.startIndex
        for tag in tagged.matches(of: #/\{([A-Za-z0-9_\- ]{1,40})(\|[^{}\n]{0,60})?\}/#) {
            let key = tag.output.1.trimmingCharacters(in: .whitespaces).lowercased()
            guard !key.isEmpty, key != "narrator", key != "dm", names[key] == nil else { continue }
            let mood = tag.output.2.map { String($0) } ?? ""
            out += String(tagged[from..<tag.range.lowerBound])
            out += "{\(alias(key, story: story))\(mood)}"
            from = tag.range.upperBound
        }
        return out + String(tagged[from...])
    }
}

/// Lays a turn out as narration and speech lines. Cuts only between sentences, so `"Run," she said` stays whole.
enum SpeechLines {
    /// Who speaks in a turn, in the order they first do. Only those in `names`: the ones this phone may know.
    static func speakers(_ marks: [SpeechMark], known names: [String: String]) -> [String] {
        marks.reduce(into: []) { out, m in
            if names[m.key] != nil, !out.contains(m.key) { out.append(m.key) }
        }
    }

    /// The Codex page of a speaker among the cards this phone has: by key, else someone of that name, else someone
    /// also called that. Never an inn or a ship that shares the name.
    static func page(of key: String, name: String, in cards: [WorldCard]) -> String? {
        if let same = cards.first(where: { $0.id.lowercased() == key }) { return same.id }
        let folded = WorldRules.fold(name)
        let beings = cards.filter { ["person", "ruler", "creature"].contains($0.kind) }
        let found = beings.first { WorldRules.fold($0.name) == folded }
            ?? beings.first { ($0.aliases ?? []).contains { WorldRules.fold($0) == folded } }
        return found?.id
    }

    struct Block: Hashable, Identifiable {
        var id: Int
        var text: String
        var start: Int               // where its text begins in the turn, in UTF-16 units
        var speaker: String?         // nil: narration
        var showsSpeaker = false     // the first of their lines since someone else spoke
    }

    /// Narration this short between two lines of one speaker stays with them.
    static let shortNarration = 90

    static func blocks(_ body: String, marks: [SpeechMark]) -> [Block] {
        let ns = body as NSString
        let marks = marks.filter { $0.start >= 0 && $0.length > 0 && $0.end <= ns.length }
        guard !marks.isEmpty else { return [Block(id: 0, text: body, start: 0)] }
        var spans: [(range: NSRange, speaker: String?)] = []
        var at = 0
        while at < ns.length {
            let found = ns.range(of: "\n", range: NSRange(location: at, length: ns.length - at))
            let end = found.location == NSNotFound ? ns.length : found.location
            for s in paragraph(NSRange(location: at, length: end - at), ns, marks) {
                if s.speaker == nil, let last = spans.last, last.speaker == nil {
                    spans[spans.count - 1].range = NSUnionRange(last.range, s.range)
                } else {
                    spans.append(s)
                }
            }
            at = end + 1
        }
        var out: [Block] = []
        var speaking: String?           // narration between two lines of one person doesn't start them anew
        for s in spans {
            let r = trimmed(s.range, ns)
            guard r.length > 0 else { continue }
            out.append(Block(id: out.count, text: ns.substring(with: r), start: r.location, speaker: s.speaker,
                             showsSpeaker: s.speaker != nil && s.speaker != speaking))
            speaking = s.speaker ?? speaking
        }
        return out
    }

    private static func paragraph(_ range: NSRange, _ ns: NSString, _ marks: [SpeechMark]) -> [(range: NSRange, speaker: String?)] {
        guard trimmed(range, ns).length > 0 else { return [] }
        let here = marks.filter { $0.start < NSMaxRange(range) && $0.end > range.location }
        guard !here.isEmpty else { return [(range, nil)] }
        var parts: [(range: NSRange, speaker: String?)] = []
        for s in sentences(range, ns) {
            let who = Set(here.filter { $0.start < NSMaxRange(s) && $0.end > s.location }.map(\.key))
            if who.count > 1 { return [(range, nil)] }        // two speakers in one sentence: the paragraph stays prose
            parts.append((s, who.first))
        }
        let owners = parts.map(\.speaker)
        for i in parts.indices.dropFirst() where owners[i] == nil && parts[i].range.length <= shortNarration {
            guard let before = parts[i - 1].speaker else { continue }
            let between = i + 1 < owners.count && owners[i + 1] == before
            // With someone else speaking next, "Tomas shouts from the stairs." is about them unless it names this one.
            let othersNext = i + 1 < owners.count && owners[i + 1] != nil && !between
            let says = owners[i - 1] != nil
                && isAttribution(ns.substring(with: parts[i].range), of: before, mustName: othersNext)
            if between || says { parts[i].speaker = before }
        }
        return parts.reduce(into: []) { out, p in
            if let last = out.last, last.speaker == p.speaker {
                out[out.count - 1].range = NSUnionRange(last.range, p.range)
            } else {
                out.append(p)
            }
        }
    }

    /// `"Run!" Mira says.`: a sentence of its own by its capital, but it belongs to the words before it.
    private static func isAttribution(_ s: String, of key: String, mustName: Bool) -> Bool {
        let words = s.split { !$0.isLetter && $0 != "'" }.prefix(4).map { $0.lowercased() }
        guard let first = words.first, !["nobody", "none", "no"].contains(first) else { return false }   // "Nobody answers."
        if mustName, !key.split(whereSeparator: { !$0.isLetter }).contains(where: { $0 == first }) { return false }
        return words.dropFirst().contains(where: sayingVerbs.contains)
    }

    private static let sayingVerbs: Set<String> = [
        "says", "said", "asks", "asked", "whispers", "whispered", "shouts", "shouted", "yells", "yelled", "mutters",
        "muttered", "murmurs", "murmured", "replies", "replied", "answers", "answered", "calls", "called", "cries",
        "cried", "growls", "growled", "hisses", "hissed", "snaps", "snapped", "adds", "added",
    ]
    private static let shortForms: Set<String> = ["mr", "mrs", "ms", "dr", "st", "sr", "jr", "lt", "sgt", "capt", "prof"]

    /// The last sentence of a turn that the narrator tells: nobody's speech, not a question, and not from a heading or
    /// a list. Without the text's marks; nil when there's none.
    static func lastNarrated(_ body: String, speech: [SpeechMark]) -> String? {
        let ns = body as NSString
        var paragraphs: [NSRange] = [], at = 0
        while at < ns.length {
            let whole = ns.lineRange(for: NSRange(location: at, length: 0))
            paragraphs.append(whole)
            at = NSMaxRange(whole)
        }
        for p in paragraphs.reversed() {
            let line = ns.substring(with: p).trimmingCharacters(in: .whitespacesAndNewlines)
            if ["#", "- ", "* ", ">"].contains(where: line.hasPrefix) { continue }
            for s in sentences(p, ns).reversed() where !insideQuotes(s.location, from: p.location, ns) && !speech.contains(where: { $0.start < NSMaxRange(s) && $0.end > s.location }) {
                let plain = ns.substring(with: s).filter { !"*_#".contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines)
                guard plain.contains(where: \.isLetter), !plain.contains(where: { "\"\u{201C}\u{201D}".contains($0) }),
                      let end = plain.last(where: { !")\u{2019}'".contains($0) }), ".!\u{2026}".contains(end) else { continue }
                return plain
            }
        }
        return nil
    }

    /// Whether a quote opened earlier in the paragraph is still open here.
    private static func insideQuotes(_ at: Int, from start: Int, _ ns: NSString) -> Bool {
        var open = false
        for c in ns.substring(with: NSRange(location: start, length: at - start)) {
            switch c {
            case "\"": open.toggle()
            case "\u{201C}": open = true
            case "\u{201D}": open = false
            default: break
            }
        }
        return open
    }

    /// The sentences of a paragraph, each with the space after it. A small letter next means the sentence goes on
    /// (`"Run!" she says`), and so does a title or an initial ("Mr. Vale"). Words cut off by a dash at the end of a
    /// quote end one too (`"Wait—" The roof caves in.`).
    static func sentences(_ range: NSRange, _ ns: NSString) -> [NSRange] {
        func character(_ i: Int) -> Character? {
            i < NSMaxRange(range) ? Character(Unicode.Scalar(ns.character(at: i)) ?? "\u{FFFD}") : nil
        }
        var out: [NSRange] = [], start = range.location, i = range.location
        while i < NSMaxRange(range) {
            guard let c = character(i) else { break }
            let closes = character(i + 1).map { $0 == "\"" || $0 == "\u{201D}" } ?? false
            guard ".!?…".contains(c) || (closes && "—–-".contains(c)) else { i += 1; continue }
            var next = i + 1
            while let c = character(next), ".!?…\"\u{201D}’')*_".contains(c) { next += 1 }
            var after = next
            while let c = character(after), c.isWhitespace { after += 1 }
            guard after > next || after == NSMaxRange(range) else { i = next; continue }
            if let c = character(after), c.isLowercase { i = after; continue }
            if c == ".", next == i + 1 {
                let word = ns.substring(with: NSRange(location: start, length: i - start)).split { !$0.isLetter }.last.map(String.init) ?? ""
                let initial = word.count == 1 && word != "I" && word != "a"
                if after < NSMaxRange(range), initial || shortForms.contains(word.lowercased()) { i = after; continue }
            }
            out.append(NSRange(location: start, length: after - start))
            start = after
            i = after
        }
        if start < NSMaxRange(range) { out.append(NSRange(location: start, length: NSMaxRange(range) - start)) }
        return out
    }

    private static func trimmed(_ r: NSRange, _ ns: NSString) -> NSRange {
        func blank(_ i: Int) -> Bool {
            Unicode.Scalar(ns.character(at: i)).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
        }
        var a = r.location, b = NSMaxRange(r)
        while a < b, blank(a) { a += 1 }
        while b > a, blank(b - 1) { b -= 1 }
        return NSRange(location: a, length: b - a)
    }

    // MARK: Reading along

    /// Where the line being read aloud is in the turn's text. A line can run over several blocks (the narrator reads
    /// neighbouring lines in one go), so it's looked for in the whole text. Searches on from the last line read, so
    /// a repeated phrase lights the right one; from the top when it isn't further on (the turn is being read again).
    static func place(of line: String, in text: String, after cursor: Int) -> NSRange? {
        find(line, in: text, from: max(0, cursor)) ?? (cursor > 0 ? find(line, in: text) : nil)
    }

    /// The part of a stretch of the turn that falls in a text starting at `start`, counted from that text's own
    /// beginning; nil when none of it does.
    static func part(of range: NSRange, start: Int, length: Int) -> NSRange? {
        let a = max(range.location, start), b = min(NSMaxRange(range), start + length)
        return b > a ? NSRange(location: a - start, length: b - a) : nil
    }

    /// A line's words in a text, whatever the spacing or line breaks.
    static func find(_ line: String, in text: String, from: Int = 0) -> NSRange? {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        let length = (text as NSString).length
        guard !words.isEmpty, from <= length,
              let re = try? NSRegularExpression(pattern: words.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "\\s+"))
        else { return nil }
        let r = re.firstMatch(in: text, range: NSRange(location: from, length: length - from))?.range
        return r.flatMap { $0.length > 0 ? $0 : nil }
    }
}
