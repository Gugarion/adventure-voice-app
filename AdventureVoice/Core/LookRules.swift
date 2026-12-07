import Foundation

/// A look a character, place or vehicle had before it changed in the story (years passed, an arm lost, the
/// ship refitted). Pictures of the chapters it covers are drawn with it.
struct LookEra: Codable, Hashable {
    var from: Int                       // the first chapter with this look
    var look: String
    var referenceImage: String? = nil
    var sheet: Bool? = nil
    var why: String? = nil              // what changed after it ("before losing his arm")
    var shares: [SharedUse]? = nil      // the shared designs it showed (SharedDesignRules)
}

/// Plain rules for looks that change over a story, and for redrawing pictures after a look or the art style
/// changes. No SwiftUI or image code, so it's under test.
enum LookRules {
    /// Which earlier look a chapter uses: an index into `earlier` (oldest first), or nil for the current look,
    /// which started in chapter `since` (nil: from the start).
    static func era(at chapter: Int, since: Int?, earlier: [LookEra]) -> Int? {
        guard let since, chapter < since, !earlier.isEmpty else { return nil }
        return earlier.indices.last { earlier[$0].from <= chapter } ?? 0
    }

    /// The look before a change becomes an earlier one; the new look starts in `chapter`. A change in the
    /// same chapter the current look started just replaces it.
    static func archive(current: LookEra, since: Int?, into earlier: [LookEra], changingIn chapter: Int) -> [LookEra] {
        let start = since ?? 1
        guard chapter > start else { return earlier }
        var list = earlier.filter { $0.from < start }
        var old = current
        old.from = start
        list.append(old)
        return list
    }

    /// The chapters each look covers, for the editor: "Chapter 3" or "Chapters 1 to 4" or "From chapter 5".
    static func span(from: Int, until next: Int?) -> String {
        guard let next else { return from <= 1 ? "From the start" : "From chapter \(from)" }
        let last = next - 1
        return last <= from ? "Chapter \(from)" : "Chapters \(from) to \(last)"
    }

    /// The sheet prompt for a changed look, drawn from the sheet of the look before it, so it's clearly the
    /// same character, place or vehicle.
    static func changedSheetPrompt(look: String, style: String, character: Bool) -> String {
        if character {
            return "\(style). Full-figure reference painting of the same person as in picture 1, now: \(look). Keep their face and identity; change only what the description says. \(CharacterPhotoRules.sheetLayout(look: look))"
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
