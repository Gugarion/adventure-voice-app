import Foundation

/// "Story so far": what the DM remembers, as far as the players may see it, and "That's not right" notes back.
///
/// The page is built by allow-list. Only data the app knows is player-safe goes in:
/// - three sections of the story notes (the bible with the DM Vault already cut out): the chapter log, the current
///   state and the open threads. Every other section is left out, whatever it is called, so a section the DM adds
///   later (or one renamed) stays hidden until it's added here on purpose;
/// - the lore glossary, which the DM writes only from what the players have learned (app-instructions.md);
/// - the names of characters and places in the visual guide, which players can already see. Other kinds of entry
///   (species, designs, vehicles, objects, anything new) only decide nothing: they're never listed by themselves.
/// On top of that, any heading or line that mentions the vault, a secret, a spoiler or the DM alone is dropped,
/// so a DM that tucks a secret inside an allowed section still doesn't show it.
enum StorySoFar {
    /// A bible section the page may show. Anything without a case here is hidden.
    enum Section: Equatable {
        case chapterLog, now, threads
    }

    /// One chapter's lines from the chapter log. `chapter` is nil for lines that name no chapter.
    struct ChapterRecap: Equatable {
        var chapter: Int?
        var lines: [String]
    }

    /// A person, place or other name, with what the players know about it (empty when only the name is known).
    struct Name: Equatable, Identifiable {
        var name: String
        var about: String
        var id: String { name }
    }

    struct Page: Equatable {
        var chapters: [ChapterRecap] = []   // what has happened, chapter by chapter
        var now: [String] = []              // where things stand
        var people: [Name] = []
        var places: [Name] = []
        var otherNames: [Name] = []         // lore that isn't a known person or place
        var threads: [String] = []          // still open

        var isEmpty: Bool {
            chapters.isEmpty && now.isEmpty && people.isEmpty && places.isEmpty && otherNames.isEmpty && threads.isEmpty
        }
    }

    // MARK: Building the page

    /// The page from the story notes, the lore and the visual guide's entries. `notes` may be the whole bible:
    /// the DM Vault is cut out first, and then only the allowed sections are read. A joined phone, which has no
    /// visual guide, passes no entries, and its lore all goes under other names.
    static func page(notes: String, lore: [LoreEntry], guide: [VisualEntry] = []) -> Page {
        var page = Page()
        readNotes(StoryText.playerView(of: notes), into: &page)
        sortNames(lore: lore, guide: guide, into: &page)
        return page
    }

    /// Which section a heading starts, or nil to hide what follows. Headings come as the DM writes them:
    /// "## 7. Chapter log", "Open threads:", "**Current state**".
    static func section(forHeading heading: String) -> Section? {
        let h = plainHeading(heading)
        guard !denied(h) else { return nil }
        if h.hasPrefix("chapter log") || h == "chapters" || h.hasPrefix("story so far") { return .chapterLog }
        if h.hasPrefix("current state") || h.hasPrefix("where things stand") { return .now }
        if h.hasPrefix("open threads") || h.hasPrefix("open hooks") || h.hasPrefix("unresolved threads") { return .threads }
        return nil
    }

    /// Words that keep a heading or line off the page, wherever it is. Better to drop a harmless line about a
    /// "secret door" than to show one the DM meant to keep.
    static let deniedWords = ["vault", "secret", "spoiler", "dm only", "dm-only", "dm's eyes", "for the dm",
                              "player doesn't know", "players don't know", "player does not know", "players do not know",
                              "unknown to", "hidden from", "not yet revealed", "twist", "foreshadow"]

    static func denied(_ text: String) -> Bool {
        let t = text.lowercased()
        return deniedWords.contains { t.contains($0) }
    }

    /// The names of the bible's own sections (framework.md), so a numbered or bold line with one of them is
    /// read as a heading even without "#". A numbered line with any other text is an ordinary line.
    static let knownSections = ["premise", "premise and tone", "player character", "player characters", "cast",
                                "world", "world rules", "current state", "open threads", "chapter log", "session zero",
                                "session zero settings", "party", "characters", "places", "factions", "timeline",
                                "rules of the table"]

    private struct Heading { var level: Int; var text: String }

    /// The line as a heading, or nil for an ordinary line.
    private static func heading(_ line: String) -> Heading? {
        let t = line.trimmingCharacters(in: .whitespaces)
        let hashes = t.prefix { $0 == "#" }.count
        if hashes > 0 { return Heading(level: hashes, text: String(t.dropFirst(hashes))) }
        let plain = plainHeading(t)
        let known = knownSections.contains { plain == $0 || plain.hasPrefix($0 + " (") } || plain.contains("vault")
        let bold = t.hasPrefix("**") && t.hasSuffix("**") || t.hasPrefix("__") && t.hasSuffix("__")
        let numbered = t.firstMatch(of: #/^\d+[.)]\s/#) != nil
        let shortLabel = t.hasSuffix(":") && t.count <= 40
        guard known, bold || numbered || shortLabel else { return nil }
        return Heading(level: 2, text: t)
    }

    /// A heading without its markdown, numbering and closing colon, lower-cased.
    private static func plainHeading(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "#*_ "))
        if let m = t.firstMatch(of: #/^\d+[.)]\s*/#) { t = String(t[m.range.upperBound...]) }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "*_: ")).lowercased()
        return t
    }

    private static func readNotes(_ notes: String, into page: inout Page) {
        var current: Section?
        var currentLevel = 0
        var skipUntil: Int?                  // inside a denied heading: skip until a heading this level or higher
        var chapter: Int?
        for raw in notes.components(separatedBy: "\n") {
            if let h = heading(raw) {
                if let s = skipUntil, h.level > s { continue }
                skipUntil = nil
                if denied(h.text) {
                    skipUntil = h.level
                    if current != nil && h.level <= currentLevel { current = nil }
                    continue
                }
                if let s = section(forHeading: h.text) {
                    current = s
                    currentLevel = h.level
                    chapter = nil
                    continue
                }
                if let c = current, h.level > currentLevel {
                    // A heading inside an allowed section ("### Chapter 2") is read as one of its lines.
                    add(clean(h.text), to: c, chapter: &chapter, page: &page)
                    continue
                }
                current = nil
                continue
            }
            guard skipUntil == nil, let c = current else { continue }
            add(clean(raw), to: c, chapter: &chapter, page: &page)
        }
    }

    private static func add(_ line: String, to section: Section, chapter: inout Int?, page: inout Page) {
        guard !line.isEmpty, !denied(line) else { return }
        switch section {
        case .now: page.now.append(line)
        case .threads: page.threads.append(line)
        case .chapterLog:
            var text = line
            if let found = chapterPrefix(line) {
                chapter = found.0
                text = found.1
            }
            guard !text.isEmpty else { return }       // "Chapter 2" alone heads the lines after it
            if let last = page.chapters.last, last.chapter == chapter {
                page.chapters[page.chapters.count - 1].lines.append(text)
            } else {
                page.chapters.append(ChapterRecap(chapter: chapter, lines: [text]))
            }
        }
    }

    /// "Chapter 3: The ford" or "Ch. 3 - The ford" -> (3, "The ford").
    static func chapterPrefix(_ line: String) -> (Int, String)? {
        guard let m = line.firstMatch(of: #/^(?i)(?:chapter|ch\.?)\s*(\d+)\s*[:.\-–—)]*\s*(.*)$/#), let n = Int(m.1) else { return nil }
        return (n, String(m.2).trimmingCharacters(in: .whitespaces))
    }

    /// A line without its bullet, numbering, markdown and speaker tags.
    static func clean(_ line: String) -> String {
        var t = StoryText.stripTags(line).trimmingCharacters(in: .whitespaces)
        if let m = t.firstMatch(of: #/^(?:[-*•+]\s+|\d+[.)]\s+)/#) { t = String(t[m.range.upperBound...]) }
        for junk in ["**", "__", "`", "#"] { t = t.replacingOccurrences(of: junk, with: "") }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// People and places from the visual guide's characters and places, each with its lore when there is some;
    /// the rest of the lore under other names.
    private static func sortNames(lore: [LoreEntry], guide: [VisualEntry], into page: inout Page) {
        var used = Set<UUID>()
        func loreFor(_ e: VisualEntry) -> LoreEntry? {
            lore.first { $0.key?.lowercased() == e.key.lowercased() }
                ?? lore.first { $0.term.caseInsensitiveCompare(e.name) == .orderedSame }
        }
        for e in guide {
            let name = e.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !denied(name) else { continue }
            let l = loreFor(e)
            let about = l.map(\.description) ?? ""
            let item = Name(name: name, about: denied(about) ? "" : about)
            switch e.kind {
            case "character":
                guard !page.people.contains(where: { $0.name == name }) else { continue }
                page.people.append(item)
            case "place":
                guard !page.places.contains(where: { $0.name == name }) else { continue }
                page.places.append(item)
            default:
                continue                          // species, designs, vehicles, objects and new kinds: not listed
            }
            if let l { used.insert(l.id) }
        }
        for l in lore where !used.contains(l.id) {
            let term = l.term.trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty, !denied(term) else { continue }
            page.otherNames.append(Name(name: term, about: denied(l.description) ? "" : l.description))
        }
        let byName: (Name, Name) -> Bool = { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        page.people.sort(by: byName)
        page.places.sort(by: byName)
        page.otherNames.sort(by: byName)
    }

    // MARK: "That's not right"

    static let maxCorrectionLength = 300

    /// A correction's text as it's kept: trimmed, on one line, short, and unable to pass itself off as one of the
    /// app's own [[notes]]. Nil when nothing is left.
    static func cleanCorrection(_ raw: String) -> String? {
        var t = raw.replacingOccurrences(of: "[[", with: "(").replacingOccurrences(of: "]]", with: ")")
        t = t.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        t = String(t.prefix(maxCorrectionLength)).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }

    /// A joined phone sends its correction as a question to the DM marked with this, so phones need nothing new
    /// to carry it; the host's phone takes it as a correction (TableMoveRules), never as a question.
    static let correctionTag = "[[story correction]] "

    static func correctionQuestion(_ text: String) -> String { correctionTag + text }

    /// The correction in a question from a joined phone, or nil when it's an ordinary question.
    static func correction(inQuestion q: String) -> String? {
        guard q.hasPrefix(correctionTag) else { return nil }
        return cleanCorrection(String(q.dropFirst(correctionTag.count)))
    }

    /// The hidden note that takes the players' corrections to the DM with the next turn, or nil when there are none.
    static func dmNote(_ corrections: [StoryCorrection]) -> String? {
        let lines = corrections.compactMap { c -> String? in
            guard let text = cleanCorrection(c.text) else { return nil }
            let who = c.name.isEmpty ? "The player" : c.character.isEmpty ? c.name : "\(c.name) (playing \(c.character))"
            return "- \(who): \u{201C}\(text)\u{201D}"
        }
        guard !lines.isEmpty else { return nil }
        return "[[player correction]] On the Story so far page, which shows the players the story notes without the DM Vault and the lore, a player said this is wrong or missing. Check it against the story bible and this chapter. If they're right, treat it as fact from here on, and fix the bible and lore at your next save. If the story really went otherwise, keep what happened and say so briefly in [brackets] before the scene. Never reveal anything from the DM Vault in answering it, and don't mention this note otherwise:\n"
            + lines.joined(separator: "\n")
    }
}

/// A "That's not right" note from a player, waiting to go to the DM with the next turn.
struct StoryCorrection: Codable, Hashable, Identifiable {
    var id = UUID()
    var player: UUID?
    var name: String = ""                 // who wrote it, at a table (empty in a story with one player)
    var character: String = ""
    var text: String
    var created = Date()
}
