import Foundation

/// A universe's notes in two layers: the ones that came with its file, and what was written while playing. An update
/// of the file never overwrites the second: the two are put together, section by section, whenever they are read.
///
/// - `own`: the universe's own notes, which every save goes into.
/// - `began`: the file's notes that `own` started as. nil for a universe installed before this was kept: then every
///   section in `own` counts as written while playing.
/// - `ours`: the file's notes this story was started or updated with. nil for a story without any.
enum NotesLayers {
    /// The notes as a story's DM reads them. A section play changed or added is play's, one play took out stays out,
    /// and every other one is the file's.
    static func reading(own: String, began: String?, ours: String?) -> String {
        guard let ours, !NotesSections.isEmpty(ours) else { return own }
        let began = began ?? ""
        if ours == began { return own }
        if own == began || (NotesSections.isEmpty(own) && NotesSections.isEmpty(began)) { return ours }

        let first = pieces(began), played = pieces(own), new = pieces(ours)
        func untouched(_ p: Piece) -> Bool { first.contains { $0.isSame(as: p) } }
        var out: [Piece] = []
        for piece in new {
            if let mine = played.first(where: { $0.id == piece.id }) {
                out.append(untouched(mine) ? piece : mine)
            } else if !first.contains(where: { $0.id == piece.id }) {
                out.append(piece)
            }
        }
        let extra = played.filter { p in !untouched(p) && !new.contains { $0.id == p.id } }
        let vault = played.firstIndex { $0.section.isVault } ?? played.count
        let visible = Set(played[..<vault].map(\.id))
        for piece in extra where visible.contains(piece.id) { place(piece, in: &out) }
        // What stood behind a Vault stays behind the last one, so nothing hidden comes into view.
        out += extra.filter { !visible.contains($0.id) }

        let text = joined(out)
        return isWhole(text, out) && showsNothingHidden(text, from: [own, ours]) ? text : own
    }

    /// The universe's own notes after a save. `saved` is what `reading` gave, with the save's sections in it. Only
    /// those go into `own`, so what came from the file can still be brought up to date later.
    static func saving(_ saved: String, own: String, began: String?, ours: String?) -> String {
        let read = reading(own: own, began: began, ours: ours)
        guard read != own else { return saved }
        let before = pieces(read), after = pieces(saved)
        var out = pieces(own)
        for piece in after where !before.contains(where: { $0.isSame(as: piece) }) {
            if let i = out.firstIndex(where: { $0.id == piece.id }) {
                out[i] = piece
            } else if piece.section.isVault {
                out.append(piece)
            } else {
                place(piece, in: &out)
            }
        }
        // Read back: the next turn must find exactly what was saved. If it wouldn't, everything that was read counts
        // as play's from now on, and nothing is lost.
        let text = joined(out)
        let again = pieces(reading(own: text, began: began, ours: ours))
        let found = again.count == after.count && after.allSatisfy { p in again.contains { $0.isSame(as: p) } }
        return found && isWhole(text, out) ? text : saved
    }

    /// The universe's own notes with one save taken back: `after` is what that save left and `before` what it found.
    /// A section somebody changed since stays as it is now.
    static func takingBack(_ now: String, wrote after: String, over before: String) -> String {
        if now == after { return before }
        let old = pieces(before), written = pieces(after)
        var out = pieces(now)
        for piece in written where !old.contains(where: { $0.isSame(as: piece) }) {
            guard let i = out.firstIndex(where: { $0.isSame(as: piece) }) else { continue }
            if let was = old.first(where: { $0.id == piece.id }) { out[i] = was } else { out.remove(at: i) }
        }
        for was in old where !written.contains(where: { $0.id == was.id }) && !out.contains(where: { $0.id == was.id }) {
            if was.section.isVault { out.append(was) } else { place(was, in: &out) }
        }
        let text = joined(out)
        return isWhole(text, out) && showsNothingHidden(text, from: [now, before]) ? text : now
    }

    // MARK: Pieces

    /// Which section it is, whatever its text: the opening, the title, or a name and which one of that name.
    private struct ID: Hashable {
        var kind: Int
        var name = ""
        var isVault = false
        var number = 1
    }

    private struct Piece {
        var id: ID
        var section: NotesSections.Section
        /// The last of its text, which may end without an empty line.
        var isLast: Bool

        /// The line breaks at the end belong to the layout, not to the section.
        func isSame(as other: Piece) -> Bool {
            id == other.id && text == other.text
        }

        private var text: String { section.raw.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func pieces(_ text: String) -> [Piece] {
        let sections = NotesSections.split(text)
        var count: [ID: Int] = [:]
        return sections.indices.map { i in
            let s = sections[i]
            var id: ID
            switch s.kind {
            case .opening: id = ID(kind: 0)
            case .title: id = ID(kind: 1)
            case .section: id = ID(kind: 2, name: NotesSections.key(s.name), isVault: s.isVault)
            }
            count[id, default: 0] += 1
            id.number = count[id] ?? 1
            return Piece(id: id, section: s, isLast: i == sections.count - 1)
        }
    }

    /// A new section goes in front of the first Vault, as a save puts it; an opening or a title goes first.
    private static func place(_ piece: Piece, in out: inout [Piece]) {
        if piece.section.kind == .section {
            out.insert(piece, at: out.firstIndex { $0.section.isVault } ?? out.count)
        } else {
            out.insert(piece, at: out.firstIndex { $0.id.kind > piece.id.kind } ?? out.count)
        }
    }

    private static func joined(_ pieces: [Piece]) -> String {
        var out = ""
        var needsGap = false
        for piece in pieces {
            if !out.isEmpty {
                if out.last?.isNewline == false { out += "\n" }
                if needsGap, out.dropLast().last?.isNewline != true { out += "\n" }
            }
            out += piece.section.raw
            needsGap = piece.isLast
        }
        return out
    }

    // MARK: Checks

    /// Whether the text falls into exactly these sections again. Notes with "#" headings and notes without can't share
    /// one text, for one.
    private static func isWhole(_ text: String, _ expected: [Piece]) -> Bool {
        let found = pieces(text)
        return found.count == expected.count && zip(found, expected).allSatisfy { $0.isSame(as: $1) }
    }

    /// Whether every line the players may read was one they could read before.
    private static func showsNothingHidden(_ text: String, from sources: [String]) -> Bool {
        func shown(_ text: String) -> [String] {
            NotesSections.lines(NotesSections.withoutVaults(text)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        return Set(shown(text)).subtracting(sources.flatMap(shown)).subtracting([""]).isEmpty
    }
}
