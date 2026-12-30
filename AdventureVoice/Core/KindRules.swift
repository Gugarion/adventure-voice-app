import Foundation

/// Made-up peoples, species and creatures ("kinds") stay the same in every picture. Each kind is one entry in
/// the visual guide with a locked look of what all its members share; every character of that kind points to
/// it, and the kind's look goes into every picture of them, ahead of their own look. Without this, each
/// member's look was written on its own, and a non-human people drifted to human from one character to the
/// next. Plain rules, so they're under test.
enum KindRules {
    /// The visual guide entry kind for a people, species or creature type.
    static let kind = "species"

    /// A kind's words as the painter gets them. Every word is drawn, so two kinds of words go:
    /// - what members lack ("no tusks, scales or wings"), which brings the very things it rules out;
    /// - for a human kind, ears that are just human ("round ears"): FLUX.2 klein drew them as big round animal
    ///   ears on the Humans sheet, and every human member painted from its head copied them (build 57).
    /// The stored look and must-show traits keep their words; only the picture prompts change.
    static func paintable(_ text: String, kindName: String) -> String {
        var t = text
        func cut(_ pattern: String) {
            t = t.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        cut(#"(?:^|,\s*|\s+)(?:and\s+)?(?:with\s+)?(?:no|without)\s+[^.;]*"#)
        if isHuman(kindName) {
            cut(#"(?:^|,\s*|\s+)(?:and\s+)?(?:with\s+)?(?:(?:round|rounded|ordinary|normal|human)[ -]+)+ears\b"#)
        }
        t = t.replacingOccurrences(of: #"\s*,\s*(?=[.;]|$)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?:^|(?<=[.;]))\s*[.;]"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",")))
    }

    /// A kind's own look for its pictures: `paintable`, and for a human kind whose look names no clothes, one
    /// plain outfit. Left to invent clothes, FLUX.2 klein dressed the Humans sheet in a busy costume that
    /// changed colour between the views (2 of 3); this outfit stayed the same in 3 of 3 (PC test, 2026-12-11).
    static func ownSheetLook(_ look: String, kindName: String) -> String {
        let t = paintable(look, kindName: kindName)
        guard isHuman(kindName), t.range(of: clothes, options: [.regularExpression, .caseInsensitive]) == nil else { return t }
        let end = t.isEmpty || t.hasSuffix(".") ? "" : "."
        return (t + end + " Dressed in one simple everyday outfit: a plain shirt, a plain jerkin and plain trousers.")
            .trimmingCharacters(in: .whitespaces)
    }

    private static let clothes = #"\b(?:cloth\w*|clad|dressed|wear\w*|garb|attire|outfit\w*|shirts?|tunics?|robes?|dress(?:es)?|gowns?|coats?|cloaks?|capes?|armou?r\w*|jerkins?|vests?|trousers|breeches|skirts?|kilts?|wool\w*|linen|leather|silk\w*|furs?|uniforms?|livery)\b"#

    /// A kind that is plain humans ("Humans", "Northern Humans", "Humans of the Vale", "Humankind"), whose ears and
    /// faces need no words. One word may go in front ("Lowland Humans") but not "half"; "Men" counts only alone.
    static func isHuman(_ kindName: String) -> Bool {
        kindName.range(of: #"^\s*(?:the\s+)?(?:(?:(?!half\b)[\p{L}'-]+\s+)?(?:humans?|humankind|human\s*folk)|mankind|men)(?:\s+of\s+.+)?\s*$"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A member's look with their kind's in front: "One of the Ashkin: <shared traits>. <their own look>". The
    /// kind's words go in as `sharedWords`, so a kind look the DM began with its own name ("Ashkin: tall, ...")
    /// doesn't read "One of the Ashkin: Ashkin: tall" in scenes.
    static func look(_ own: String, kindName: String?, kindLook: String?) -> String {
        guard let kindName else { return own }
        let words = sharedWords(kindLook, kindName: kindName)
        guard !words.isEmpty else { return own }
        let shared = "One of the \(kindName): \(words)."
        return own.isEmpty ? shared : "\(shared) \(own)"
    }

    /// A member's look without their kind's shared look in front (what `look` added), keeping their own look and
    /// anything after it (shared designs). With nothing of their own, the kind's look. Also takes off the front
    /// that builds before `sharedWords` wrote ("One of the Ashkin: Ashkin: tall."), which queued jobs may still hold.
    static func ownLook(_ full: String, kindName: String, kindLook: String?) -> String {
        guard let kindLook = kindLook.map({ paintable($0, kindName: kindName) }), !kindLook.isEmpty else { return full }
        let words = sharedWords(kindLook, kindName: kindName)
        let fronts = (words.isEmpty ? [] : ["One of the \(kindName): \(words)."]) + ["One of the \(kindName): \(trimmedSentence(kindLook))"]
        guard let shared = fronts.first(where: { full.hasPrefix($0) }) else { return full }
        let own = full.dropFirst(shared.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? kindLook : own
    }

    /// Whether the DM tried to change a kind's look that's already written. Wording only (spaces, case, a final
    /// full stop) isn't a change.
    static func isLockedChange(old: String?, new: String) -> Bool {
        guard let old, !old.isEmpty else { return false }
        return normalized(old) != normalized(new)
    }

    /// What the DM is told when a kind's look stayed as it was.
    static func lockedNote(_ names: [String]) -> String {
        "The shared look of \(names.joined(separator: ", ")) is saved and wasn't changed. If one detail differs between members, send it in `settle`. If it isn't clear whether all of them have it, ask one short question in [brackets]. Never send the player to Looks. Only the host redesigns a people."
    }

    /// What the DM is told when details left a kind's shared words.
    static func movedNote(_ name: String, _ traits: [String]) -> String {
        let one = traits.count == 1
        return "\(name): \(traits.joined(separator: " and ")) now \(one ? "differs" : "differ") between members, so \(one ? "it is" : "they are") no longer in the shared look. Give each member their own."
    }

    /// A member's reference sheet, from words only: their own look, then their kind's shared look, then the marks
    /// every member shows (`mustShow`, DossierRules.mustShowLine). No kind picture goes with it: with the head of
    /// the kind's sheet as picture 1, the painter copied that one person's face, sex and hair onto the members
    /// (0 of 3 right on Qwen Image Edit). From these words the members came out as themselves with their kind's
    /// marks on Qwen Image Edit and on FLUX.2 klein (PC regression run, 2026-12-13).
    /// `look` is the member's own (`ownLook`) and leads, so the sheet shows them and not a typical member.
    static func memberSheetPrompt(look: String, kindName: String, kindLook: String?, style: String, mustShow: String? = nil, facts: AdultLooks.Facts? = nil) -> String {
        let trimmed = look.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = sharedWords(kindLook, kindName: kindName)
        // With nothing of their own, `ownLook` gives the kind's look: say it once, in the kind's sentence.
        let nothingOwn = trimmed.isEmpty || (!kind.isEmpty && sharedWords(trimmed, kindName: kindName) == kind)
        let who = nothingOwn ? "a character" : (trimmed.hasSuffix(".") ? String(trimmed.dropLast()) : trimmed)   // no name: it gets painted as a label
        let sentence = kind.isEmpty ? "This character is one of the \(kindName)." : "This character is one of the \(kindName): \(kind)."
        let shown = mustShow.map { " " + $0 } ?? ""
        // Feet are judged on everything the sheet says, so a hooved kind isn't given "plain closed boots".
        let all = [trimmed, kind, mustShow ?? ""].joined(separator: " ")
        return CharacterPhotoRules.styled(style, "Full-figure reference painting of \(who). \(sentence)\(shown) \(CharacterPhotoRules.sheetLayout(look: all, facts: facts))")
    }

    /// A kind's look as one clause after "one of the <kind>:": `paintable`, without the kind's name in front
    /// (the DM often writes "Ashkin: tall, ...") and without the closing full stop.
    static func sharedWords(_ kindLook: String?, kindName: String) -> String {
        var t = paintable(kindLook ?? "", kindName: kindName).trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix(kindName.lowercased() + ":") {
            t = String(t.dropFirst(kindName.count + 1)).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",;:")))
        }
        while t.hasSuffix(".") { t.removeLast() }
        return t
    }

    /// A key for a kind the player names: lowercase words joined by dashes, plus "-people" so no character has it.
    static func key(for name: String) -> String {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return (words.isEmpty ? "kind" : words.joined(separator: "-")) + "-people"
    }

    private static func trimmedSentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasSuffix(".") ? t : t + "."
    }

    private static func normalized(_ s: String) -> String {
        var t = s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while t.hasSuffix(".") { t.removeLast() }
        return t
    }
}
