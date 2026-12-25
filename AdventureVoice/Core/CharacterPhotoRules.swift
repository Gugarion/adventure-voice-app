import Foundation

/// Plain rules for drawing a character from a player's photo: how big the kept copy is, what's accepted from
/// another phone, and the words sent to the picture model and to Claude. No image code, so it's under test.
enum CharacterPhotoRules {
    /// The kept copy is about one megapixel: plenty for a likeness, small enough to send between phones.
    static let maxPixels = 1_000_000
    /// The most a photo from another phone may weigh (it's checked and made smaller again on the host).
    static let maxBytes = 3_000_000
    /// File names of photos in the story's art folder. They stay on the phone (not synced, never shared).
    static let filePrefix = "photo-"

    /// The size to scale a picture to so it's at most `maxPixels`, keeping its shape. Never scales up.
    static func fittedSize(width: Int, height: Int, maxPixels: Int = maxPixels) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (0, 0) }
        let pixels = Double(width) * Double(height)
        guard pixels > Double(maxPixels) else { return (width, height) }
        let scale = (Double(maxPixels) / pixels).squareRoot()
        return (max(1, Int((Double(width) * scale).rounded(.down))), max(1, Int((Double(height) * scale).rounded(.down))))
    }

    /// What a joined player is asked before their photo leaves their phone: who gets it and who can see it.
    static let toHostTitle = "Send this photo to the host?"
    static let toHostMessage = "The host receives this photo and can look at it on their phone. Their phone sends it once to Anthropic to be described and keeps it to paint your character. If the host's PC paints the pictures, it goes there too. The other players never see the photo, only the paintings made from it. It isn't kept on this phone, and the host can remove it at any time."
    /// The same, under the photo buttons on a joined player's page.
    static func toHostFooter(who: String) -> String {
        "\(who) is painted to look like the person in the photo. The photo goes to the host, who can see it. Their phone sends it once to Anthropic to be described and keeps it for painting, on their PC as well if that paints the pictures. The other players never see it, only the paintings."
    }

    static func acceptable(byteCount: Int) -> Bool { byteCount > 0 && byteCount <= maxBytes }

    static func isPhotoFile(_ name: String) -> Bool { name.hasPrefix(filePrefix) }

    /// How every character sheet is laid out: one picture, a turnaround of three views side by side. Tested
    /// with FLUX.2 klein 4B: this wording on a 1248 x 832 canvas at six steps gives figures about 7.5 to 8 heads
    /// tall, the same face in every view and a real turn. A shorter canvas made the figures squat, and painting
    /// each view on its own (front first) gave unreliable turns at three times the time and memory.
    /// The feet are decided from the look. "Small feet" and "below the boots" gave boots with toes showing and
    /// footwear changing between views; one wording for everyone ("as described; if none, plain closed boots")
    /// fixed that but put boots on bare paws, since any mention of boots wins. Tested on the PC, 2026-12-06.
    /// "Grey studio background" gave FLUX.2 klein a mottled studio backdrop with a vignette and a floor line, too
    /// uneven for SheetBackground to set to one grey; the plain wording below gave flat backgrounds on 7 of 7
    /// klein and 2 of 2 Qwen sheets (2026-12-07).
    /// Naming the views without an order or a direction gave Qwen sheets with the views in any order, two
    /// near-identical three-quarter views, and the turned views facing opposite ways; saying the order from left
    /// to right and which way each view faces helped the facing, but the half turn still came out as a second
    /// side profile on real sheets (4 of 4 in a retest, and again with "turned 45 degrees, both eyes
    /// still show"). Front, side profile and back, the classic turnaround, gave three different views on 4 of 4
    /// (PC test, Qwen Image Edit, 2026-12-09). The face is in the front and side views; the back keeps the hair
    /// and the back of the outfit the same in scenes. FLUX.2 klein often dropped a layer (a vest) or changed a
    /// colour in the back view; "the back of the same outfit, every layer and colour still there from behind"
    /// kept the vest where it had vanished and changed nothing elsewhere (5 sheets, PC test, 2026-12-11).
    static func sheetLayout(look: String) -> String {
        let (same, rule, below): (String, String, String) = switch feet(look) {
        case .worn: (", outfit and footwear", "Footwear exactly as described and drawn the same way in all three views.", "soles")
        case .bare: (" and outfit", "\(bareFeet(look)) exactly as described, with no footwear of any kind, the same in all three views.", "feet")
        case .unnamed: (", outfit and footwear", "Plain closed boots, drawn the same way in all three views.", "soles")
        }
        return "The same character shown three times side by side, identical face, hair\(same) in every view, in this order from left to right: a front view facing the viewer; a full side profile facing the right edge of the picture; a back view showing the back of the head and the back of the same outfit, every layer and colour still there from behind. Realistic adult proportions, about eight heads tall, long legs, hands in proportion. \(rule) Each full figure fits inside the frame with empty space above the head and below the \(below). Plain flat even grey background, the same grey everywhere, with no floor, horizon, vignette or shading."
    }

    enum Feet { case worn, bare, unnamed }

    /// What bare feet are, named only as the look names them. "Bare feet, paws or hooves" for everyone gave a
    /// barefoot human woman hoof-like stumps in the back view (build 57).
    static func bareFeet(_ look: String) -> String {
        func has(_ pattern: String) -> Bool { look.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(#"\b(hoof|hooves|hoofed)\b"#) { return "Hooves" }
        if has(#"\b(paws?|pawed)\b"#) { return "Bare paws" }
        if has(#"\btalons?\b"#) { return "Taloned feet" }
        if has(#"\bwebbed feet\b"#) { return "Webbed feet" }
        if has(#"\bclawed feet\b"#) { return "Clawed feet" }
        return humanFeet
    }

    private static let humanFeet = "Bare human feet"

    /// A look that names paws, hooves, talons or the like, and nothing worn on them. A shod horse wears nothing.
    static func hasAnimalFeet(_ look: String) -> Bool {
        feet(unshod(look)) == .bare && bareFeet(unshod(look)) != humanFeet
    }

    /// Footwear a person wears: "iron shod" is as likely a horse.
    static func wearsFootwear(_ look: String) -> Bool { feet(unshod(look)) == .worn }

    private static func unshod(_ look: String) -> String {
        look.replacingOccurrences(of: #"\bshod\b"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// What a look puts on the feet. Named footwear wins over paws or hooves (a fox-person in boots).
    static func feet(_ look: String) -> Feet {
        func has(_ pattern: String) -> Bool { look.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(#"\b(boots?|booted|shoes?|shod|sandals?|slippers?|clogs?|moccasins?|sabatons?|footwear|sneakers?)\b"#) { return .worn }
        if has(#"\b(barefoot(ed)?|bare[- ]?(feet|foot|footed|soles?)|paws?|pawed|hoof|hooves|hoofed|talons?|webbed feet|clawed feet)\b"#) { return .bare }
        return .unnamed
    }

    /// The iPhone's character sheet canvas (multiples of 16), and the one used only when the player chose
    /// smaller pictures in Settings > Pictures, after a warning.
    static let sheetSize = (width: 1248, height: 832)
    static let smallerSheetSize = (width: 1152, height: 768)

    /// The reference sheet prompt when the character has a photo: the person in picture 1 becomes the character.
    static func sheetPrompt(name: String, look: String, style: String) -> String {
        let who = look.isEmpty ? "the character" : look       // no name: a name in the prompt gets painted as a label
        return styled(style, "Full-figure reference painting: turn the person in picture 1 into \(who). Keep their face shape, hair, skin tone and build, so they're clearly recognisable. \(sheetLayout(look: look))")
    }

    /// The style as the first sentence of a sheet prompt; nothing when it's empty (the PC adds it at the end).
    static func styled(_ style: String, _ body: String) -> String {
        style.isEmpty ? body : style.hasSuffix(".") ? "\(style) \(body)" : "\(style). \(body)"
    }

    /// What Claude is asked when it looks at the photo, to write the character's fixed look to match.
    static func describePrompt(name: String, currentLook: String, kind: String? = nil) -> String {
        var text = "This photo is the basis for \(name), a character in an illustrated story. Write \(name)'s fixed look for the picture model, as one line of comma-separated description: build, face shape, skin tone, hair (colour, length, style), eye colour if you can see it, and any distinctive features. Say only roughly how old they look (child, teenager, young adult, middle-aged, older). Never name or guess who the person is."
        if !currentLook.isEmpty {
            text += " Keep what the current look says about clothing, gear and role, and replace what it says about the body, face and hair with what the photo shows. Current look: \(currentLook)"
        }
        if let kind {
            text += " \(name) is one of the \(kind), a made-up people whose shared features (skin, eyes, anything not human) are described elsewhere. Take only individual things from the photo, such as face shape, hair and build, and never call them human."
        }
        return text + " Reply with only the look, at most 60 words."
    }

    /// Claude's reply as a look: one line, no quotes or label, not too long. Empty when it didn't give one.
    /// A look over the limit ends at its last whole phrase: cut at 500 characters, a player's photo look was saved
    /// ending "... at the hip, long knife on" and every sheet was painted from that broken phrase.
    static func cleanLook(_ reply: String) -> String {
        var s = reply.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        for label in ["Look:", "look:", "Fixed look:"] where s.hasPrefix(label) { s = String(s.dropFirst(label.count)) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"“” ").union(.whitespaces))
        guard s.count > maxLook else { return s }
        let cut = String(s.prefix(maxLook))
        let next = s[s.index(s.startIndex, offsetBy: maxLook)]
        // The cut already falls on a phrase break: the last phrase is whole.
        if ",;".contains(next) { return cut.trimmingCharacters(in: CharacterSet(charactersIn: ",; ")) }
        if next == ".", !(cut.last?.isNumber ?? false) { return cut.trimmingCharacters(in: .whitespaces) + "." }
        let chars = Array(cut)
        let breaks = chars.indices.filter { i in
            guard ",.;".contains(chars[i]) else { return false }
            // "5.5 ft": a point between digits is not a phrase break.
            return !(chars[i] == "." && i > 0 && i + 1 < chars.count && chars[i - 1].isNumber && chars[i + 1].isNumber)
        }
        if let end = breaks.last, end >= maxLook / 2 {
            let whole = String(chars[..<end]).trimmingCharacters(in: .whitespaces)
            return chars[end] == "." ? whole + "." : whole
        }
        // One long phrase: end at its last whole word, without a dangling joining word.
        guard let space = cut.lastIndex(where: \.isWhitespace) else { return cut }
        var words = cut[..<space].split(separator: " ")
        let joining: Set<String> = ["and", "with", "on", "in", "of", "at", "a", "an", "the", "or"]
        while let w = words.last, joining.contains(w.lowercased()) { words.removeLast() }
        return words.joined(separator: " ")
    }

    /// The longest look kept.
    static let maxLook = 500
}
