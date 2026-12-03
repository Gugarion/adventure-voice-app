import Foundation

/// What a status line above the text box is about, most urgent first. The strip shows one line at a time.
enum StatusRank: Int, Comparable, CaseIterable {
    case error, needsYou, privateMessage, connection, notice, round, download, narration, painting

    static func < (a: StatusRank, b: StatusRank) -> Bool { a.rawValue < b.rawValue }
}

/// The status strip's plain rules, kept here so they're under test.
enum StatusStripRules {
    /// Most urgent first; lines of the same kind keep their order.
    static func ordered<T>(_ items: [T], rank: (T) -> StatusRank) -> [T] {
        items.enumerated()
            .sorted { a, b in
                let ra = rank(a.element), rb = rank(b.element)
                return ra == rb ? a.offset < b.offset : ra < rb
            }
            .map(\.element)
    }

    /// How many lines show: one, or all of them once opened.
    static func shown(_ count: Int, expanded: Bool) -> Int { expanded ? count : min(count, 1) }

    /// "2 more" under the first line, or nil when nothing is hidden.
    static func moreLabel(total: Int, expanded: Bool) -> String? {
        guard total > 1 else { return nil }
        return expanded ? "Show less" : "\(total - 1) more"
    }
}
