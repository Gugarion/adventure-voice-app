import Foundation

/// How a player's reaction faces are drawn: a head in the character's colour with their hair, ears, beard and
/// one signature item. The app draws every reaction from it (FaceArt), so nothing is painted or downloaded.
/// The DM writes one for each character, a player can change their own, and until either has happened one is
/// read from the character's written look.
struct FaceRecipe: Codable, Hashable {
    var skin = "#F2C29B"            // skin, fur or scales, as #RRGGBB
    var hair = "short"              // FaceParts.hair
    var hairColor = "#5B3A1E"
    var ears = "round"              // FaceParts.ears
    var beard = "none"              // FaceParts.beard
    var beardColor: String? = nil   // nil: the hair colour
    var muzzle = false              // an animal's pale muzzle and nose
    var horns = "none"              // FaceParts.horns
    var item = "none"               // FaceParts.item
    var itemColor = "#C9952C"
    var mark = "none"               // FaceParts.mark

    init() {}

    private enum CodingKeys: String, CodingKey { case skin, hair, hairColor, ears, beard, beardColor, muzzle, horns, item, itemColor, mark }

    /// Missing fields keep their defaults, so a recipe from an older build still reads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        skin = try c.decodeIfPresent(String.self, forKey: .skin) ?? skin
        hair = try c.decodeIfPresent(String.self, forKey: .hair) ?? hair
        hairColor = try c.decodeIfPresent(String.self, forKey: .hairColor) ?? hairColor
        ears = try c.decodeIfPresent(String.self, forKey: .ears) ?? ears
        beard = try c.decodeIfPresent(String.self, forKey: .beard) ?? beard
        beardColor = try c.decodeIfPresent(String.self, forKey: .beardColor)
        muzzle = try c.decodeIfPresent(Bool.self, forKey: .muzzle) ?? muzzle
        horns = try c.decodeIfPresent(String.self, forKey: .horns) ?? horns
        item = try c.decodeIfPresent(String.self, forKey: .item) ?? item
        itemColor = try c.decodeIfPresent(String.self, forKey: .itemColor) ?? itemColor
        mark = try c.decodeIfPresent(String.self, forKey: .mark) ?? mark
    }

    /// The same recipe with anything unknown (a part this build can't draw, a colour that isn't #RRGGBB) put
    /// back to its default, so whatever arrives from the DM or another phone can always be drawn.
    func normalized() -> FaceRecipe {
        let d = FaceRecipe()
        var r = self
        r.skin = FaceColor.clean(skin) ?? d.skin
        r.hairColor = FaceColor.clean(hairColor) ?? d.hairColor
        r.itemColor = FaceColor.clean(itemColor) ?? d.itemColor
        r.beardColor = beardColor.flatMap(FaceColor.clean)
        if !FaceParts.hair.contains(hair) { r.hair = d.hair }
        if !FaceParts.ears.contains(ears) { r.ears = d.ears }
        if !FaceParts.beard.contains(beard) { r.beard = d.beard }
        if !FaceParts.horns.contains(horns) { r.horns = d.horns }
        if !FaceParts.item.contains(item) { r.item = d.item }
        if !FaceParts.mark.contains(mark) { r.mark = d.mark }
        return r
    }

    /// The recipe the DM sent with a character (save_looks' `face`), or nil when it sent none.
    init?(json: JSON?) {
        guard let o = json?.objectValue, !o.isEmpty else { return nil }
        var r = FaceRecipe()
        if let v = o["skin"]?.stringValue { r.skin = v }
        if let v = o["hair"]?.stringValue { r.hair = v.lowercased() }
        if let v = o["hair_color"]?.stringValue { r.hairColor = v }
        if let v = o["ears"]?.stringValue { r.ears = v.lowercased() }
        if let v = o["beard"]?.stringValue { r.beard = v.lowercased() }
        if let v = o["beard_color"]?.stringValue { r.beardColor = v }
        if let v = o["muzzle"]?.boolValue { r.muzzle = v }
        if let v = o["horns"]?.stringValue { r.horns = v.lowercased() }
        if let v = o["item"]?.stringValue { r.item = v.lowercased() }
        if let v = o["item_color"]?.stringValue { r.itemColor = v }
        if let v = o["mark"]?.stringValue { r.mark = v.lowercased() }
        self = r.normalized()
    }
}

/// The parts a face can be built from, in the order the editor lists them. FaceArt has a drawing for each.
enum FaceParts {
    static let hair = ["short", "spiky", "long", "bob", "braid", "topknot", "curly", "mohawk", "bald"]
    static let ears = ["round", "pointed", "long", "animal", "none"]
    static let beard = ["none", "beard", "moustache"]
    static let horns = ["none", "small", "curved"]
    static let item = ["none", "goggles", "glasses", "eyepatch", "hat", "hood", "crown", "headband", "helmet"]
    static let mark = ["none", "scar", "freckles", "tusks", "stripes"]

    /// A part's name in the editor.
    static func label(_ part: String) -> String {
        switch part {
        case "none": return "None"
        case "bald": return "No hair"
        case "long": return "Long"
        case "animal": return "Animal"
        case "stripes": return "Face paint"
        case "eyepatch": return "Eye patch"
        case "topknot": return "Topknot or bun"
        default: return part.prefix(1).uppercased() + part.dropFirst()
        }
    }
}

/// Colours as #RRGGBB text, and the shades the drawing derives from them. Plain maths, so it's under test.
enum FaceColor {
    /// (red, green, blue), each 0 to 1, or nil when the text isn't #RRGGBB.
    static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        let h = hex.trimmingCharacters(in: .whitespaces)
        guard h.count == 7, h.hasPrefix("#"), let n = UInt32(h.dropFirst(), radix: 16) else { return nil }
        return (Double((n >> 16) & 255) / 255, Double((n >> 8) & 255) / 255, Double(n & 255) / 255)
    }

    static func hex(_ r: Double, _ g: Double, _ b: Double) -> String {
        func part(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(r), part(g), part(b))
    }

    /// The colour in capitals when it's valid, else nil.
    static func clean(_ text: String) -> String? { rgb(text).map { hex($0.r, $0.g, $0.b) } }

    static func darker(_ text: String, by k: Double) -> String {
        guard let c = rgb(text) else { return text }
        return hex(c.r * (1 - k), c.g * (1 - k), c.b * (1 - k))
    }

    static func mixed(_ text: String, with other: String, _ k: Double) -> String {
        guard let a = rgb(text), let b = rgb(other) else { return text }
        return hex(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k)
    }

    static func brightness(_ text: String) -> Double {
        guard let c = rgb(text) else { return 1 }
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    }

    /// Every colour a drawing names, for one recipe: the eyes and mouth stay dark enough to read on any skin.
    static func palette(_ r: FaceRecipe) -> [String: String] {
        let beard = r.beardColor ?? r.hairColor
        return [
            "skin": r.skin, "skinEdge": darker(r.skin, by: 0.32),
            "ink": brightness(r.skin) < 0.3 ? "#140A06" : "#3A2015",
            "hair": r.hairColor, "hairEdge": darker(r.hairColor, by: 0.35),
            "beard": beard, "beardEdge": darker(beard, by: 0.3),
            "item": r.itemColor, "itemEdge": darker(r.itemColor, by: 0.35),
            "muzzle": mixed(r.skin, with: "#FFFFFF", 0.8),
        ]
    }
}

// MARK: Reading a recipe from a written look

extension FaceRecipe {
    private static let colours: [(word: String, hex: String)] = [
        ("black", "#1B1B1B"), ("dark", "#2A1F1A"), ("brown", "#5B3A1E"), ("chestnut", "#6B3E22"), ("auburn", "#8B3A1F"),
        ("red", "#B5391E"), ("ginger", "#C8551E"), ("copper", "#B8632A"), ("orange", "#E8873A"), ("blonde", "#D9B44A"),
        ("blond", "#D9B44A"), ("golden", "#D9B44A"), ("yellow", "#E3C13A"), ("white", "#F1EEE8"), ("silver", "#C9C9CC"),
        ("grey", "#9A9A9A"), ("gray", "#9A9A9A"), ("teal", "#1FA39A"), ("blue", "#2F6FDB"), ("green", "#2FA35B"),
        ("purple", "#7B4DD6"), ("violet", "#7B4DD6"), ("pink", "#E86AA6"),
    ]
    private static let skins: [(word: String, hex: String)] = [
        ("pale", "#F6DCC8"), ("fair", "#F2C9A8"), ("light", "#F2C9A8"), ("olive", "#C9A070"), ("tan", "#D29A6A"),
        ("tanned", "#D29A6A"), ("weathered", "#D29A6A"), ("bronze", "#C08552"), ("brown", "#8A5A3C"), ("dark", "#7A4E33"),
        ("black", "#5E3B28"), ("ebony", "#5E3B28"), ("green", "#7FAE5A"), ("blue", "#6C9BD2"), ("grey", "#B8BCC2"),
        ("gray", "#B8BCC2"), ("ashen", "#B8BCC2"), ("red", "#B5443A"), ("crimson", "#B5443A"), ("purple", "#8E6BB8"),
        ("white", "#ECEEF0"), ("orange", "#F28C28"), ("golden", "#E0A93B"), ("yellow", "#E6C84A"),
    ]
    private static let hairWords = ["hair", "haired", "braid", "braids", "braided", "curls", "locks", "ponytail", "mohawk", "mane", "topknot", "bun", "bob", "fringe"]
    private static let skinWords = ["skin", "skinned", "fur", "furred", "scales", "scaled", "hide", "complexion", "feathers"]
    private static let itemColours = ["goggles": "#C9952C", "glasses": "#3A3A3A", "eyepatch": "#222222", "hat": "#6B4A2E",
                                      "hood": "#4A5A3A", "crown": "#E3B341", "headband": "#C0392B", "helmet": "#9AA3AD"]

    /// A starting recipe read from how a character is described ("a wiry gnome, bald, white beard, brass
    /// goggles"). Rough by nature: the DM's own recipe or the player's edit replaces it.
    /// A real person's face from a description: what `read` finds of their skin, hair and beard, glasses if
    /// they're mentioned, a scar or freckles. Nothing a costume or a made-up people would add (ears, horns,
    /// muzzle, hats and hoods), since the words may be a character's look written from the player's photo.
    static func readPerson(look: String) -> FaceRecipe {
        let made = ["fox", "wolf", "cat", "feline", "canine", "vulpine", "lupine", "furred", "fur", "muzzle", "snout", "rabbit",
                    "bear", "mouse", "rat", "elf", "elven", "elfin", "gnome", "goblin", "kobold", "orc", "troll"]
        let words = look.lowercased().split { !$0.isLetter }.map(String.init).filter { !made.contains($0) }
        var r = read(look: words.joined(separator: " "))
        r.ears = "round"
        r.muzzle = false
        r.horns = "none"
        if r.mark != "scar" && r.mark != "freckles" { r.mark = "none" }
        r.item = words.contains("glasses") || words.contains("spectacles") ? "glasses" : "none"
        return r.normalized()
    }

    static func read(look: String) -> FaceRecipe {
        let words = look.lowercased().split { !$0.isLetter }.map(String.init)
        func has(_ list: String...) -> Bool { list.contains { words.contains($0) } }
        /// The colour written just before one of these words ("grey hair", "red wool hood").
        func colour(before nouns: [String], in table: [(word: String, hex: String)]) -> String? {
            for (i, w) in words.enumerated() where nouns.contains(w) {
                for back in 1...2 where i - back >= 0 {
                    if let c = table.first(where: { $0.word == words[i - back] }) { return c.hex }
                }
            }
            return nil
        }
        var r = FaceRecipe()

        let animal = has("fox", "wolf", "cat", "feline", "canine", "vulpine", "lupine", "furred", "fur", "muzzle", "snout", "rabbit", "bear", "mouse", "rat")
        if animal { r.ears = "animal"; r.muzzle = true; r.hair = "bald" }
        if has("fox", "vulpine") { r.skin = "#F28C28" }
        if has("wolf", "lupine", "rat", "mouse") { r.skin = "#9A9A9A" }
        if has("bear") { r.skin = "#8A5A3C" }
        if has("elf", "elven", "elfin", "pointed") && !animal { r.ears = "pointed" }
        if has("gnome", "goblin", "kobold") { r.ears = "long" }
        if has("orc", "goblin", "troll") { r.skin = "#7FAE5A"; r.ears = "pointed" }
        if has("orc", "troll", "tusks", "tusk", "tusked") { r.mark = "tusks" }
        if let s = colour(before: skinWords, in: skins) { r.skin = s }

        if has("bald", "hairless", "shaved", "shaven") && !has("clean") { r.hair = "bald" }
        else if has("mohawk") { r.hair = "mohawk" }
        else if has("braid", "braids", "braided", "plait", "plaited", "ponytail") { r.hair = "braid" }
        else if has("topknot", "bun") { r.hair = "topknot" }
        else if has("curly", "curls", "afro", "coils", "ringlets") { r.hair = "curly" }
        else if has("spiky", "spiked", "tousled", "messy", "wild") { r.hair = "spiky" }
        else if has("bob", "bobbed") { r.hair = "bob" }
        else if has("long", "flowing", "waist") && has("hair", "haired", "locks", "mane") { r.hair = "long" }
        if let h = colour(before: hairWords, in: colours) { r.hairColor = h }

        if has("beard", "bearded") { r.beard = "beard" } else if has("moustache", "mustache") { r.beard = "moustache" }
        r.beardColor = colour(before: ["beard", "moustache", "mustache", "whiskers"], in: colours)

        if has("horns", "horned", "horn") { r.horns = has("curved", "curling", "ram", "spiral") ? "curved" : "small" }

        if has("goggles") { r.item = "goggles" }
        else if has("eyepatch") || (has("patch") && has("eye")) { r.item = "eyepatch" }
        else if has("hood", "hooded", "cowl") { r.item = "hood" }
        else if has("crown", "circlet", "tiara", "diadem") { r.item = "crown" }
        else if has("helmet", "helm") { r.item = "helmet" }
        else if has("hat", "cap", "tricorn", "bonnet") { r.item = "hat" }
        else if has("headband", "bandana", "bandanna") { r.item = "headband" }
        else if has("glasses", "spectacles") { r.item = "glasses" }
        if r.item != "none" {
            let nouns = ["goggles", "eyepatch", "patch", "hood", "cowl", "crown", "circlet", "tiara", "helmet", "helm", "hat", "cap",
                         "tricorn", "headband", "bandana", "bandanna", "glasses", "spectacles"]
            r.itemColor = colour(before: nouns, in: colours) ?? itemColours[r.item] ?? r.itemColor
        }

        if r.mark == "none" {
            if has("scar", "scarred", "scars") { r.mark = "scar" }
            else if has("freckles", "freckled") { r.mark = "freckles" }
            else if has("warpaint", "tattoo", "tattoos", "tattooed") || (has("paint") && has("war", "face")) { r.mark = "stripes" }
        }
        return r.normalized()
    }
}

extension FaceRecipe {
    /// save_looks' `face` (LookTools): player characters at tables of two or more.
    static let schema: JSON = [
        "type": "object",
        "description": "Player characters only, and only in stories with two or more players: how the app draws this character's small emoji-style reaction faces. Pick the closest of each from the character's look. Keep it the same once set, unless the look changes.",
        "properties": [
            "skin": ["type": "string", "description": "Skin, fur or scale colour as #RRGGBB."],
            "hair": ["type": "string", "enum": JSON.array(FaceParts.hair.map { JSON.string($0) })],
            "hair_color": ["type": "string", "description": "#RRGGBB."],
            "ears": ["type": "string", "enum": JSON.array(FaceParts.ears.map { JSON.string($0) }), "description": "long: wide gnome or goblin ears. animal: upright fox, cat or wolf ears."],
            "beard": ["type": "string", "enum": JSON.array(FaceParts.beard.map { JSON.string($0) })],
            "beard_color": ["type": "string", "description": "#RRGGBB, when it differs from the hair."],
            "muzzle": ["type": "boolean", "description": "True for an animal face with a pale muzzle and a nose."],
            "horns": ["type": "string", "enum": JSON.array(FaceParts.horns.map { JSON.string($0) })],
            "item": ["type": "string", "enum": JSON.array(FaceParts.item.map { JSON.string($0) }), "description": "The one thing they're known for wearing on their head or face, if any."],
            "item_color": ["type": "string", "description": "#RRGGBB."],
            "mark": ["type": "string", "enum": JSON.array(FaceParts.mark.map { JSON.string($0) }), "description": "stripes: face paint or tattoos."],
        ],
        "required": ["skin", "hair", "hair_color", "ears"],
        "additionalProperties": false,
    ]
}
