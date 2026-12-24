import Foundation

/// Who and what belongs to whom, for a name's page: the links its reader knows, read from both ends. A group's page
/// says who serves it though the link is kept with each of them. Everything comes from one reader's own list, so a
/// tie never names something that reader can't see or a link they don't know of.
enum NameTies {
    struct Name: Equatable, Hashable, Identifiable {
        let id: String
        let name: String
    }

    /// The names under one label ("Serves", "Members").
    struct Group: Equatable, Identifiable {
        let label: String
        var names: [Name]
        var id: String { label }
    }

    /// One entry as its reader knows it.
    struct Known: Equatable {
        struct Link: Equatable {
            let rel: WorldLink.Relation
            let to: String
        }

        let id: String
        let name: String
        var status: WorldEntry.Status = .active
        var links: [Link] = []
    }

    /// The reader's list on the host's phone.
    static func known(_ seen: [WorldRules.Seen]) -> [Known] {
        seen.map { s in
            Known(id: s.id, name: s.name, status: s.status, links: s.links.map { Known.Link(rel: $0.rel, to: $0.to) })
        }
    }

    /// A joined phone's list, from the cards the host sent it. A link this build has no word for is left out.
    static func known(_ cards: [WorldCard]) -> [Known] {
        cards.map { c in
            Known(id: c.id, name: c.name, status: WorldEntry.Status(rawValue: c.status) ?? .active,
                  links: (c.links ?? []).compactMap { l in WorldLink.Relation(rawValue: l.rel).map { Known.Link(rel: $0, to: l.to) } })
        }
    }

    /// The word for someone who died or something that's gone. Nil for everything else.
    static func word(for status: WorldEntry.Status) -> String? {
        switch status {
        case .dead: return "Dead"
        case .gone: return "Gone"
        case .active, .resolved, .retired: return nil
        }
    }

    /// The same for one entry of a reader's list.
    static func status(of id: String, in list: [Known]) -> String? {
        list.first { $0.id == id }.flatMap { word(for: $0.status) }
    }

    /// An entry's ties: its own first, then what others say of it, then allies and enemies, which hold both ways.
    /// Shared designs aren't ties; they have their own section. Labels with nobody under them are left out.
    static func groups(for id: String, in list: [Known]) -> [Group] {
        let names = Dictionary(list.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        guard let me = list.first(where: { $0.id == id }) else { return [] }
        func group(_ label: String, _ ids: [String]) -> Group? {
            let found = Set(ids).subtracting([id]).compactMap { i in names[i].map { Name(id: i, name: $0) } }
                .sorted { a, b in
                    let order = a.name.localizedStandardCompare(b.name)
                    return order == .orderedSame ? a.id < b.id : order == .orderedAscending
                }
            return found.isEmpty ? nil : Group(label: label, names: found)
        }
        func mine(_ rel: WorldLink.Relation) -> [String] { me.links.filter { $0.rel == rel }.map(\.to) }
        func theirs(_ rel: WorldLink.Relation) -> [String] {
            list.filter { $0.links.contains { $0.rel == rel && $0.to == id } }.map(\.id)
        }
        let ties = WorldLink.Relation.allCases
        let own: [Group] = ties.compactMap { r in label(r).flatMap { group($0, mine(r)) } }
        let others: [Group] = ties.compactMap { r in labelFromTheOtherEnd(r).flatMap { group($0, theirs(r)) } }
        let both: [Group] = ties.compactMap { r in labelBothWays(r).flatMap { group($0, mine(r) + theirs(r)) } }
        return own + others + both
    }

    /// The label on the page of the entry that has the link. Nil for a design, and for what holds both ways.
    private static func label(_ rel: WorldLink.Relation) -> String? {
        switch rel {
        case .swornTo: return "Sworn to"
        case .rules: return "Rules"
        case .holds: return "Holds"
        case .seatOf: return "Seat of"
        case .locatedIn: return "In"
        case .partOf: return "Part of"
        case .memberOf: return "Member of"
        case .serves: return "Serves"
        case .allyOf, .enemyOf, .wears, .flies, .builtInStyle: return nil
        }
    }

    /// The label on the page of the entry the link leads to.
    private static func labelFromTheOtherEnd(_ rel: WorldLink.Relation) -> String? {
        switch rel {
        case .swornTo: return "Sworn to them"
        case .rules: return "Ruled by"
        case .holds: return "Held by"
        case .seatOf: return "Seat"
        case .locatedIn: return "Found here"
        case .partOf: return "Parts"
        case .memberOf: return "Members"
        case .serves: return "Served by"
        case .allyOf, .enemyOf, .wears, .flies, .builtInStyle: return nil
        }
    }

    private static func labelBothWays(_ rel: WorldLink.Relation) -> String? {
        switch rel {
        case .allyOf: return "Allies"
        case .enemyOf: return "Enemies"
        default: return nil
        }
    }
}
