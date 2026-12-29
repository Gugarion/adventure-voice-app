#if canImport(AdventureCore)
@testable import AdventureCore
#endif

extension VisualEntry {
    /// The same entry with other lines, or none.
    func with(traits: [LookTrait]) -> VisualEntry {
        VisualEntry(key: key, kind: kind, name: name, referenceImage: referenceImage, voice: voice, sheet: sheet, photo: photo,
                    species: species, face: face, shares: shares, form: form, traits: traits, firstMet: firstMet, born: born,
                    bornBy: bornBy, layers: layers, card: card, wornBy: wornBy, setting: setting, plates: plates,
                    ageHidden: ageHidden, wasChild: wasChild, approved: approved)
    }

    /// Another look, as if it had been written so from the start.
    mutating func reword(_ look: String) { self = with(traits: [LookTrait(key: LookFacts.prose, text: look)]) }

    /// As save_looks does it for a new character.
    func saved(clock: StoryClock? = nil) -> VisualEntry {
        var e = with(traits: [])
        e.write(traits, clock: clock)
        return e
    }

    func value(_ key: String) -> String? { line(key)?.text }
}

extension [LookTrait] {
    init(_ traits: [String: String], by: LookBy? = nil) {
        self = traits.sorted { $0.key < $1.key }.map { LookTrait(key: $0.key, text: $0.value, by: by) }
    }
}
