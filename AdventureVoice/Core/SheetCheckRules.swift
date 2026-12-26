import Foundation

/// The check of a finished character sheet by a vision model on the player's PC (tools/pc-helper/checker.py): what it's
/// told the sheet should show, and how its answers are read. What happens to a faulty sheet is in PictureCheckRules.
enum SheetCheckRules {
    /// How often the phone asks for the answer, every three seconds: up to ten minutes.
    static let questions = 200

    /// What the sheet was asked to show, as far as the character's page tells: an adult's sex, their ears, and a weapon
    /// that shoots when it's the only kind named.
    static func wants(look: String, facts: AdultLooks.Facts) -> [String: String] {
        var out: [String: String] = [:]
        let words = look.lowercased()
        func says(_ pattern: String) -> Bool { words.range(of: "\\b(\(pattern))\\b", options: .regularExpression) != nil }
        if facts.stage == .adult, let sex = facts.sex { out["sex"] = sex == .female ? "woman" : "man" }
        // What they are, not what they wear: "a human woman in an elven cloak".
        if says("(half-)?elf(?![-'’])|(elven|elvish) (\\w+ )?(\(AdultLooks.grownPerson)|lady|archer|ranger|warrior|knight|mage|priest|priestess|hunter)|pointed ears") {
            out["ears"] = "pointed"
        } else if says("human (man|woman)") {
            out["ears"] = "round"
        }
        let weapons = [("crossbow", "crossbow"), ("bow", "bow|longbow|shortbow"), ("gun", "rifle|shotgun|musket|pistol|revolver|gun")]
            .filter { says($0.1) }
        // "A red bow in her hair", "a bow tie": a bow is a weapon when it's carried like one.
        let carried = "longbow|shortbow|quiver|arrows?|(hunting|recurve|war|yew|elven|carved) bow(?! tie)"
            + "|(carries|carrying|holds|holding|wields|wielding|armed with|draws|drawing) (an?|his|her|their|the) (\\w+ ){0,2}bow(?! tie| in (his|her|their) hair)"
            + "|bow (slung )?(on|over|across|in|at) (his|her|their|one|the) (back|shoulders?|hands?|side)"
        if weapons.count == 1, weapons[0].0 != "bow" || says(carried) { out["ranged"] = weapons[0].0 }
        return out
    }

    enum Answer: Equatable {
        case notYet, unchecked
        case faults([String])
    }

    static func answer(_ j: JSON?) -> Answer {
        switch j?["state"]?.stringValue {
        case "waiting", "checking": return .notYet
        case "done": return .faults(j?["faults"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        default: return .unchecked
        }
    }

    /// What Settings says when the PC can't do the check; nil when it can, or when nothing is known.
    static func missing(_ state: String?) -> String? {
        switch state {
        case "no ollama": return "Your PC needs Ollama for this check. Until then sheets are used unchecked."
        case "no model": return "Your PC needs the model for this check: ollama pull gemma4:12b (8 GB). Until then sheets are used unchecked."
        case "old": return "The helper on your PC is from before this check. Update it to use it."
        default: return nil
        }
    }
}
