import Foundation

/// A look an older story kept from before a change in the story (chapter-based "earlier looks"). Only read.
struct LegacyLookEra: Codable, Hashable {
    var from: Int
    var look: String
    var referenceImage: String? = nil
    var sheet: Bool? = nil
    var why: String? = nil
    var shares: [SharedUse]? = nil
}

/// Older stories kept a current look plus whole earlier looks by chapter. They become the dossier: the first
/// look is the anchor (with its sheet and designs), and each later look a restated layer from its chapter, with
/// its own sheet. Nothing else changes, so every picture paints as before; "Bring this story up to date" later
/// splits restated looks into traits and real changes.
enum DossierMigration {
    static func migrate(_ e: VisualEntry) -> VisualEntry {
        guard let earlier = e.earlier, !earlier.isEmpty, let since = e.since else {
            var out = e
            out.since = nil
            out.earlier = nil
            return out
        }
        var out = e
        let first = earlier[0]
        out.look = first.look
        out.referenceImage = first.referenceImage
        out.sheet = first.sheet
        out.anchorShares = first.shares
        out.firstMet = out.firstMet ?? StoryMoment(chapter: max(1, first.from))
        var layers = out.layers ?? []
        let later = Array(earlier.dropFirst()).map { (from: $0.from, look: $0.look, ref: $0.referenceImage, shares: $0.shares) }
            + [(from: since, look: e.look, ref: e.referenceImage, shares: e.shares)]
        for (i, era) in later.enumerated() {
            // What changed after a look is kept with that look; it names the change into the next one.
            let why = (i == 0 ? first.why : earlier[i].why) ?? "Look from chapter \(era.from)"
            var l = LookLayer(id: DossierRules.uniqueID(DossierRules.slug(why), in: layers), label: why, type: .other,
                              start: StoryMoment(chapter: era.from), lasts: .permanent, paint: .restated, text: era.look)
            l.sheet = era.ref
            if i < later.count - 1 { l.shares = era.shares }      // the newest look's designs stay the entry's own
            layers.append(l)
        }
        out.layers = layers
        out.since = nil
        out.earlier = nil
        return out
    }

    /// Whether a guide still holds older looks to move over.
    static func needed(_ g: VisualGuide) -> Bool { g.entries.contains { $0.earlier != nil || $0.since != nil } }
}
