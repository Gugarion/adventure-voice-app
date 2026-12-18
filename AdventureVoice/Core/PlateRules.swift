import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// A plate: a picture that shows what a kind, a building style or a land looks like, kept on the look it was
/// painted from (VisualEntry.plates). Plates are pictures to look at and keep, not references for scenes: a
/// kind's line-up is never a member's or a scene's reference, a biome never a scene's (picture-foundation record,
/// step 3). Only the architecture plate is a reference, for a place sheet painted on the phone.
struct Plate: Codable, Hashable, Identifiable {
    enum Role: String, Codable, CaseIterable { case lineup, turnaround, architecture, biome, costume, view }
    var id: String                       // "pl-" + 8 hex
    var role: Role
    var file: String                     // in the art folder, a plain name
    var lookHash: String                 // PlateRules.lookHash of the look it was painted from
    var label: String? = nil             // views only: "from the north hill"
    var engine: String                   // PlateRules.pcEngine or phoneEngine
    var kept: Date
}

enum PlateRules {
    static let pcEngine = "qwen-2511"
    static let phoneEngine = "klein-4b"

    static func newID() -> String { "pl-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased() }

    /// A changed look retires the plates painted from the old one.
    static func lookHash(_ look: String) -> String {
        let text = look.trimmingCharacters(in: .whitespacesAndNewlines)
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func plate(_ role: Plate.Role, of e: VisualEntry) -> Plate? { e.plates?.first { $0.role == role } }

    /// The entry's plate of that role, if it was painted from the look the entry has now.
    static func usable(_ role: Plate.Role, of e: VisualEntry) -> Plate? {
        guard let p = plate(role, of: e), p.lookHash == lookHash(e.look) else { return nil }
        return p
    }

    // MARK: Which plate

    /// Figure plates are painted on the grey sheet background and kept as PNG; the others are JPEG.
    static func isFigure(_ role: Plate.Role) -> Bool { role == .lineup || role == .turnaround || role == .costume }

    /// What the Codex calls a plate under its look's name.
    static func label(_ role: Plate.Role) -> String {
        switch role {
        case .lineup: return "line-up"
        case .turnaround: return "all sides"
        case .architecture: return "buildings"
        case .biome: return "the land"
        case .costume: return "costume"
        case .view: return "view"
        }
    }

    static let filePrefix = "plate-"
    static func fileName(_ role: Plate.Role, id: String) -> String { "\(filePrefix)\(id).\(isFigure(role) ? "png" : "jpg")" }

    /// Environment plates are saved as JPEG at this quality (step 3d: PNG plates were too big to bundle).
    static let jpegQuality = 0.92

    /// The picture size on the PC: a sheet's for figures, a scene's for land and buildings (the tested sizes).
    static func size(_ role: Plate.Role) -> (width: Int, height: Int) { isFigure(role) ? (1280, 832) : (1344, 768) }

    /// The plate the app paints by itself for this entry, or nil. Plates are PC work (klein painted 0-1 of 3
    /// line-ups and no architecture plate in step 3), so the caller asks only on the PC. A human kind has none
    /// (its members are painted from words like anyone), a uniform stays words, and biomes and views are painted
    /// only when asked for.
    static func autoRole(for e: VisualEntry, guide: [VisualEntry], world: World?) -> Plate.Role? {
        switch e.kind {
        case KindRules.kind:
            guard !KindRules.isHuman(e.name) else { return nil }
            return isCreature(e, guide: guide, world: world) ? .turnaround : .lineup
        case SharedDesignRules.kind:
            return SharedDesignRules.Form(e.form) == .building ? .architecture : nil
        default:
            return nil
        }
    }

    /// A creature kind (beasts, dragons) rather than a people: by its world entry, else a kind with no members,
    /// no varying traits and no life stages is taken for one.
    static func isCreature(_ e: VisualEntry, guide: [VisualEntry], world: World?) -> Bool {
        if let world, let entry = NamePages.entry(for: e, in: world) {
            if entry.kind == .creature { return true }
            if entry.kind == .people { return false }
        }
        let members = guide.contains { $0.kind == "character" && $0.species == e.key }
        let card = e.card ?? KindCard()
        return !members && card.varies.isEmpty && card.stages.isEmpty
    }

    /// Where a plate goes in a universe file's picture choices.
    static func group(_ role: Plate.Role) -> UniverseManifest.PictureGroup {
        switch role {
        case .lineup, .turnaround: return .kinds
        case .architecture, .costume: return .designs
        case .biome, .view: return .places
        }
    }

    /// Every plate file these looks point at.
    static func files(_ entries: [VisualEntry]) -> Set<String> { Set(entries.flatMap { ($0.plates ?? []).map(\.file) }) }

    /// A reference picture as scenes may use it: a kind's line-up is never one (its three people would be painted
    /// into the scene).
    static func sceneReference(_ file: String?, of e: VisualEntry) -> String? {
        guard let file else { return nil }
        return e.plates?.contains(where: { $0.file == file && $0.role == .lineup }) == true ? nil : file
    }

    /// The look of the building design a place uses, when that design has an architecture plate painted from its
    /// look now: the phone paints the place sheet from it (klein 3/3 with it, 0/3 without, step 3b).
    static func architecture(for place: VisualEntry, guide: [VisualEntry]) -> (design: VisualEntry, plate: Plate)? {
        guard place.kind == "place" else { return nil }
        for use in place.shares ?? [] {
            guard let d = guide.first(where: { $0.key == use.key }), d.kind == SharedDesignRules.kind,
                  SharedDesignRules.Form(d.form) == .building, let p = usable(.architecture, of: d) else { continue }
            return (d, p)
        }
        return nil
    }

    // MARK: Words (the tested step 3 wordings; PictureWords.ready adds the no-writing line)

    static let fits = "Each full figure fits inside the frame with empty space above the head and below the soles."
    static let grey = "Plain flat even grey background, the same grey everywhere, with no floor, horizon, vignette or shading."
    static let clothes = "Each wears their own plain medieval everyday clothes in undyed wool and linen: a tunic or a simple dress, a belt, and trousers or a skirt."
    static let empty = "Empty, with nobody in it."

    /// Three members of a kind side by side. Each member is named as one of the kind ("an older orc man": a bare
    /// "older man" turned human 6/6) and told apart by sex, age and at most one shape trait; colours and sizes
    /// stay out (per-member colours bled, "child-sized" added a fourth figure, step 3a).
    static func lineupPrompt(kindName: String, look: String, card: KindCard?, style: String) -> String {
        let one = singular(kindName)
        var members = ["\(article(one)) \(one) woman", "\(article(one)) \(one) man", "an older \(one) man"]
        if let options = shapeOptions(card?.varies ?? [:]) {
            members = zip(members, options).map { "\($0) with \($1)" }
        }
        let marks = (card?.mustShow ?? []).filter { !$0.isEmpty }
        let every = marks.isEmpty ? "" : " Every one shows: \(marks.joined(separator: ", "))."
        let legless = ([look] + marks).contains { $0.range(of: noLegs, options: [.regularExpression, .caseInsensitive]) != nil }
        return "\(lead(style)) Exactly three different members of one kind standing side by side, evenly spaced, full figure, front view: \(trimmed(look)).\(every) From left to right: \(members.joined(separator: "; ")). \(legless ? topOnly : clothes) \(fits) \(grey)"
    }

    /// A kind with a tail in place of legs wears a top only (merrow in step 3b: trousers were painted on the tail).
    static let topOnly = "Each rests upright on the coiled tail and wears a simple wrapped linen top and no trousers or skirt."
    private static let noLegs = #"\bwaist down\b|\bin place of legs\b|\bno legs\b|\blegless\b"#

    static func article(_ word: String) -> String { word.range(of: #"^[aeiouAEIOU]"#, options: .regularExpression) != nil ? "an" : "a" }

    /// One creature three times: front, side and back. Only the creature's own parts are named "in every view": a
    /// tortoise told its wings show grew wings 4/4 (step 3d).
    static func turnaroundPrompt(look: String, style: String) -> String {
        let parts = Self.parts(in: look)
        let verb = parts.count == 1 && !parts[0].hasSuffix("s") ? "shows" : "show"
        let show = parts.isEmpty ? "" : " Its \(list(parts)) \(verb) in every view."
        return "\(lead(style)) Full-figure reference painting of a creature: \(trimmed(look)). The same creature shown three times side by side, identical in every view, in this order from left to right: a front view facing the viewer; a full side profile facing the right edge of the picture; a back view.\(show) \(fits) \(grey)"
    }

    static func architecturePrompt(card: String, style: String) -> String {
        "\(lead(style)) Two or three buildings standing together in an open empty setting, seen from outside, showing only how buildings are made here: \(trimmed(card)). \(empty)"
    }

    static func biomePrompt(land: String, style: String) -> String {
        "\(lead(style)) Wide empty establishing view of a kind of wild land: \(trimmed(land)). Untouched wild land, empty, with nobody in it."
    }

    /// A place sheet on the phone with the building design's architecture plate as picture 1.
    static func placeSheetPrompt(card: String, place: String, style: String) -> String {
        "\(lead(style)) Picture 1 shows only how buildings are made here: \(trimmed(card)). Reference painting of \(trimmed(place)). \(LookRules.placeSheetLayout)"
    }

    /// Body parts a creature's look names, in a fixed order.
    static func parts(in look: String) -> [String] {
        let words: [(part: String, pattern: String)] = [
            ("wings", #"\bwing(?:s|ed)?\b"#), ("shell", #"\bshell(?:s|ed)?\b"#), ("tail", #"\btail(?:s|ed)?\b"#),
            ("horns", #"\bhorn(?:s|ed)?\b"#), ("antlers", #"\bantler(?:s|ed)?\b"#), ("tusks", #"\btusk(?:s|ed)?\b"#),
            ("fins", #"\bfin(?:s|ned)?\b"#), ("spikes", #"\bspike(?:s|d)?\b|\bspiky\b"#), ("mane", #"\bmane\b"#),
            ("tentacles", #"\btentacles?\b"#), ("crest", #"\bcrest(?:s|ed)?\b"#),
        ]
        return words.filter { look.range(of: $0.pattern, options: [.regularExpression, .caseInsensitive]) != nil }.map(\.part)
    }

    /// The words for an entry's plate in the story's style: figure plates take the style as sheets do (no light
    /// or subject items, ArtStyleRules.forSheets), land and buildings as scenes do. Nil for roles painted from a
    /// picture (views) or never painted alone (costumes). `style` is the story's, never empty.
    static func words(for role: Plate.Role, entry e: VisualEntry, style: String) -> String? {
        let figure = ArtStyleRules.forSheets(style), painting = ArtStyleRules.forPainting(style)
        switch role {
        case .lineup: return lineupPrompt(kindName: e.name, look: e.look, card: e.card, style: figure)
        case .turnaround: return turnaroundPrompt(look: e.look, style: figure)
        case .architecture: return architecturePrompt(card: e.look, style: painting)
        case .biome: return biomePrompt(land: e.look, style: painting)
        case .costume, .view: return nil
        }
    }

    // MARK: Helpers

    /// The style as a sentence of its own.
    static func lead(_ style: String) -> String {
        let t = style.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        return t.hasSuffix(".") ? t : t + "."
    }

    /// "Orcs" -> "orc", "Elves" -> "elf", "the Saurin" -> "Saurin". A name that isn't a plain English plural stays.
    static func singular(_ kindName: String) -> String {
        var n = kindName.trimmingCharacters(in: .whitespaces)
        if n.lowercased().hasPrefix("the ") { n = String(n.dropFirst(4)) }
        let lower = n.lowercased()
        var one = n
        if lower.hasSuffix("ves") { one = String(n.dropLast(3)) + "f" }
        else if lower.hasSuffix("ies") { one = String(n.dropLast(3)) + "y" }
        else if lower.hasSuffix("men") { one = String(n.dropLast(3)) + "man" }
        else if lower.hasSuffix("s"), !lower.hasSuffix("ss"), !lower.hasSuffix("us") { one = String(n.dropLast()) }
        // A plain word is lowercased ("orc"); a made-up name keeps its capital ("Saurin").
        return one == n ? one : one.lowercased()
    }

    private static let colourOrSize = #"\b(?:black|white|grey|gray|silver|gold\w*|red\w*|auburn|copper|blond\w*|brown|tan|green|blue|purple|violet|pink|orange|yellow|amber|ash\w*|pale|dark|light|bronze|ivory|olive|russet|crimson|scarlet|teal|tall|short|small|large|big|tiny|huge|giant|child\w*|height|sized?|\d)\b"#

    private static let note = #"^(?:in|with|some|usually|often|any|most|mostly)\b"#

    /// One option of one varying trait per member (first, middle, last), from a trait whose options say nothing of
    /// colour or size: "with short stub tusks", "with long curved tusks", "with metal-capped tusks".
    static func shapeOptions(_ varies: [String: String]) -> [String]? {
        for trait in varies.keys.sorted() {
            guard let text = varies[trait] else { continue }
            for group in text.split(separator: ";") {
                // Short options only: "in a brighter colour than the scales" is a note, not a shape.
                let options = group.replacingOccurrences(of: " or ", with: ", ")
                    .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty && $0.split(separator: " ").count <= 3 && $0.range(of: note, options: [.regularExpression, .caseInsensitive]) == nil }
                guard options.count >= 2,
                      !options.contains(where: { $0.range(of: colourOrSize, options: [.regularExpression, .caseInsensitive]) != nil })
                else { continue }
                let t = trait.lowercased()
                let picked = [options[0], options[options.count / 2], options[options.count - 1]]
                return picked.map { $0.lowercased().contains(t) ? $0 : "\($0) \(t)" }
            }
        }
        return nil
    }

    private static func trimmed(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix(".") { t.removeLast() }
        return t
    }

    private static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}
