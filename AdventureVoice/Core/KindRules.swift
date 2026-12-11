#if canImport(CoreGraphics)
import CoreGraphics
#endif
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

    /// A member's look with their kind's in front: "One of the Ashkin: <shared traits>. <their own look>".
    static func look(_ own: String, kindName: String?, kindLook: String?) -> String {
        guard let kindName, let kindLook = kindLook.map({ paintable($0, kindName: kindName) }), !kindLook.isEmpty else { return own }
        let shared = "One of the \(kindName): \(trimmedSentence(kindLook))"
        return own.isEmpty ? shared : "\(shared) \(own)"
    }

    /// A member's look without their kind's shared look in front (what `look` added), keeping their own look and
    /// anything after it (shared designs). With nothing of their own, the kind's look.
    static func ownLook(_ full: String, kindName: String, kindLook: String?) -> String {
        guard let kindLook = kindLook.map({ paintable($0, kindName: kindName) }), !kindLook.isEmpty else { return full }
        let shared = "One of the \(kindName): \(trimmedSentence(kindLook))"
        guard full.hasPrefix(shared) else { return full }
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
        "The look of \(names.joined(separator: ", ")) is locked and wasn't changed, so every member keeps matching. Describe only what's individual in each member's own look. If the story truly changes how the whole kind looks, tell the player; only they can change it, in Looks."
    }

    /// A member's reference sheet, painted from a head-and-shoulders crop of their kind's sheet (picture 1).
    /// Tested in ComfyUI: with the whole kind sheet as picture 1, every member came out a near-copy of it (a
    /// small one not small, an elder losing their staff and robes); the head alone, with this wording, keeps
    /// the species and lets the description set the rest.
    /// `look` is the member's own (`ownLook`): with the kind's shared look in front as well, the two descriptions
    /// fought (the kind's grey robes and white masks, the elder's own indigo robes and yellow mask) and the sheet
    /// showed two different characters, the kind in some views and the member in the others. With their own look
    /// only, all three views showed the member (PC test, Qwen Image Edit, 2026-12-09).
    /// `mustShow` is the kind's must-show line (DossierRules.mustShowLine). PC test 2026-12-09 (dz_T9): the head
    /// crop alone lost the kind (human ears and skin on both members); "long pointed ears" in words brought the
    /// ears but not the skin; the kind's whole set of marks in words carried them. Traits below the head (a tail)
    /// only ever come from it.
    /// `own` lists what this member has of their own beyond the description's wording: the kind's varying traits
    /// (KindCard.varies) and hair whenever their look names it. Picture 1 shows the kind picture's hair, and
    /// with it every member came out with that same hair and colouring; these are named as coming only from
    /// the description.
    static func memberSheetPrompt(look: String, kindName: String, style: String, mustShow: String? = nil, own: [String] = []) -> String {
        let trimmed = look.trimmingCharacters(in: .whitespacesAndNewlines)
        let who = trimmed.isEmpty ? "a character" : (trimmed.hasSuffix(".") ? String(trimmed.dropLast()) : trimmed)   // no name: it gets painted as a label
        let shown = mustShow.map { " " + $0 } ?? ""
        let keep = ["the head and face shape", "skin", "eyes", "hands"].filter { !own.contains($0) }
        let mine = own.isEmpty ? "" : " Their \(list(own)) are their own and come only from this description, never from picture 1."
        return "\(style). Full-figure reference painting of \(who). This character is one of the \(kindName), the same species as the being in picture 1: keep only the species traits from picture 1 (\(list(keep))). Everything else follows this description, not picture 1: height, build, posture, age, clothing, colours and anything carried.\(mine)\(shown) \(CharacterPhotoRules.sheetLayout(look: look))"
    }

    /// What a member has of their own (see memberSheetPrompt): the kind's varying traits, and hair when the
    /// member's look names it (a shaved head too: in a PC test the kind's long hair came back in one view).
    static func ownTraits(look: String, varies: [String]) -> [String] {
        var out = varies
        let l = look.lowercased()
        if ["hair", "bald", "shaved head", "shaven head"].contains(where: l.contains), !out.contains("hair") { out.append("hair") }
        return out
    }

    private static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items.last!
    }

    /// The side the head crop is scaled to before it's used as picture 1.
    static let headSide = 512

    /// The head and shoulders of the front view (the left third of a kind's sheet), in pixels from the top-left,
    /// as a square. `faces` are found faces, normalised with the origin bottom-left (as Vision reports them);
    /// a masked or strange face often isn't found, and then the top of the left third is used.
    static func headCrop(width: Int, height: Int, faces: [CGRect]) -> CGRect {
        let w = CGFloat(width), h = CGFloat(height)
        if let f = faces.filter({ $0.midX < 1.0 / 3 }).max(by: { $0.height < $1.height }) {
            let side = min(min(w, h), max(f.width * w, f.height * h) * 2.6).rounded()
            let cx = f.midX * w, cy = (1 - f.midY) * h + side * 0.15          // a little below: the shoulders
            let x = min(max(0, cx - side / 2), w - side), y = min(max(0, cy - side / 2), h - side)
            return CGRect(x: x.rounded(), y: y.rounded(), width: side, height: side)
        }
        let side = min(w / 3, h * 0.32).rounded()
        return CGRect(x: ((w / 3 - side) / 2).rounded(), y: 0, width: side, height: side)
    }

    /// A key for a kind the player names: lowercase words joined by dashes, plus "-people" so no character has it.
    static func key(for name: String) -> String {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return (words.isEmpty ? "kind" : words.joined(separator: "-")) + "-people"
    }

    /// Kinds first, so their sheets are painted before their members' (which are painted from them).
    static func sheetOrder(_ entries: [(key: String, kind: String)]) -> [String] {
        entries.filter { $0.kind == kind }.map(\.key) + entries.filter { $0.kind != kind }.map(\.key)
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
