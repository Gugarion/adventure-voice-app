import Foundation

/// The host's choice after a people's shared look changed: paint its members' sheets again, or leave them.
struct RepaintOffer: Identifiable, Equatable {
    let id = UUID()
    var key: String                     // the people
    var title: String                   // "Orcs now differ in skin."
    var members: Int                    // painted sheets, each painted anew as a draft to compare
    var lineup: Bool                    // the people's line-up is painted again too
    var only: [String]? = nil           // just these members' sheets; nil: everyone's
    var before: [String]? = nil         // the shared words and painted sheets before the change (`GameSession.painted`)
    var count: Int { members + (lineup ? 1 : 0) }

    /// What the card asks, without the time.
    var question: String { Self.question(sheets: members, lineups: lineup ? 1 : 0) }

    static func question(sheets: Int, lineups: Int) -> String {
        let parts = [sheets == 0 ? nil : "\(sheets) reference sheet\(sheets == 1 ? "" : "s")",
                     lineups == 0 ? nil : lineups == 1 ? "the line-up" : "\(lineups) line-ups"]
        return "Paint \(parts.compactMap { $0 }.joined(separator: " and ")) again?"
    }
}

/// The host's choice after a look or the art style changed: redraw the pictures that show it, all of them or
/// from a chapter on, or leave them. Only the host's phone has a GameSession, so it's host-only; a player's
/// change (a photo from their phone) brings the card up there.
struct RedrawOffer: Identifiable, Equatable {
    let id = UUID()
    var key: String?                    // the visual guide entry; nil for the art style
    var title: String                   // "Mira's new look", "The new art style"
    var all: Int                        // kept pictures that show it
    var from: Int                       // the chapter for "from chapter N on"
    var fromCount: Int                  // kept pictures from that chapter on
}
