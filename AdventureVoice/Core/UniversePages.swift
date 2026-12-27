import Foundation

/// What a universe's own page says, worked out from the part of its world anyone may see (UniverseLibrary.openPart).
/// Nothing here is stored.
enum UniversePages {
    struct Card: Identifiable, Hashable {
        var id: String
        var name: String
        var line: String? = nil
        /// The picture's name in the art folder.
        var picture: String? = nil
    }

    enum Section: String, CaseIterable, Identifiable {
        case people, places
        var id: String { rawValue }

        var title: String {
            switch self {
            case .people: return "Who lives here"
            case .places: return "Where you can go"
            }
        }

        /// The kinds of entry it lists, in this order.
        var kinds: [[WorldEntry.Kind]] {
            switch self {
            case .people: return [[.people, .creature], [.house, .faction], [.person, .ruler]]
            case .places: return [[.land, .realm], [.settlement, .place]]
            }
        }
    }

    // MARK: Who and where

    /// A section's cards. `looks` and `pictures` are the open part's own, so a card can't show more than a shared file
    /// would; `has` says whether a picture is really there.
    static func cards(_ section: Section, world: World, looks: [VisualEntry], pictures: Set<String>, has: (String) -> Bool) -> [Card] {
        let find = Looks(looks)
        func usable(_ file: String) -> Bool { pictures.contains(file) && has(file) }
        return section.kinds.flatMap { kinds in
            world.entries.filter { $0.status == .active && kinds.contains($0.kind) }.map { e in
                Card(id: e.id, name: e.name, line: firstSentence(e.known), picture: picture(of: e, look: find.look(for: e), usable: usable))
            }
        }
    }

    /// The entry's own picture, else a kept view of the place, else its look's picture.
    static func picture(of e: WorldEntry, look: VisualEntry?, usable: (String) -> Bool) -> String? {
        if let p = e.picture, usable(p) { return p }
        guard let look else { return nil }
        if let view = look.plates?.first(where: { $0.role == .view && $0.draft != true && usable($0.file) }) { return view.file }
        return look.referenceImage.flatMap { usable($0) ? $0 : nil }
    }

    /// NamePages.look(for:in:) for a whole world at once: with thousands of entries, going through every look for each
    /// of them takes seconds.
    private struct Looks {
        var all: [VisualEntry]
        var byKey: [String: Int] = [:]
        var byName: [String: Int] = [:]

        init(_ all: [VisualEntry]) {
            self.all = all
            for (i, e) in all.enumerated() {
                if byKey[e.key] == nil { byKey[e.key] = i }
                let name = WorldRules.fold(e.name)
                if e.kind != SharedDesignRules.kind, byName[name] == nil { byName[name] = i }
            }
        }

        func look(for e: WorldEntry) -> VisualEntry? {
            (byKey[e.id] ?? e.names.compactMap { byName[WorldRules.fold($0)] }.min()).map { all[$0] }
        }
    }

    /// How many of a section's cards show before "Show all".
    static func limit(sideways: Bool) -> Int { sideways ? 12 : 4 }

    // MARK: Universes that come with the app

    /// One to add, or a newer update of one that's here.
    struct Offer: Identifiable, Hashable {
        var id: UUID
        var title: String
        var blurb: String
        /// The update's number, for a universe that's here already.
        var update: Int? = nil
    }

    /// `offered` is what Home has read: not here yet, or newer than here. `here` holds the ids of the files the
    /// universes on this phone came from.
    static func offers(_ offered: [UniverseManifest], here: Set<UUID>) -> [Offer] {
        offered.map { Offer(id: $0.id, title: $0.title, blurb: $0.blurb, update: here.contains($0.id) ? $0.version : nil) }
    }

    // MARK: Hidden

    /// How many entries stay hidden until a story reveals them. An open entry with a secret isn't one of them, and
    /// neither is a design, which nobody meets on its own.
    static func hiddenCount(open: World, sealed: [WorldEntry]) -> Int {
        let shown = Set(open.entries.map(\.id))
        return sealed.filter { $0.kind != .design && !shown.contains($0.id) }.count
    }

    static func hiddenLine(_ count: Int) -> String? {
        switch count {
        case ..<1: return nil
        case 1: return "1 thing stays hidden until a story reveals it."
        default: return "\(count) things stay hidden until a story reveals them."
        }
    }

    // MARK: Words

    /// Where the universe came from. One that never was a file is the player's own. `official`: StoryStore.isOfficial.
    static func from(_ info: LibraryInfo?, official: Bool) -> String {
        guard let info else { return "Yours" }
        if info.own { return info.manifest.basedOn.last.map { "Yours, based on \($0.title)" } ?? "Yours" }
        if official { return "Official" }
        let pen = (info.manifest.penName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return pen.isEmpty || OfficialSeal.isOurName(pen) ? "Shared with you" : "From \(pen)"
    }

    /// The line under the name: "Official · Fan world · 2 stories". `from` is nil until it has been read.
    static func facts(from: String?, fanWorld: Bool, stories: Int) -> String {
        [from, fanWorld ? "Fan world" : nil, stories == 0 ? "No stories yet" : LibraryRules.count(stories: stories)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The paragraph that introduces the universe: its file's description in full, else how its notes open. `notes` is
    /// the part of them the players may read.
    static func about(blurb: String, notes: String) -> String? {
        let blurb = blurb.trimmingCharacters(in: .whitespacesAndNewlines)
        return blurb.isEmpty ? openingParagraph(notes) : blurb
    }

    /// The one line on the universe's card: the first sentence of what introduces it.
    static func line(blurb: String, notes: String) -> String? { about(blurb: blurb, notes: notes).flatMap(firstSentence) }

    /// The first paragraph of running text: headings, lists, tables and quotes are passed over.
    static func openingParagraph(_ notes: String) -> String? {
        var lines: [String] = []
        for raw in notes.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if isRunningText(line) { lines.append(line) } else if !lines.isEmpty { break }
        }
        let text = lines.joined(separator: " ").replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        return text.contains(where: \.isLetter) ? text : nil
    }

    private static func isRunningText(_ line: String) -> Bool {
        guard let first = line.first, !"#|>".contains(first) else { return false }
        if ["- ", "* ", "+ "].contains(where: line.hasPrefix) { return false }
        if line.allSatisfy({ "-*_= ".contains($0) }) { return false }              // a dividing line
        let rest = line.drop(while: \.isNumber)
        return rest.count == line.count || !(rest.hasPrefix(". ") || rest.hasPrefix(") "))
    }

    /// The first sentence, with the full stop of "Dr." or "3.5" not taken for its end.
    static func firstSentence(_ text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard text.contains(where: \.isLetter) else { return nil }
        let end = words.indices.first { i in
            i >= 2 && !isShort(words[i]) && (words[i].last { !"\"')]”’".contains($0) }.map { ".!?…".contains($0) } ?? false)
        }
        return words[...(end ?? words.count - 1)].joined(separator: " ")
    }

    /// "Dr." or an initial.
    private static func isShort(_ word: Substring) -> Bool {
        guard word.last == "." else { return false }
        let letters = word.dropLast().drop { !$0.isLetter }
        return (letters.count == 1 && letters.first!.isUppercase) || ["dr", "mr", "mrs", "ms", "st", "prof"].contains(letters.lowercased())
    }
}
