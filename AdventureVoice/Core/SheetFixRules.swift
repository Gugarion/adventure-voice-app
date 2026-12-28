import Foundation

/// Plain rules for fixing one or two details on a reference sheet that is otherwise right ("no tabard", "darker
/// skin") without painting it again from scratch, and for repaints the host asked for. No image code, so it's
/// under test.
///
/// How it works: the sheet itself is picture 1 of an edit, so everything the player didn't mention stays as it
/// was. Tested in ComfyUI with Qwen Image Edit 2511 (2026-12-06): tabard off, darker skin, brown boots, trousers
/// for a skirt, a red braid, one of two emblems taken off, a new emblem, a red gate on a place sheet, and a second
/// fix on a fixed sheet each changed only that part. What needed care: a change was left out of one view unless
/// the edit said every view; keeping "hair" in the list of things that stay blocked a hair change in one view;
/// "remove the lower emblem, keep the one on the chest" took both off, and a new emblem's colours spread to the
/// coat, unless the part was named by where it is and what it's on. So the player's words are first turned into
/// one precise edit by the asking model, which sees the sheet and its look. Some edits the model can't do
/// ("remove the moss" made brighter moss); the draft shows that before anything changes.
///
/// The result is a draft: the old sheet stays in use until the host keeps the new one, and the look is updated
/// at the same moment, so scenes and any later repaint keep the fix.
enum SheetFixRules {
    /// Drafts are kept beside the story's pictures under this prefix until the host decides. They stay on the
    /// host's phone (CloudRules.syncs) and become a normal "sheet-" file when kept.
    static let draftPrefix = "draft-sheet-"
    static func isDraftFile(_ name: String) -> Bool { name.hasPrefix(draftPrefix) }
    /// The list of drafts, in the story's folder; host-only too.
    static let draftsFile = "sheet-drafts.json"
    /// The longest a fix waits for the asking model before it goes with the player's own words.
    static let askSeconds: UInt64 = 20

    /// The edit sent to the picture model. `character`: a three-view character sheet; otherwise a place,
    /// vehicle or object sheet (a wide view and a detail view).
    static func prompt(edit: String, character: Bool) -> String {
        let edit = sentence(edit)
        if character {
            return "Edit picture 1, a character sheet showing the same person in three views (front, side profile and back): \(edit) Make this change in every view where that part shows. Everything the edit doesn't mention stays exactly as it is: the same poses, face, body, clothing, footwear, colours, lighting, plain grey background and painting style."
        }
        return "Edit picture 1, a reference sheet with a wide view and a closer detail view of the same place or thing: \(edit) Make this change in both views where that part shows. Everything the edit doesn't mention stays exactly as it is: the same layout, design, colours, lighting and painting style."
    }

    /// The edit for a sheet that shows a shared design whose look changed, used when the asking model can't
    /// help (no key, or no answer in time). Nil when the design can't show on this kind of entry. Without the
    /// garment named, the new design's colours can spread to the clothing (PC test); the host compares the draft.
    /// Design names never go in prompts (they get painted as words).
    static func designEdit(look: String, form: SharedDesignRules.Form, on: String?, entryKind: String) -> String? {
        guard SharedDesignRules.line(look: look, form: form, on: on, entryKind: entryKind) != nil else { return nil }
        let design = lowered(sentence(look))
        let place = SharedDesignRules.part(on) ?? SharedDesignRules.usualPlace(form, entryKind: entryKind)
        switch form {
        case .emblem:
            return "Change only the emblem on \(place) so it now shows \(design) It stays a flat picture at the same place and size, and everything around it keeps its own colours."
        case .clothing:
            return "Change only the clothing so they are now wearing \(design) Their face, hair, body and pose stay the same."
        case .building:
            return "Change only the style of the buildings: \(sentence(look)) The layout, the views, the sky and the ground stay the same."
        case .pattern:
            return "Change only the pattern on \(place) so it now shows \(design) Everything around it keeps its own colours."
        }
    }

    /// What the asking model is asked for a sheet that shows a shared design whose look changed. Its look
    /// stays as it is (the design is added to it in every prompt), so only the edit is used.
    static func designRequest(was: String, now: String, form: SharedDesignRules.Form, on: String?, entryKind: String) -> String {
        let place = SharedDesignRules.part(on) ?? SharedDesignRules.usualPlace(form, entryKind: entryKind)
        let what: String
        switch form {
        case .emblem: what = "The emblem on \(place)"
        case .clothing: what = "The clothing they wear"
        case .building: what = "The style of the buildings"
        case .pattern: what = "The pattern on \(place)"
        }
        func bare(_ t: String) -> String { lowered(t.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))) }
        return "\(what) changes from \(bare(was)) to \(bare(now)). Only that changes; keep the look as it is, and say in the edit what the things around it stay (their colours too)."
    }

    /// How a design change is listed on the draft.
    static func designChange(_ name: String) -> String { "New look for \(name)" }

    // MARK: The asking model

    /// What the asking model is told when the host asks for a fix: it sees the sheet, the look and the
    /// player's words, and writes the precise edit and the look with the fix in it.
    static let askerRules = "You help fix one detail on an illustrated reference sheet for a story's picture model. You see the sheet and read its written look and the player's request. Reply with JSON only: {\"edit\": \"...\", \"look\": \"...\"}. edit: one or two plain sentences telling an image editor exactly what to change, naming the part by where it is and what it looks like now (\"the gold lion emblem on the lower half of the tabard, below the belt\"), and what it becomes. Say what stays when the request keeps something similar (\"the emblem on the chest stays\"). Describe the result as what is there (\"clean bare grey stone\"), not only what goes, since naming a thing to remove can paint more of it. When the part shows in more than one view, say the change is in all of them (\"in all three views, the side profile in the middle too\"). Never use names of people or places, only what things look like. look: the same look rewritten so it agrees with the fix, changing as few words as possible and keeping its style and length. Say what is there, never what was removed (\"plain black shirt under the coat\", not \"no tabard\"), unless leaving it out would let a painter add it back. Never add personality or story."

    static func askerRequest(name: String, look: String, change: String, character: Bool) -> String {
        "The sheet shows \(name), \(character ? "a character, in three views" : "a place, vehicle or object, in a wide view and a detail view").\nWritten look: \(look.isEmpty ? "(none)" : look)\nThe player asks: \(change)"
    }

    /// The asking model's answer: the edit and the new look. A missing or empty edit falls back to the
    /// player's own words; a missing look keeps the old one (the host can still write it before keeping).
    static func parse(_ reply: String, change: String, look: String) -> (edit: String, look: String) {
        var edit = change.trimmingCharacters(in: .whitespacesAndNewlines)
        var newLook = look
        if let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
           let json = JSON.parse(Data(reply[start...end].utf8)) {
            if let e = json["edit"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !e.isEmpty { edit = e }
            if let l = json["look"]?.stringValue { let c = CharacterPhotoRules.cleanLook(l); if !c.isEmpty { newLook = c } }
        }
        return (edit, newLook)
    }

    // MARK: On the iPhone

    /// FLUX.2 klein edits less precisely than Qwen Edit. Tested in ComfyUI with the same model: from noise, with
    /// the sheet as its reference, the change showed in every view but the whole sheet was painted again (the
    /// coat and an emblem changed too); starting from the sheet itself kept the layout but changed only some
    /// views. So the iPhone paints the sheet again from the old one with the fix, as its other sheets, and the
    /// host is told that more than the detail can change there.
    static let phoneNote = "On this iPhone the whole sheet is painted again from the old one with your change, so other small things can differ too. Your PC changes only the detail."

    // MARK: Sizes

    /// The picture size for an edit: the source's shape at about `pixels`, in multiples of 16, so nothing is
    /// cropped or stretched.
    static func size(width: Int, height: Int, pixels: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (1280, 832) }
        let scale = (Double(pixels) / Double(width * height)).squareRoot()
        func r(_ v: Double) -> Int { max(16, Int((v / 16).rounded()) * 16) }
        return (r(Double(width) * scale), r(Double(height) * scale))
    }

    private static func lowered(_ s: String) -> String {
        guard let first = s.first, !(s.count > 1 && s.dropFirst().first?.isUppercase == true) else { return s }
        return first.lowercased() + s.dropFirst()
    }

    private static func sentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last else { return t }
        let first = t.prefix(1).uppercased() + t.dropFirst()
        return ".!?".contains(last) ? first : first + "."
    }
}

/// A new reference sheet waiting for the host's decision, kept with the story (sheet-drafts.json). The entry's
/// sheet in use doesn't change until the host keeps the draft.
struct SheetDraft: Codable, Hashable, Identifiable {
    var key: String
    var file: String                    // the new picture (SheetFixRules.draftPrefix)
    var base: String                    // the picture it was made from: the sheet in use or an earlier draft
    var edit: String? = nil             // the edit it was painted with; nil for a repaint from scratch
    var changes: [String] = []          // what the player asked, in order; empty for a repaint from scratch
    var look: String                    // the look to save with it
    var lookBefore: String              // the look when it was asked for, to notice a change meanwhile
    /// The sheet is due to be painted again (its look or the style changed while this one waited): once it's settled.
    var repaintAfter: Bool? = nil
    var id: String { key }
}
