import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The ties on a name's page, from a list that holds only what the reader knows. Names are made up.
final class NameTiesTests: XCTestCase {
    private func link(_ rel: WorldLink.Relation, _ to: String) -> WorldLink { WorldLink(rel: rel, to: to) }

    /// What a reader knows, as their list gives it.
    private var list: [NameTies.Known] {
        func seen(_ id: String, _ kind: WorldEntry.Kind, _ name: String, _ status: WorldEntry.Status, _ links: [WorldLink]) -> WorldRules.Seen {
            WorldRules.Seen(id: id, kind: kind, name: name, text: "", secret: nil, claim: false, status: status, links: links)
        }
        return NameTies.known([
            seen("kit", .person, "Kit", .active, [link(.swornTo, "lantern"), link(.allyOf, "bram"), link(.locatedIn, "unmet")]),
            seen("bram", .person, "Bram", .dead, [link(.swornTo, "lantern"), link(.allyOf, "kit"), link(.wears, "livery")]),
            seen("lantern", .house, "House Lantern", .active, [link(.rules, "ford")]),
            seen("ford", .place, "The Ford", .gone, []),
        ])
    }

    private func lines(_ id: String) -> [String] {
        NameTies.groups(for: id, in: list).map { "\($0.label): \($0.names.map(\.name).joined(separator: ", "))" }
    }

    func testBothEndsOfATie() {
        XCTAssertEqual(lines("kit"), ["Sworn to: House Lantern", "Allies: Bram"],
                       "a name not met isn't there; an ally both of them name is there once")
        XCTAssertEqual(lines("bram"), ["Sworn to: House Lantern", "Allies: Kit"], "a design isn't a tie")
        XCTAssertEqual(lines("lantern"), ["Rules: The Ford", "Sworn to them: Bram, Kit"])
        XCTAssertEqual(lines("ford"), ["Ruled by: House Lantern"])
        XCTAssertEqual(lines("unmet"), [])
    }

    func testDeadAndGone() {
        XCTAssertEqual(["kit", "bram", "ford", "unmet"].map { NameTies.status(of: $0, in: list) }, [nil, "Dead", "Gone", nil])
    }

    /// Every kind of tie has a word at each end, or is a shared design, which has its own section.
    func testEveryKindOfTieShows() {
        for rel in WorldLink.Relation.allCases {
            let two = NameTies.known([
                WorldRules.Seen(id: "a", kind: .person, name: "A", text: "", secret: nil, claim: false, status: .active, links: [link(rel, "b")]),
                WorldRules.Seen(id: "b", kind: .person, name: "B", text: "", secret: nil, claim: false, status: .active, links: []),
            ])
            XCTAssertEqual(NameTies.groups(for: "a", in: two).count, rel.isDesign ? 0 : 1, rel.rawValue)
            XCTAssertEqual(NameTies.groups(for: "b", in: two).count, rel.isDesign ? 0 : 1, rel.rawValue)
        }
    }
}
