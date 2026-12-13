import Foundation

// Made-up peoples and species (KindRules). The player owns a kind's look: they can rewrite it in Looks and
// give it a picture of their own. Members' reference sheets are painted from the kind's look in words (not its
// picture: KindRules.memberSheetPrompt), so when the look changes, the members' painted sheets are painted again.
extension GameSession {
    /// File names of pictures the player gave a kind (kept with the story, deleted when replaced).
    static let kindPicturePrefix = "kind-"

    /// A picture from the player for a kind: it becomes the kind's reference. Members keep their sheets: they're
    /// painted from the kind's look, not its picture.
    func setKindPicture(_ jpeg: Data, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        let file = Self.kindPicturePrefix + UUID().uuidString + ".jpg"
        let url = store.imageURL(file, story: story)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try jpeg.write(to: url, options: .atomic) } catch {
            self.error = "Couldn't keep that picture: \(error.localizedDescription)"
            return
        }
        deleteKindPicture(visualGuide.entries[i].referenceImage)
        visualGuide.entries[i].referenceImage = file
        visualGuide.entries[i].sheet = false
        staleSheets.remove(key)
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// Deletes a picture the player gave a kind, when it's replaced.
    func deleteKindPicture(_ file: String?) {
        guard let file, file.hasPrefix(Self.kindPicturePrefix) else { return }
        try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
    }

    /// The members of a kind whose sheets were painted get new ones, from the kind's current look.
    func repaintMembers(of key: String) {
        guard visualGuide.entry(key)?.kind == KindRules.kind else { return }
        let members = visualGuide.entries.filter { $0.species == key && $0.key != key }
        for m in members where m.sheet == true || m.referenceImage == nil {
            sheetsTried.remove(m.key)
            staleSheets.insert(m.key)
            if pictures.canMakeSheets { pictures.queueSheet(m.key) }
        }
        if !members.isEmpty, let k = visualGuide.entry(key) {
            addHostNote("The player set how the \(k.name) look: \(k.look). Every \(k.name) is painted with this. It's saved and locked. Describe only what's individual in each member's own look, with their own pick of each varying trait.")
        }
    }
}

extension GameSession {
    /// The player ties a character to a kind (or unties it with nil). A painted sheet is painted again.
    func setKind(_ kindKey: String?, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }), visualGuide.entries[i].species != kindKey else { return }
        visualGuide.entries[i].species = kindKey
        let e = visualGuide.entries[i]
        store.saveVisualGuide(visualGuide, for: story)
        if e.sheet == true || e.referenceImage == nil {
            sheetsTried.remove(key)
            staleSheets.insert(key)
            if pictures.canMakeSheets { pictures.queueSheet(key) }
        }
        let kind = kindKey.flatMap { visualGuide.entry($0) }
        addHostNote(kind.map { "The player made \(e.name) one of the \($0.name) (species key \($0.key)). It's saved." }
                    ?? "The player says \(e.name) isn't one of a made-up kind. Leave their `species` out.")
    }

    /// A new people or species the player names, with this character as its first member. Its look is
    /// written next (by the player in Looks, or by the DM on its next save).
    func newKind(named name: String, for key: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var kindKey = KindRules.key(for: name)
        while visualGuide.entry(kindKey) != nil { kindKey += "-2" }
        visualGuide.entries.append(VisualEntry(key: kindKey, kind: KindRules.kind, name: name, look: ""))
        store.saveVisualGuide(visualGuide, for: story)
        addHostNote("The player added a made-up kind, \(name) (species key \(kindKey)). Write what every \(name) shares in its look, with its must_show, varies and source, with save_looks to match the story, unless the player already has.")
        setKind(kindKey, for: key)
    }
}
