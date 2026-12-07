import Foundation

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
