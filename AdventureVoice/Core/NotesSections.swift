import Foundation

/// The DM's notes (a story's or a universe's bible: one markdown file) as sections, so a save replaces only the
/// sections it names and every other one stays the same, byte for byte.
///
/// Splitting never loses anything: the pieces always rejoin to the same text, whatever its layout (`#` headings,
/// numbered or bold ones, none at all, Windows line endings). The players' view of the notes (StoryText.playerView)
/// is built on the same split, so saving and hiding can't disagree about where the Vault begins and ends.
enum NotesSections {
    // MARK: Headings

    /// The names of the notes' own sections (framework.md), so a numbered or bold line with one of them is read as a
    /// heading even without "#". A numbered line with any other text is an ordinary line.
    static let knownNames = ["premise", "premise and tone", "player character", "player characters", "cast",
                             "world", "world rules", "current state", "open threads", "chapter log", "session zero",
                             "session zero settings", "party", "characters", "places", "factions", "timeline",
                             "rules of the table", "overview and tone", "art style", "history and timeline",
                             "recurring characters"]
    private static let vaultNames = ["dm vault", "dm's vault", "universe vault"]
    /// Longest first, so "Premise and tone" isn't read as "Premise".
    private static let namesToFind = (vaultNames + ["vault"] + knownNames).sorted { $0.count > $1.count }

    struct Heading: Equatable {
        var level: Int
        var name: String
        var isVault: Bool
        var marked: Bool              // written with "#"
        var numbered = false          // no "#", but a number: "8. DM Vault"
        var inlineHead: String? = nil // "5. Current state:" when the section's text starts on the same line
    }

    /// A name for comparing: no "#", bold marks, numbering, closing colon or capitals. `bracket: false` also drops a
    /// closing bracket, so "DM Vault" finds "8. DM Vault (spoilers)".
    static func key(_ s: String, bracket: Bool = true) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#*_ "))
        if let m = t.prefixMatch(of: #/\d+[.)]\s*/#) { t = String(t[m.range.upperBound...]) }
        let ends = CharacterSet(charactersIn: "*_: ")
        t = t.trimmingCharacters(in: ends).lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if !bracket, let m = t.firstMatch(of: #/\s*\([^)]*\)$/#) { t = String(t[..<m.range.lowerBound]).trimmingCharacters(in: ends) }
        return t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The line as a heading, or nil for an ordinary line.
    static func heading(_ line: String) -> Heading? {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let hashes = t.prefix { $0 == "#" }.count
        guard hashes > 0 else { return unmarkedHeading(line) }
        let rest = String(t.dropFirst(hashes))
        let vault = rest.lowercased().contains("vault")
        guard !rest.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        // "#3 twist" is a number, not a heading.
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        if !vault, !digits.isEmpty {
            let next = rest.dropFirst(digits.count).first
            if next != "." && next != ")" { return nil }
        }
        return Heading(level: hashes, name: bare(rest), isVault: vault, marked: true)
    }

    /// A heading without "#": a known name that is numbered, bold, or a label ending in a colon; or the Vault alone.
    private static func unmarkedHeading(_ line: String) -> Heading? {
        var rest = line[...]
        func skipSpace() { rest = rest.drop(while: \.isWhitespace) }
        func takeBold() -> Bool {
            guard rest.hasPrefix("**") || rest.hasPrefix("__") else { return false }
            rest = rest.dropFirst(2)
            return true
        }
        skipSpace()
        var bold = takeBold()
        skipSpace()
        var numbered = false
        if let m = rest.prefixMatch(of: #/\d+[.)]\s+/#) {
            numbered = true
            rest = rest[m.range.upperBound...]
        }
        if takeBold() { bold = true }
        skipSpace()
        guard let found = namesToFind.first(where: {
            rest.prefix($0.count).lowercased().replacingOccurrences(of: "\u{2019}", with: "'") == $0
        }) else { return nil }
        var name = String(rest.prefix(found.count))
        rest = rest.dropFirst(found.count)
        skipSpace()
        if let m = rest.prefixMatch(of: #/\([^)]*\)/#) {
            name += " " + String(rest[m.range])
            rest = rest[m.range.upperBound...]
        }
        skipSpace()
        _ = takeBold()
        skipSpace()
        let colon = rest.first == ":"
        if colon { rest = rest.dropFirst() }
        let afterColon = rest.startIndex
        skipSpace()
        let textStart = takeBold() ? rest.startIndex : afterColon
        skipSpace()

        let alwaysVault = vaultNames.contains(found)
        let vault = alwaysVault || found == "vault"
        if rest.isEmpty {
            guard numbered || bold || colon || vault else { return nil }
            return Heading(level: 2, name: name, isVault: vault, marked: false, numbered: numbered)
        }
        guard colon, alwaysVault || ((numbered || bold) && !vault) else { return nil }
        return Heading(level: 2, name: name, isVault: vault, marked: false, numbered: numbered, inlineHead: String(line[..<textStart]))
    }

    /// A numbered line that mentions a vault. The players' view hides everything after one, so it can't be saved in a
    /// section the players may see.
    private static func startsHiding(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.prefixMatch(of: #/\d+[.)]\s/#) != nil && t.lowercased().contains("vault")
    }

    private static func bare(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = t.prefixMatch(of: #/\d+[.)]\s*/#) { t = String(t[m.range.upperBound...]) }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: "*_ :"))
    }

    // MARK: Splitting

    struct Section: Equatable {
        enum Kind { case opening, title, section }
        var kind: Kind
        var heading: Heading?
        var head = ""      // the heading line as it was written
        var body = ""

        var isVault: Bool { heading?.isVault == true }
        var raw: String { head + body }
        var name: String { heading.map { bare($0.name) } ?? "Opening notes" }
    }

    /// The lines, each with its line break. Cut at the byte, because Swift reads "\r\n" as one character that isn't "\n".
    static func lines(_ text: String) -> [String] {
        var out: [String] = []
        var start = text.utf8.startIndex
        var i = start
        while i < text.utf8.endIndex {
            let next = text.utf8.index(after: i)
            if text.utf8[i] == 0x0A {
                out.append(String(text[start..<next]))
                start = next
            }
            i = next
        }
        if start < text.utf8.endIndex { out.append(String(text[start...])) }
        return out
    }

    /// The notes in pieces that rejoin to exactly the same text.
    static func split(_ text: String) -> [Section] { layout(text).sections }

    /// Headings without "#" count only when no "#" heading opens a section outside the Vault (a title aside), so
    /// "Party:" inside a "## Current state" stays plain text.
    /// `plain`: new sections are written without "#" too, as the notes' own are.
    private static func layout(_ text: String) -> (sections: [Section], unmarked: Bool, plain: Bool) {
        let marked = split(text, unmarked: false)
        if marked.contains(where: { $0.kind == .section && $0.heading?.marked == true && !$0.isVault }) { return (marked, false, false) }
        let all = split(text, unmarked: true)
        // Only a title and a Vault: nothing is written without "#", so new sections can have one.
        let written = all.compactMap(\.heading?.marked)
        return (all, true, written.isEmpty || written.contains(false))
    }

    private static func split(_ text: String, unmarked: Bool) -> [Section] {
        let all = lines(text)
        let headings = all.map(heading)
        // The title: the only level-1 heading, before every other "#" or Vault heading.
        let visible = headings.indices.filter { headings[$0]?.marked == true && headings[$0]?.isVault == false }
        let lead = headings.firstIndex { $0 != nil && ($0!.marked || $0!.isVault) }
        var title: Int?
        if let lead, visible.first == lead, headings[lead]?.level == 1, visible.filter({ headings[$0]?.level == 1 }).count == 1 { title = lead }

        var out: [Section] = []
        for (i, line) in all.enumerated() {
            if let h = headings[i] {
                let current = out.last
                let opens: Bool
                if h.isVault {
                    // Inside a Vault, only a "#" heading at its level or higher starts another one.
                    opens = current?.isVault != true || (h.marked && h.level <= (current?.heading?.level ?? 0))
                } else if h.marked {
                    opens = current?.kind != .section || h.level <= (current?.heading?.level ?? 0)
                } else {
                    opens = unmarked
                }
                if opens {
                    let head = h.inlineHead ?? line
                    out.append(Section(kind: i == title ? .title : .section, heading: h, head: head, body: String(line.dropFirst(head.count))))
                    continue
                }
            }
            if out.isEmpty { out.append(Section(kind: .opening)) }
            out[out.count - 1].body += line
        }
        return out
    }

    /// What each section is called in a save: its heading, with a number when two share one ("Cast (2)").
    static func names(_ sections: [Section]) -> [String] {
        let keys = sections.map { key($0.name) }
        return sections.indices.map { i in
            guard keys.filter({ $0 == keys[i] }).count > 1 else { return sections[i].name }
            return "\(sections[i].name) (\(keys[...i].filter { $0 == keys[i] }.count))"
        }
    }

    // MARK: What players may see

    /// The notes without their Vaults. A Vault hides what follows it until a "#" heading at its level or higher; after a
    /// numbered one, or a numbered line that mentions a vault, everything is hidden.
    static func withoutVaults(_ text: String) -> String {
        var out = "", cut = false
        var hiddenBelow: Int?
        sections: for s in split(text) {
            if s.isVault, let h = s.heading {
                cut = true
                if h.numbered || (!h.marked && lines(s.raw).contains(where: startsHiding)) { break }
                if hiddenBelow == nil || (h.marked && h.level <= hiddenBelow!) { hiddenBelow = h.level }
                continue
            }
            if let below = hiddenBelow {
                guard let h = s.heading, h.marked, h.level <= below else { continue }
                hiddenBelow = nil
            }
            cut = false
            for line in lines(s.raw) {
                if startsHiding(line) {
                    cut = true
                    break sections
                }
                out += line
            }
        }
        if cut, out.last?.isNewline == true { out.removeLast() }
        return out
    }

    // MARK: Saving

    struct Edit: Equatable {
        var name: String
        var text: String
        var isNew = false
        var shorter = false
    }

    struct Saved: Equatable {
        var text: String        // the whole notes, ready to write
        var report: String      // what the DM is told
    }

    struct Refusal: Error, Equatable {
        var problems: [String]
        var text: String { problems.joined(separator: " ") + " Nothing was saved." }
    }

    static let missingList = Refusal(problems: ["sections is missing. Send sections as a list of {name, text}: only the sections that changed, each one whole."])
    static let nothingSent = Refusal(problems: ["sections is empty, so there is nothing to save. Send the sections that changed."])
    static let firstSave = Refusal(problems: ["This story has no bible yet, so its first save holds every section, including the DM Vault."])

    static func isEmpty(_ notes: String) -> Bool { notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// A tool call's `sections` put into the notes. All or nothing: one bad section refuses the call, and the refusal
    /// lists every problem at once. `firstNeedsVault`: a story's first save must hold its DM Vault.
    static func save(_ list: [JSON], into notes: String, firstNeedsVault: Bool) -> Result<Saved, Refusal> {
        var edits: [Edit] = [], problems: [String] = []
        for (i, e) in list.enumerated() {
            guard let name = e["name"]?.stringValue, !key(name).isEmpty, let text = e["text"]?.stringValue, !isEmpty(text) else {
                problems.append("Section \(i + 1) needs both a name and a text. To retire a section, write one line saying so.")
                continue
            }
            edits.append(Edit(name: name, text: text, isNew: e["new"]?.boolValue == true, shorter: e["shorter"]?.boolValue == true))
        }
        guard problems.isEmpty else { return .failure(Refusal(problems: problems)) }
        return save(edits, into: notes, firstNeedsVault: firstNeedsVault)
    }

    /// Fewer characters than this can shrink freely.
    static let shrinkFloor = 400

    static func save(_ edits: [Edit], into notes: String, firstNeedsVault: Bool) -> Result<Saved, Refusal> {
        let first = isEmpty(notes)
        if first, firstNeedsVault, !edits.contains(where: { isVaultName($0.name) }) { return .failure(firstSave) }
        var sections: [Section] = [], unmarked = false, plain = false
        if !first { (sections, unmarked, plain) = layout(notes) }
        let called = names(sections)

        struct Added { var vault: Bool; var line: String; var text: String; var name: String }
        var replaced: [Int: String] = [:]
        var added: [Added] = []
        var used = Set<String>()
        var problems: [String] = [], saidSaved: [String] = []

        for e in edits {
            let shown = bare(e.name.replacingOccurrences(of: "#", with: ""))
            let index: Int?
            switch find(e.name, sections: sections, called: called, exact: e.isNew && !isVaultName(e.name)) {
            case .one(let i): index = i
            case .none: index = nil
            case .several(let fits):
                problems.append("\(fits.count == 2 ? "Two" : "\(fits.count)") sections are called \"\(shown)\". Use \(fits.map { "\"\($0)\"" }.joined(separator: " or ")).")
                continue
            }
            if index == nil, !e.isNew, !first {
                problems.append("There is no section \"\(shown)\". The sections are: \(called.joined(separator: ", ")). Use one of these names, or add new: true to make it a new section.")
                continue
            }
            if let index, e.isNew {
                problems.append("\"\(called[index])\" already exists. Leave out new to replace its text.")
                continue
            }
            guard used.insert(index.map { "#\($0)" } ?? key(e.name)).inserted else {
                problems.append("\"\(shown)\" is in this call twice. Send it once, whole.")
                continue
            }
            let old = index.map { sections[$0] }
            let vault = old?.isVault ?? isVaultName(e.name)
            if old == nil, plain, !vault, !knownNames.contains(key(e.name)) {
                problems.append("These notes can only take these new sections: \(knownNames.joined(separator: ", ")). Put it in the section that fits best.")
                continue
            }
            let level = old?.heading?.level ?? newLevel(sections, vault: vault)
            // A section without a "#" heading of its own can't hold "#" headings: they would start a new section.
            let flat = old.map { $0.kind != .section || (unmarked && $0.heading?.marked != true) } ?? (plain && !vault)
            let others = Set(sections.indices.filter { $0 != index }.map { key(sections[$0].name, bracket: false) }
                             + edits.filter { $0 != e }.map { key($0.name, bracket: false) })
            let text: String
            switch prepare(e.text, name: old?.name ?? e.name, shown: shown, vault: vault, level: level, flat: flat, unmarked: unmarked && (old != nil || plain || vault), others: others) {
            case .success(let t): text = t
            case .failure(let r):
                problems += r.problems
                continue
            }
            let was = old?.body.trimmingCharacters(in: .whitespacesAndNewlines).count ?? 0
            if was > shrinkFloor, text.count * 5 < was * 2, !e.shorter {
                problems.append("The new text for \"\(shown)\" is much shorter than the saved one (\(text.count) against \(was) characters). Send the whole section with every fact that still holds, or add shorter: true if you mean to drop the rest.")
                continue
            }
            if unmarked, let old, !e.shorter {
                let gone = lostLabels(old, new: text)
                if !gone.isEmpty {
                    problems.append("The saved text of \"\(shown)\" also holds \(gone.map { "\"\($0)\"" }.joined(separator: ", ")), which the new text leaves out. Send the section with that part in it, or add shorter: true if you mean to drop it.")
                    continue
                }
            }
            if let index, let old {
                replaced[index] = rebuilt(old, text: text, isLast: index == sections.count - 1)
                saidSaved.append("\(called[index]) (\(text.count) characters, was \(was))")
            } else {
                let line = plain && !vault ? "**\(shown)**" : String(repeating: "#", count: level) + " " + shown
                added.append(Added(vault: vault, line: line, text: text, name: shown))
                saidSaved.append("\(shown) (\(text.count) characters, new)")
            }
        }
        guard problems.isEmpty else { return .failure(Refusal(problems: problems)) }

        // Put it together: new sections go in front of the first Vault, a new Vault goes last.
        let vaultAt = sections.firstIndex(where: \.isVault) ?? sections.count
        let parts = sections.indices.map { replaced[$0] ?? sections[$0].raw }
        var out = parts[..<vaultAt].joined()
        func append(_ new: [Added]) {
            for a in new {
                if out.last?.isNewline == false { out += "\n" }
                if !out.isEmpty, out.dropLast().last?.isNewline != true { out += "\n" }
                out += a.line + "\n" + a.text + "\n"
            }
        }
        let visible = added.filter { !$0.vault }, vaults = added.filter(\.vault)
        append(visible)
        if vaultAt < parts.count {
            if !visible.isEmpty { out += "\n" }
            out += parts[vaultAt...].joined()
        }
        append(vaults)

        // Read back what is about to be written. A section that isn't in the call must be the same, byte for byte.
        struct Expected { var name: String; var old: Int? }
        var expected: [Expected] = []
        for i in 0..<vaultAt { expected.append(Expected(name: sections[i].name, old: i)) }
        for a in visible { expected.append(Expected(name: a.name, old: nil)) }
        for i in vaultAt..<sections.count { expected.append(Expected(name: sections[i].name, old: i)) }
        for a in vaults { expected.append(Expected(name: a.name, old: nil)) }
        let after = split(out)
        let safe = after.count == expected.count && zip(after, expected).allSatisfy { now, want in
            guard key(now.name) == key(want.name) else { return false }
            guard let i = want.old else { return true }
            guard now.isVault == sections[i].isVault else { return false }
            if replaced[i] != nil { return true }
            let before = Array(sections[i].raw.utf8), raw = Array(now.raw.utf8)
            return raw.starts(with: before) && raw.dropFirst(before.count).allSatisfy { $0 == 0x0A }
        }
        guard safe else {
            return .failure(Refusal(problems: ["The app couldn't place this without touching other sections. Send it again with ### headings and - lists only, and no bold or numbered lines that carry a section's name."]))
        }
        let unchanged = sections.indices.filter { replaced[$0] == nil }.map { called[$0] }
        return .success(Saved(text: out, report: "Saved: " + saidSaved.joined(separator: ", ") + "."
                              + (unchanged.isEmpty ? "" : " Unchanged: " + unchanged.joined(separator: ", ") + ".")))
    }

    private static func isVaultName(_ name: String) -> Bool { name.lowercased().contains("vault") }

    private enum Found { case one(Int), none, several([String]) }

    /// The section a name means: the full name first, then a heading that only adds a closing bracket ("DM Vault" finds
    /// "DM Vault (spoilers)"). A bracket in the name itself must fit: "Cast (villains)" never means "Cast (allies)".
    /// Only a Vault without a bracket is found by a name with one, so a second Vault isn't made by mistake.
    private static func find(_ name: String, sections: [Section], called: [String], exact: Bool) -> Found {
        let wanted = key(name)
        var ways = [called.map { key($0) }, sections.map { key($0.name) }]
        if !exact { ways.append(sections.map { key($0.name, bracket: false) }) }
        for keys in ways {
            let hits = keys.indices.filter { keys[$0] == wanted }
            if hits.count == 1 { return .one(hits[0]) }
            if hits.count > 1 { return .several(hits.map { called[$0] }) }
        }
        let loose = key(name, bracket: false)
        let vaults = sections.indices.filter { sections[$0].isVault && key(sections[$0].name) == loose }
        if vaults.count == 1 { return .one(vaults[0]) }
        return vaults.isEmpty ? .none : .several(vaults.map { called[$0] })
    }

    /// Labels in a section's old text that the new text leaves out. In notes without "#", what follows one may be a
    /// section of its own to the DM. A label is a bold line, or its bold start up to a colon; a line that ends in a
    /// colon; or a numbered line whose number follows the section's own ("7." in section 6, not its list) or follows
    /// such a line. A list can reach that number too, so every number that fits stays open.
    private static func lostLabels(_ old: Section, new: String) -> [String] {
        func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        func isItem(_ t: String) -> Bool { t.hasPrefix("- ") || t.hasPrefix("* ") }
        func number(_ s: String) -> Int? { s.firstMatch(of: #/^[\s*_#]*(\d+)[.)]\s/#).flatMap { Int($0.1) } }
        func start(_ t: String) -> String { t.firstIndex(of: ":").map { String(t[...$0]) } ?? t }

        var kept = Set<String>()
        for line in lines(new) {
            let t = trimmed(line)
            let words = isItem(t) ? String(t.dropFirst(2)) : t
            kept.insert(key(words))
            kept.insert(key(start(words)))
        }
        var next = Set(number(old.head).map { [$0 + 1] } ?? [])
        var gone: [String] = []
        for line in lines(old.body) {
            let t = trimmed(line)
            var found: String?
            if isItem(t) {
                found = nil
            } else if let n = number(t), next.contains(n) {
                next.insert(n + 1)
                found = start(t)
            } else if t.hasPrefix("**") || t.hasPrefix("__") {
                let s = start(t)
                let inner = s.trimmingCharacters(in: CharacterSet(charactersIn: "*_: "))
                if s.hasSuffix(":") || s.hasSuffix("**") || s.hasSuffix("__"), !inner.contains("**"), !inner.contains("__") { found = s }
            } else if t.hasSuffix(":") {
                found = t
            }
            guard let found, found.count <= 60, !key(found).isEmpty, !kept.contains(key(found)) else { continue }
            gone.append(bare(found))
        }
        return gone
    }

    /// The level a new section gets: the one the notes' sections use.
    private static func newLevel(_ sections: [Section], vault: Bool) -> Int {
        sections.filter { $0.kind == .section && (vault || ($0.heading?.marked == true && !$0.isVault)) }.compactMap { $0.heading?.level }.min() ?? 2
    }

    /// The sent text, made safe to stand inside its section: its own heading taken off, other headings pushed deeper.
    private static func prepare(_ sent: String, name: String, shown: String, vault: Bool, level: Int, flat: Bool, unmarked: Bool,
                                others: Set<String>) -> Result<String, Refusal> {
        var lines = sent.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        if let h = heading(lines[0]), [key(h.name), key(h.name, bracket: false)].contains(key(name)) || key(h.name) == key(name, bracket: false) {
            let sameLine = h.inlineHead.map { String(lines[0].dropFirst($0.count)).trimmingCharacters(in: .whitespaces) }
            lines.removeFirst()
            if let sameLine { lines.insert(sameLine, at: 0) }
        }
        guard !isEmpty(lines.joined()) else {
            return .failure(Refusal(problems: ["\"\(shown)\" needs a text under its heading. To retire a section, write one line saying so."]))
        }
        func holds(_ line: String) -> String {
            "The text for \"\(shown)\" has the heading \"\(line.trimmingCharacters(in: .whitespaces))\", which is a section of its own. Send that part under its own name."
        }
        var problems: [String] = []
        for line in lines {
            let h = heading(line)
            if !vault, h?.isVault == true || startsHiding(line) {
                problems.append("The text for \"\(shown)\" has the line \"\(line.trimmingCharacters(in: .whitespaces))\", which the app reads as the start of the Vault. Secrets go in the DM Vault section; if the line isn't about that, write it as a - list item.")
            } else if let h, h.marked, flat || h.level <= level, others.contains(key(h.name, bracket: false)) {
                problems.append(holds(line))
            } else if unmarked, let h, !h.marked, !h.isVault {
                problems.append(holds(line))
            }
        }
        guard problems.isEmpty else { return .failure(Refusal(problems: problems)) }

        let top = lines.compactMap { heading($0) }.filter(\.marked).map(\.level).min() ?? level + 1
        let deeper = String(repeating: "#", count: max(0, level + 1 - top))
        var out: [String] = []
        for line in lines {
            guard let h = heading(line), h.marked else {
                out.append(line)
                continue
            }
            let t = line.trimmingCharacters(in: .whitespaces)
            let new = flat ? "**" + t.trimmingCharacters(in: CharacterSet(charactersIn: "#* ")) + "**" : deeper + t
            // As a bold line, a heading with a section's name would start that section.
            if unmarked, let again = heading(new), !again.marked, !again.isVault {
                return .failure(Refusal(problems: [holds(line)]))
            }
            out.append(new)
        }
        return .success(out.joined(separator: "\n").trimmingCharacters(in: .newlines))
    }

    /// A section with a new text, keeping its heading line and the blank lines that end it.
    private static func rebuilt(_ old: Section, text: String, isLast: Bool) -> String {
        let end = old.body.lastIndex { !$0.isWhitespace }.map { old.body.index(after: $0) } ?? old.body.startIndex
        var tail = old.body[end...].drop { !$0.isNewline }
        if tail.isEmpty, !isLast { tail = "\n" }
        var lead = ""
        if let last = old.head.last, !last.isNewline { lead = old.heading?.inlineHead != nil && !text.contains("\n") ? " " : "\n" }
        return old.head + lead + text + tail
    }
}
