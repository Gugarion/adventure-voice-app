import Foundation

/// Made-up peoples, species and creatures ("kinds") stay the same in every picture. Each kind is one entry in
/// the visual guide with a locked look of what all its members share; every character of that kind points to
/// it, and the kind's look goes into every picture of them, ahead of their own look. Without this, each
/// member's look was written on its own, and a non-human people drifted to human from one character to the
/// next. Plain rules, so they're under test.
enum KindRules {
    /// The visual guide entry kind for a people, species or creature type.
    static let kind = "species"

    /// A member's look with their kind's in front: "One of the Ashkin: <shared traits>. <their own look>".
    static func look(_ own: String, kindName: String?, kindLook: String?) -> String {
        guard let kindName, let kindLook, !kindLook.isEmpty else { return own }
        let shared = "One of the \(kindName): \(trimmedSentence(kindLook))"
        return own.isEmpty ? shared : "\(shared) \(own)"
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

    /// A member's reference sheet painted from their kind's sheet (picture 1), so they share its features.
    static func memberSheetPrompt(name: String, look: String, kindName: String, style: String) -> String {
        let who = look.isEmpty ? name : "\(name), \(look)"
        return "\(style). Character sheet: \(who). The same kind of being as in picture 1, one of the \(kindName): the same skin, face structure, eyes, build and distinctive features as picture 1, but a different individual as described. \(CharacterPhotoRules.sheetLayout)"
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
