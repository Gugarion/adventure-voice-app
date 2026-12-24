import Foundation

/// An entry that shows a shared design: the design's key, and where on this entry it shows ("shield", "banners
/// over the gate") when that's not the usual place (SharedDesignRules.usualPlace).
struct SharedUse: Codable, Hashable {
    var key: String
    var on: String? = nil
}

/// Shared designs keep anything several characters, peoples, places or vehicles have in common looking the
/// same in every picture: a house sigil, a uniform, a pattern, a city's or people's building style. Each is one
/// entry in the visual guide that describes the design itself (shapes, colours, materials); every entry that
/// wears or uses it links to it, and the design goes into every picture of them, after their own look.
/// Without this, each member's look carried its own copy, worded a little differently each time, and the
/// pictures drifted apart. A design has a form (emblem, clothing, building style, pattern), which says how it's
/// worded and what it can show on, so linking one needs no other question. Tested in ComfyUI with Qwen Image
/// Edit: one sigil lands on two characters' sheets and on a gate's banners as the same emblem, and two places
/// with "Buildings: <style>" come out in one recognisable style. Plain rules, so they're under test.
enum SharedDesignRules {
    /// The visual guide entry kind for a shared design.
    static let kind = "design"

    /// What a design is. It decides how the design is worded in a picture and what it can show on.
    enum Form: String, CaseIterable, Identifiable {
        case emblem, clothing, building, pattern
        var id: String { rawValue }

        /// A design saved before forms existed, or an unknown word from the DM, is an emblem (the common case).
        init(_ raw: String?) { self = raw.flatMap { Form(rawValue: $0.lowercased()) } ?? .emblem }

        var label: String {
            switch self {
            case .emblem: "Emblem or sigil"
            case .clothing: "Clothing or uniform"
            case .building: "Building style"
            case .pattern: "Pattern or colours"
            }
        }

        /// Its line on the page of what shows it. A group or a place flies its emblem; a person or a ship wears it.
        func pageLabel(entryKind: String?) -> String {
            switch self {
            case .emblem: entryKind == nil || entryKind == "place" ? "Banner" : "Emblem"
            case .clothing: "Uniform"
            case .building: "Building style"
            case .pattern: "Pattern"
            }
        }

        /// What to write, with an example, for the editor.
        var hint: String {
            switch self {
            case .emblem: "A painted picture by shapes and colours, with no letters: a rearing gold pegasus on black. It shows on clothing, shields, banners and sails."
            case .clothing: "What's worn, by cut, colour and material: a grey surcoat with a gold border over black mail. Characters and peoples wear it."
            case .building: "How buildings look, by material, shape and ornament: whitewashed walls, turquoise-tiled domes, horseshoe arches. Places are built in it."
            case .pattern: "A pattern or set of colours: black and gold vertical stripes. It shows on clothing, banners and hulls."
            }
        }
    }

    /// Whether an entry kind is a being (it wears things) rather than a place, vehicle or object.
    static func isBeing(_ entryKind: String) -> Bool { entryKind == "character" || entryKind == KindRules.kind }

    /// Where a design shows on an entry when nobody said: on a being's clothing, on one banner over a place's
    /// entrance, on a vehicle's main sail. One each: "its banners and flags" hung a banner on every wall and
    /// tower (the PC test showed five to seven), which looked excessive in play.
    static func usualPlace(_ form: Form, entryKind: String) -> String {
        switch (form, entryKind) {
        case (.emblem, _) where isBeing(entryKind): "the chest of their clothing"
        case (.pattern, _) where isBeing(entryKind): "their clothing"
        case (_, "place"): "one banner over the main entrance"
        case (_, "vehicle"): "its main sail"
        default: "its surface"
        }
    }

    /// One line for a design in a picture's prompt, or nil when it can't show on this kind of entry (a building
    /// style on a person, a uniform on a ship). Tested in ComfyUI: an emblem written as a bare "Chest of the
    /// surcoat: a rearing pegasus with one wing spread wide" sometimes gave the man himself a wing, so an emblem
    /// is said to be a flat picture that's never part of anyone's body.
    static func line(look: String, form: Form, on: String?, entryKind: String) -> String? {
        let design = sentence(look)
        guard !design.isEmpty else { return nil }
        let place = part(on) ?? usualPlace(form, entryKind: entryKind)
        switch form {
        case .emblem:
            return "On \(place): a flat emblem, only a picture on the surface and never part of anyone's body, showing \(lowered(design))"
        case .clothing:
            return isBeing(entryKind) ? "Wearing \(lowered(design))" : nil
        case .building:
            return entryKind == "place" ? "Buildings: \(design)" : nil
        case .pattern:
            return "On \(place): \(lowered(design))"
        }
    }

    /// A look with its shared designs after it, each once.
    static func look(_ own: String, designs: [(look: String, form: Form, on: String?)], entryKind: String) -> String {
        let lines = designs.compactMap { line(look: $0.look, form: $0.form, on: $0.on, entryKind: entryKind) }
        guard !lines.isEmpty else { return own }
        let base = own.trimmingCharacters(in: .whitespacesAndNewlines)
        return ([base.isEmpty ? nil : sentence(base)].compactMap { $0 } + lines).joined(separator: " ")
    }

    /// Where an entry said a design shows, tidied: no leading article ("the banners" would otherwise be made
    /// blank as a sign by PictureWords) and no closing punctuation. Nil when it's empty, or a list of places
    /// for different things ("tabard, surcoats, banners, shields"), which spread the emblem over a whole
    /// outfit and sometimes grew a wing: then the usual place is used.
    static func part(_ on: String?) -> String? {
        guard var p = on?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty, !p.contains(",") else { return nil }
        for article in ["the ", "a ", "an "] where p.lowercased().hasPrefix(article) {
            p = String(p.dropFirst(article.count))
            break
        }
        while p.hasSuffix(":") || p.hasSuffix(".") || p.hasSuffix(",") { p.removeLast() }
        return p.isEmpty ? nil : p
    }

    /// "A rearing pegasus" -> "a rearing pegasus" (it follows a colon); an acronym keeps its capitals.
    private static func lowered(_ s: String) -> String {
        guard let first = s.first, first.isUppercase else { return s }
        if let second = s.dropFirst().first, second.isUppercase { return s }
        return first.lowercased() + s.dropFirst()
    }

    /// The links in the order given, each design once (an entry's own placement wins over its kind's).
    static func merged(kind: [SharedUse], own: [SharedUse]) -> [SharedUse] {
        var out: [SharedUse] = []
        for use in kind + own where !out.contains(where: { $0.key == use.key }) {
            out.append(own.first { $0.key == use.key } ?? use)
        }
        return out
    }

    /// The designs an entry shows, as (look, where) in order, from its kind's links and its own. `look` gives
    /// a design's look by key, or nil when there's no such design (a link to nothing adds nothing).
    static func designs(own: [SharedUse], kind: [SharedUse], entry key: String,
                        design: (String) -> (look: String, form: Form)?) -> [(look: String, form: Form, on: String?)] {
        merged(kind: kind, own: own).compactMap { use in
            guard use.key != key, let d = design(use.key) else { return nil }
            return (d.look, d.form, use.on)
        }
    }

    /// The links the DM sent: `[{"key": "corrin-sigil", "on": "chest of the surcoat"}]`, or plain keys.
    static func uses(_ json: JSON?) -> [SharedUse]? {
        guard let list = json?.arrayValue else { return nil }
        var out: [SharedUse] = []
        for item in list {
            let key = (item.stringValue ?? item["key"]?.stringValue)?.trimmingCharacters(in: .whitespaces).lowercased()
            guard let key, !key.isEmpty, !out.contains(where: { $0.key == key }) else { continue }
            let on = item["on"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(SharedUse(key: key, on: on?.isEmpty == false ? on : nil))
        }
        return out
    }

    /// A key for a design the player names: lowercase words joined by dashes, plus "-design" so nothing else has it.
    static func key(for name: String) -> String {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return (words.isEmpty ? "shared" : words.joined(separator: "-")) + "-design"
    }

    /// What the DM is told when it tried to reword a design that's already written.
    static func lockedNote(_ names: [String]) -> String {
        "The look of \(names.joined(separator: ", ")) is locked and wasn't changed, so everything that shows it keeps matching. If the story truly changes it from now on, save it again with the new look and `changed` set; otherwise only the player changes it, in Looks."
    }

    /// What Claude is asked when the player picks a picture to describe a design from. Only the words are kept:
    /// a design reference picture tested worse than words in Qwen Edit (it came out as a small patch, or was
    /// copied with its background), so the picture itself is never stored or sent to the painter.
    static func describePrompt(form: Form, name: String, currentLook: String) -> String {
        let what: String
        switch form {
        case .emblem: what = "the emblem or sigil it shows: its shapes, their colours, the field behind them and any border"
        case .clothing: what = "the clothing or uniform it shows: each garment, its colours, cut, material and trim"
        case .building: what = "the building style it shows: shapes, roofs, walls, materials, colours and decoration"
        case .pattern: what = "the pattern or colours it shows: the colours, how they're arranged, and any repeated shape"
        }
        let title = name.isEmpty ? "a shared design" : name
        var text = "This picture is the basis for \(title), a design in an illustrated story. Describe only \(what), "
            + "for a picture model, as one line of plain description. Leave out people, bodies, faces, poses, the background "
            + "and anything that isn't part of the design. Never mention letters, words, writing or numbers, even if the "
            + "picture has them. Give counts only from one to three; call more of something \"many\"."
        if !currentLook.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text += " Its current description, to replace: \(currentLook)"
        }
        return text + " Reply with only the description, 15 to 40 words."
    }

    private static func sentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t.hasSuffix(".") ? t : t + "."
    }
}
