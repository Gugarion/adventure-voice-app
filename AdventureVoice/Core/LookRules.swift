import Foundation

/// Plain rules for looks that change over a story, and for redrawing pictures after a look or the art style
/// changes. No SwiftUI or image code, so it's under test.
enum LookRules {
    /// The sheet prompt for a look an older story restated in full after a change (a restated layer), drawn
    /// from the anchor's sheet so it's clearly the same one. Never used for a whole new body: that painted a
    /// raven-headed knight (LayerSheetRules).
    static func changedSheetPrompt(look: String, style: String, character: Bool, facts: AdultLooks.Facts? = nil) -> String {
        if character {
            return "\(style). Full-figure reference painting of the same person as in picture 1, now: \(look). Keep their face and identity; change only what the description says. \(CharacterPhotoRules.sheetLayout(look: look, facts: facts))"
        }
        return "\(style). Reference painting of the same one as in picture 1, now: \(look). Keep its design; change only what the description says. \(placeSheetLayout)"
    }

    /// How a place, vehicle or object sheet is laid out. Empty of people: a feasting hall's sheet came out full of
    /// diners, and every scene painted from it brought them along as strangers. Tested in ComfyUI, 2026-12-06.
    static let placeSheetLayout = "A wide establishing view and a closer detail view side by side, consistent design. No people anywhere: it is shown empty."

    /// One picture, for working out what to redraw.
    struct Picture: Equatable {
        var id: UUID
        var chapter: Int
        var shows: Bool                 // it shows the thing that changed (always true for a style change)
        var chosen: Bool                // the one kept for its turn
    }

    /// The pictures to redraw: the kept picture of each turn that shows it, from `chapter` on (nil: all).
    static func redraw(_ pictures: [Picture], from chapter: Int?) -> [UUID] {
        pictures.filter { $0.chosen && $0.shows && $0.chapter >= (chapter ?? .min) }.map(\.id)
    }

    /// Roughly how long redrawing takes, for the host's card: on the PC, or on the iPhone (`minutesOnPhone`).
    static let minutesEach = (low: 4, high: 26)
    static let minutesOnPhone = (low: 1, high: 2)
    static func estimate(_ count: Int, each: (low: Int, high: Int) = minutesEach) -> String {
        guard count > 0 else { return "" }
        let low = count * each.low, high = count * each.high
        func hours(_ m: Int) -> String {
            let x = Double(m) / 60
            return x < 10 ? String(format: "%.1f", x).replacingOccurrences(of: ".0", with: "") : String(Int(x.rounded()))
        }
        if high < 60 { return low == high ? "about \(low) minute\(low == 1 ? "" : "s")" : "about \(low) to \(high) minutes" }
        if low < 60 { return "about \(low) minutes to \(hours(high)) hours" }
        return "about \(hours(low)) to \(hours(high)) hours"
    }
}
