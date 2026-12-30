import Foundation

// Made-up peoples and species (KindRules). The player owns a kind's look: they can rewrite it in Looks and
// give it a picture of their own. Members' reference sheets are painted from the kind's look in words (not its
// picture: KindRules.memberSheetPrompt), so when the look changes, the host is asked whether to paint their sheets again.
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

    /// The player changed how a kind looks: the DM is told, members without a picture get their first sheet, and the
    /// host is asked before the others are painted again.
    func kindChanged(_ key: String) {
        guard let k = visualGuide.entry(key), k.kind == KindRules.kind else { return }
        let members = visualGuide.entries.filter { $0.species == key && $0.key != key }
        for m in members where m.referenceImage == nil {
            sheetsTried.remove(m.key)
            if pictures.canMakeSheets { pictures.queueSheet(m.key) }
        }
        if !members.isEmpty {
            addHostNote("The player set how the \(k.name) look: \(k.look). Every \(k.name) is painted with this. It's saved and locked. Describe only what's individual in each member's own look, with their own pick of each varying trait.")
        }
        offerRepaint(of: key)
    }

    // MARK: Painting a people again

    /// Everyone of a people with a painted sheet (nil: every character with one). A photo or a picture the host
    /// picked is no painted sheet.
    func membersToRepaint(of key: String?) -> [String] {
        visualGuide.entries.filter { e in
            guard e.sheet == true, e.referenceImage != nil else { return false }
            return key.map { e.species == $0 && e.key != $0 } ?? (e.kind == "character")
        }.map(\.key)
    }

    /// The people's line-up was painted from an earlier look. One the host approved stays.
    private func hasOldLineup(_ key: String) -> Bool {
        guard pictures.paintsPlates, let e = visualGuide.entry(key), e.kind == KindRules.kind, e.sheet != true,
              PlateRules.autoRole(for: e, guide: visualGuide.entries, world: world) == .lineup,
              let file = PlateRules.plate(.lineup, of: e)?.file, PlateRules.usable(.lineup, of: e) == nil else { return false }
        return !PictureMarks.guards(file, of: e) && !PictureMarks.guards(e.referenceImage, of: e)
            && !(e.referenceImage?.hasPrefix(Self.kindPicturePrefix) ?? false)
    }

    /// Asks the host whether a people's sheets are painted again. `differs`: the traits that now vary. One offer per
    /// people: a later change takes the place of the earlier one.
    func offerRepaint(of key: String, differs: [String] = []) {
        guard pictures.canMakeSheets, let k = visualGuide.entry(key), k.kind == KindRules.kind else { return }
        let members = membersToRepaint(of: key), lineup = hasOldLineup(key)
        repaintOffers.removeAll { $0.key == key }
        guard !members.isEmpty || lineup else { return }
        let title = differs.isEmpty ? "The look of \(k.name) has changed." : "\(k.name) now differ in \(differs.joined(separator: " and "))."
        repaintOffers.append(RepaintOffer(key: key, title: title, members: members.count, lineup: lineup))
    }

    /// The host said yes: whoever has a painted sheet now gets a new one to compare, and an old line-up is replaced.
    func repaint(_ offer: RepaintOffer) {
        if pictures.heldHere { notice = OnDeviceFeature.pictures.heldNotice; return }
        repaintOffers.removeAll { $0.key == offer.key }
        repaintAsDrafts((hasOldLineup(offer.key) ? [offer.key] : []) + membersToRepaint(of: offer.key))
    }

    /// Each new sheet is a draft: the old one stays in use until the host keeps the new one.
    func repaintAsDrafts(_ keys: [String]) {
        guard !keys.isEmpty else { return }
        for key in keys { pictures.repaintSheet(key) }
        tell("Painting \(keys.count) sheet\(keys.count == 1 ? "" : "s"), \(redrawEstimate(keys.count)).", opens: .painting)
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
