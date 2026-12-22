import Foundation

/// The picture on top of the Play screen (Views/SceneStageView.swift): how tall it is, which part of the story is
/// being read, and which picture belongs to that part. Pure, so every phone at a table works out the same.
enum SceneStageRules {
    // MARK: The parts of a chapter

    /// One row of the story as this phone shows it.
    struct Row: Hashable {
        var id: Int
        var isDM: Bool
        var turn: Int?                  // the DM turn's number, which its pictures are saved under
        var hasWords = true             // false for a turn with nothing this phone may read
    }

    /// One DM turn with the moves that led to it.
    struct Section: Hashable, Identifiable {
        var id: Int                     // the DM turn's row
        var turn: Int?
        var rows: [Int]
    }

    /// The rows of a joined phone. It isn't sent turn numbers: its pictures come by entry, so the entry stands in.
    static func rows(_ entries: [TableEntry]) -> [Row] {
        entries.map { Row(id: $0.id, isDM: $0.dm, turn: $0.dm ? $0.id : nil, hasWords: hasWords($0.text)) }
    }

    static func hasWords(_ text: String) -> Bool { text.contains { !$0.isWhitespace } }

    /// The chapter's sections in order. A turn without words this phone may read has none, so its picture can't be
    /// chosen; moves still waiting for the DM belong to the last section.
    static func sections(_ rows: [Row]) -> [Section] {
        var out: [Section] = []
        var moves: [Int] = []
        for row in rows {
            guard row.isDM else { moves.append(row.id); continue }
            if row.hasWords { out.append(Section(id: row.id, turn: row.turn, rows: moves + [row.id])) }
            moves = []
        }
        if !moves.isEmpty, !out.isEmpty { out[out.count - 1].rows += moves }
        return out
    }

    // MARK: Which part is being read

    /// Where a row's top is, seen from the reading line.
    enum Side: Hashable { case below, near, passed }

    /// How far down the text area the reading line lies, and how close to it a row's top counts as on it.
    static let readingLine = 0.4
    static let nearBand = 12.0

    static func side(rowTop: Double, line: Double) -> Side {
        if abs(rowTop - line) <= nearBand { return .near }
        return rowTop < line ? .passed : .below
    }

    /// A row's new report. One on the line keeps what it said before, so an edge resting there can't flicker.
    static func report(_ side: Side, row: Int, in reports: [Int: Side]) -> [Int: Side] {
        var out = reports
        if side == .near { out[row] = reports[row] ?? .below } else { out[row] = side }
        return out
    }

    /// Whether the story is scrolled to its top or its bottom, give or take the space around it. A story that fits
    /// on the screen is at both.
    struct Ends: Hashable { var top: Bool, bottom: Bool }
    static let endBand = 24.0

    static func ends(storyTop: Double, storyBottom: Double, top: Double, bottom: Double) -> Ends {
        Ends(top: storyTop >= top - endBand, bottom: storyBottom <= bottom + endBand)
    }

    /// Whether the reader is still at the story's end. Only moving the story leaves it: a new turn makes the story
    /// longer and the keyboard makes the page shorter, and both leave its top where it was. `rest` is where the top
    /// was when the end was last in view.
    static func staysAtBottom(was: Bool, reached: Bool, storyTop: Double, rest: Double?) -> Bool {
        if reached { return true }
        guard was, let rest else { return false }
        return abs(storyTop - rest) <= 1
    }

    /// The section being read, from where its rows are (`reports`). The ends of the story count as their own section
    /// however short it is: a short last turn never reaches the line, and a short first one leaves the second past it.
    static func current(_ sections: [Section], reports: [Int: Side], atTop: Bool, atBottom: Bool) -> Section? {
        guard let first = sections.first, let last = sections.last else { return nil }
        let reported = sections.contains { $0.rows.contains { reports[$0] != nil } }
        if atBottom || !reported { return last }
        if atTop { return first }
        return sections.last { $0.rows.contains { reports[$0] == .passed } } ?? first
    }

    // MARK: Which picture shows

    /// The turn whose picture stands for a section: its own, else the nearest earlier one in the chapter.
    /// `pictured` says whether a turn has a picture in use whose file exists. Nil means the title card.
    static func pictureTurn(for section: Section?, in sections: [Section], pictured: (Int) -> Bool) -> Int? {
        guard let section, let at = sections.firstIndex(where: { $0.id == section.id }) else { return nil }
        return sections[...at].reversed().lazy.compactMap(\.turn).first(where: pictured)
    }

    /// What VoiceOver says for a turn's picture: the first sentence of its public text, without the text's marks.
    static func caption(_ text: String) -> String {
        let plain = text.filter { !"*_#".contains($0) }
        let line = plain.split(whereSeparator: \.isNewline).first { $0.contains(where: \.isLetter) } ?? ""
        return SceneShotRules.sentences(String(line)).first ?? ""
    }

    /// How long a choice holds before the stage changes, so a fling doesn't flash through pictures.
    static let settle = 0.2
    static let crossFade = 0.7

    // MARK: Its size

    enum Mode: Hashable { case full, compact, none }

    /// The stage with nobody typing. This also sets where the text starts, so opening the keyboard moves no line.
    /// - wanted: the chapter has a picture, or pictures are on. Decided when the screen opens, a chapter begins or
    ///   the player asks for a picture, never because one arrived or failed.
    static func restingMode(wanted: Bool, small: Bool, accessibilityText: Bool, gathering: Bool) -> Mode {
        guard wanted else { return .none }
        return small || accessibilityText || gathering ? .compact : .full
    }

    static func mode(resting: Mode, typing: Bool) -> Mode { resting == .full && typing ? .compact : resting }

    static let compactHeight = 56.0

    /// The stage's height from the top of the screen, in points. `bars` is the status and navigation bars.
    static func height(_ mode: Mode, width: Double, screen: Double, bars: Double) -> Double {
        switch mode {
        case .none: return 0
        case .compact: return bars + compactHeight
        case .full: return max(bars + compactHeight, min(0.78 * width, 0.36 * screen))
        }
    }

    // MARK: Its lower edge

    /// How the picture meets the page. Themes change this and nothing about the size.
    enum Edge: Hashable { case longFade, framedFade, roundedFade, hardLine }

    static func edge(_ type: ThemeType) -> Edge {
        switch type {
        case .standard: return .longFade
        case .storybook: return .framedFade
        case .rounded: return .roundedFade
        case .terminal: return .hardLine
        }
    }
}
