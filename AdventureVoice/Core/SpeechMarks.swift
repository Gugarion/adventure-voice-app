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
}

/// Lays a turn out as narration and speech lines. Cuts only between sentences, so `"Run," she said` stays whole.
enum SpeechLines {
    struct Block: Hashable, Identifiable {
        var id: Int
        var text: String
        var start: Int               // where its text begins in the turn, in UTF-16 units
        var speaker: String?         // nil: narration
        var showsSpeaker = false     // the first of the speaker's lines in a row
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
        for s in spans {
            let r = trimmed(s.range, ns)
            guard r.length > 0 else { continue }
            out.append(Block(id: out.count, text: ns.substring(with: r), start: r.location, speaker: s.speaker,
                             showsSpeaker: s.speaker != nil && out.last?.speaker != s.speaker))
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
            let says = owners[i - 1] != nil && isAttribution(ns.substring(with: parts[i].range))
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
    private static func isAttribution(_ s: String) -> Bool {
        let words = s.split { !$0.isLetter && $0 != "'" }.prefix(4).map { $0.lowercased() }
        return words.dropFirst().contains(where: sayingVerbs.contains)
    }

    private static let sayingVerbs: Set<String> = [
        "says", "said", "asks", "asked", "whispers", "whispered", "shouts", "shouted", "yells", "yelled", "mutters",
        "muttered", "murmurs", "murmured", "replies", "replied", "answers", "answered", "calls", "called", "cries",
        "cried", "growls", "growled", "hisses", "hissed", "snaps", "snapped", "adds", "added",
    ]
    private static let shortForms: Set<String> = ["mr", "mrs", "ms", "dr", "st", "sr", "jr", "lt", "sgt", "capt", "prof"]

    /// The sentences of a paragraph, each with the space after it. A small letter next means the sentence goes on
    /// (`"Run!" she says`), and so does a title or an initial ("Mr. Vale").
    static func sentences(_ range: NSRange, _ ns: NSString) -> [NSRange] {
        func character(_ i: Int) -> Character? {
            i < NSMaxRange(range) ? Character(Unicode.Scalar(ns.character(at: i)) ?? "\u{FFFD}") : nil
        }
        var out: [NSRange] = [], start = range.location, i = range.location
        while i < NSMaxRange(range) {
            guard let c = character(i), ".!?…".contains(c) else { i += 1; continue }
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

    /// Where the line being read aloud is: which block, and which of its characters.
    struct Place: Equatable {
        var block: Int
        var range: NSRange
        var end: Int                 // in the turn, where the next line is looked for
    }

    /// Searches on from the last line read, so a repeated phrase lights the right one; from the top when it isn't
    /// further on (the turn is being read again).
    static func place(of line: String, in blocks: [Block], after cursor: Int) -> Place? {
        func search(from: Int) -> Place? {
            for (i, b) in blocks.enumerated() {
                let length = (b.text as NSString).length
                guard b.start + length > from else { continue }
                if let r = find(line, in: b.text, from: max(0, from - b.start)) {
                    return Place(block: i, range: r, end: b.start + NSMaxRange(r))
                }
            }
            return nil
        }
        return search(from: cursor) ?? (cursor > 0 ? search(from: 0) : nil)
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
