import Foundation

// Shared designs (SharedDesignRules): a sigil, uniform, pattern or building style that several characters,
// peoples, places and vehicles show. The player can link any entry to a design on its page, name a new one,
// and rewrite a design's look; the reference sheets that show it then get the new design by a fix, which the host
// compares before it's used (fixUsers in SheetFixes.swift).
extension GameSession {
    /// The player links an entry to a design, or says where on it the design shows (nil: its usual place).
    /// A painted sheet is painted again. An entry with no look (a house, a realm) keeps its designs in the world
    /// record, where everyone who belongs to it takes them on.
    func setDesign(_ designKey: String, on: String? = nil, for key: String) {
        guard let d = visualGuide.design(designKey), key != designKey else { return }
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else {
            guard let e = world.entry(key), !WorldRules.showsDesign(designKey, on: e) else { return }
            syncWorldDesigns()                      // a design just made has its entry now
            changeWorldDesigns { WorldRules.addDesign(designKey, to: key, in: $0) }
            return addHostNote("The player says \(e.name) shows the shared design \(d.name) (design key \(d.key)). It's saved as a link in the world record, and those who serve or belong to it are painted with it; leave it out of their own looks.")
        }
        let on = on?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        var list = visualGuide.entries[i].shares ?? []
        let use = SharedUse(key: designKey, on: on)
        if let at = list.firstIndex(where: { $0.key == designKey }) {
            guard list[at] != use else { return }
            list[at] = use
        } else {
            list.append(use)
        }
        visualGuide.entries[i].shares = list
        sharesChanged(at: i)
        let e = visualGuide.entries[i]
        addHostNote("The player says \(e.name) shows the shared design \(d.name) (design key \(d.key))\(on.map { " on: \($0)" } ?? " in its usual place"). It's saved; leave it out of their own look.")
    }

    /// What shows a design, as far as the host may see: looks, then world entries of their own (a house's banner).
    func designUsers(_ designKey: String) -> (looks: [VisualEntry], entries: [WorldEntry]) {
        let visible = Set(hostLooks.map(\.key)), seen = Set(hostWorldView.map(\.id))
        let looks = visualGuide.users(of: designKey).filter { visible.contains($0.key) }
        let listed = Set(looks.compactMap { NamePages.entry(for: $0, in: world)?.id })
        return (looks, world.entries.filter {
            seen.contains($0.id) && !listed.contains($0.id) && WorldRules.showsDesign(designKey, on: $0)
        })
    }

    /// The player takes a design off an entry: off its look and off its world entry.
    func removeDesign(_ designKey: String, from key: String) {
        let i = visualGuide.entries.firstIndex { $0.key == key }
        let known = i.map { NamePages.entry(for: visualGuide.entries[$0], in: world) } ?? world.entry(key)
        let list = i.flatMap { visualGuide.entries[$0].shares } ?? []
        let onLook = list.contains { $0.key == designKey }
        guard onLook || known.map({ WorldRules.showsDesign(designKey, on: $0) }) == true else { return }
        if let i, onLook {
            let kept = list.filter { $0.key != designKey }
            visualGuide.entries[i].shares = kept.isEmpty ? nil : kept
            sharesChanged(at: i)
        }
        if let known { changeWorldDesigns { WorldRules.dropDesigns([designKey], from: known.id, in: $0) } }
        let name = visualGuide.entry(designKey)?.name ?? designKey
        addHostNote("The player says \(i.map { visualGuide.entries[$0].name } ?? known?.name ?? key) no longer shows \(name). It's saved.")
        if i != nil { offerRedraw(key: key) }       // scenes painted with it can be painted again
    }

    /// A new design the player made: its name, what it is and how it looks, shown on `key` if they made it from
    /// a look. If they left the look empty, the DM writes it on its next save.
    func newDesign(named name: String, form: SharedDesignRules.Form, look: String, for key: String?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let look = look.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var designKey = SharedDesignRules.key(for: name)
        while visualGuide.entry(designKey) != nil { designKey += "-2" }
        visualGuide.entries.append(VisualEntry(key: designKey, kind: SharedDesignRules.kind, name: name, look: look, form: form.rawValue))
        store.saveVisualGuide(visualGuide, for: story)
        addHostNote(look.isEmpty
            ? "The player added a shared design, \(name) (design key \(designKey), form \(form.rawValue)). Write what it looks like with save_looks, by shape, colour and material, to match the story."
            : "The player added a shared design, \(name) (design key \(designKey), form \(form.rawValue)): \(look). It's saved and locked.")
        if let key { setDesign(designKey, for: key) }
    }

    /// The player says what a design is (an emblem, clothing, a building style or a pattern).
    func setDesignForm(_ form: SharedDesignRules.Form, for designKey: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == designKey }),
              visualGuide.entries[i].kind == SharedDesignRules.kind, SharedDesignRules.Form(visualGuide.entries[i].form) != form else { return }
        visualGuide.entries[i].form = form.rawValue
        store.saveVisualGuide(visualGuide, for: story)
        repaintUsers(of: designKey)
    }

    /// The player deletes a design: it comes off everything that showed it (earlier looks too), and their
    /// painted sheets are painted again without it.
    func deleteDesign(_ designKey: String) {
        guard let d = visualGuide.entry(designKey), d.kind == SharedDesignRules.kind else { return }
        let users = visualGuide.users(of: designKey)
        changeWorldDesigns { WorldRules.deleteDesign(designKey, in: $0) }     // first, while it can tell who showed it
        for i in visualGuide.entries.indices {
            visualGuide.entries[i].shares = visualGuide.entries[i].shares.flatMap { list in
                let kept = list.filter { $0.key != designKey }
                return kept.isEmpty ? nil : kept
            }
            visualGuide.entries[i].anchorShares = visualGuide.entries[i].anchorShares.flatMap { list in
                let kept = list.filter { $0.key != designKey }
                return kept.isEmpty ? nil : kept
            }
            visualGuide.entries[i].layers = visualGuide.entries[i].layers?.map { layer in
                var layer = layer
                layer.shares = layer.shares.map { $0.filter { $0.key != designKey } }
                return layer
            }
        }
        visualGuide.entries.removeAll { $0.key == designKey }
        lookTips[designKey] = nil
        store.saveVisualGuide(visualGuide, for: story)
        paintSheetsAgain(users.filter { $0.sheet == true })
        addHostNote("The player deleted the shared design \(d.name) (design key \(d.key)). It's gone from the guide and from every entry's `shares`.")
    }

    /// After a design's form changed (it shows somewhere else now): every painted sheet that shows it is
    /// painted again, and the DM is told.
    func repaintUsers(of designKey: String) {
        guard let d = visualGuide.entry(designKey), d.kind == SharedDesignRules.kind else { return }
        paintSheetsAgain(visualGuide.users(of: designKey).filter { $0.sheet == true })
        addHostNote("The player set how \(d.name) looks (form \(SharedDesignRules.Form(d.form).rawValue)): \(d.look). Everything that shows it is painted with this. It's saved and locked.")
    }

    /// An entry's designs changed: save, tell the world record (those who serve it take them on), and paint its sheet
    /// again (members of a kind show the kind's designs).
    private func sharesChanged(at i: Int) {
        store.saveVisualGuide(visualGuide, for: story)
        changeWorldDesigns(designsSynced)
        let e = visualGuide.entries[i]
        let affected = [e] + (e.kind == KindRules.kind ? visualGuide.entries.filter { $0.species == e.key && $0.key != e.key } : [])
        paintSheetsAgain(affected.filter { $0.sheet == true || ($0.referenceImage == nil && $0.kind != SharedDesignRules.kind) })
    }

    /// Their reference sheets no longer match what they show.
    func paintSheetsAgain(_ entries: [VisualEntry]) {
        for e in entries {
            sheetsTried.remove(e.key)
            staleSheets.insert(e.key)
            if pictures.canMakeSheets { pictures.queueSheet(e.key) }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
