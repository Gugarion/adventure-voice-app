import Foundation

// Shared designs (SharedDesignRules): a sigil, uniform, pattern or building style that several characters,
// peoples, places and vehicles show. The player can link any entry to a design in Looks, name a new one, and
// rewrite a design's look; the reference sheets that show it are then painted again.
extension GameSession {
    /// The player links an entry to a design (or changes where it shows). A painted sheet is painted again.
    func setDesign(_ designKey: String, on: String?, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }), key != designKey,
              let d = visualGuide.entry(designKey), d.kind == SharedDesignRules.kind else { return }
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
        addHostNote("The player says \(e.name) shows the shared design \(d.name) (design key \(d.key))\(on.map { " on: \($0)" } ?? ""). Keep it in \(e.name)'s `shares` when you save the visual guide, and leave it out of their own look.")
    }

    /// The player takes a design off an entry.
    func removeDesign(_ designKey: String, from key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }),
              var list = visualGuide.entries[i].shares, list.contains(where: { $0.key == designKey }) else { return }
        list.removeAll { $0.key == designKey }
        visualGuide.entries[i].shares = list.isEmpty ? nil : list
        sharesChanged(at: i)
        let e = visualGuide.entries[i]
        let name = visualGuide.entry(designKey)?.name ?? designKey
        addHostNote("The player says \(e.name) no longer shows \(name). Leave it out of \(e.name)'s `shares` when you save the visual guide.")
    }

    /// A new design the player names, shown on this entry. Its look is written next (by the player in Looks,
    /// or by the DM on its next save).
    func newDesign(named name: String, on: String?, for key: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var designKey = SharedDesignRules.key(for: name)
        while visualGuide.entry(designKey) != nil { designKey += "-2" }
        visualGuide.entries.append(VisualEntry(key: designKey, kind: SharedDesignRules.kind, name: name, look: ""))
        store.saveVisualGuide(visualGuide, for: story)
        addHostNote("The player added a shared design, \(name) (design key \(designKey)). When you next save the visual guide, write what it looks like in its look, by shape, colour and material, to match the story, unless the player already has.")
        setDesign(designKey, on: on, for: key)
    }

    /// The player deletes a design: it comes off everything that showed it (earlier looks too), and their
    /// painted sheets are painted again without it.
    func deleteDesign(_ designKey: String) {
        guard let d = visualGuide.entry(designKey), d.kind == SharedDesignRules.kind else { return }
        let users = visualGuide.users(of: designKey)
        for i in visualGuide.entries.indices {
            visualGuide.entries[i].shares = visualGuide.entries[i].shares.flatMap { list in
                let kept = list.filter { $0.key != designKey }
                return kept.isEmpty ? nil : kept
            }
            visualGuide.entries[i].earlier = visualGuide.entries[i].earlier?.map { era in
                var era = era
                era.shares = era.shares.flatMap { list in
                    let kept = list.filter { $0.key != designKey }
                    return kept.isEmpty ? nil : kept
                }
                return era
            }
        }
        visualGuide.entries.removeAll { $0.key == designKey }
        lookTips[designKey] = nil
        store.saveVisualGuide(visualGuide, for: story)
        for u in users where u.sheet == true {
            sheetsTried.remove(u.key)
            staleSheets.insert(u.key)
            if canMakeSheets { queueSheet(u.key) }
        }
        addHostNote("The player deleted the shared design \(d.name) (design key \(d.key)). Leave it out of the visual guide and out of every entry's `shares`.")
    }

    /// After a design's look changed: every painted sheet that shows it is painted again, and the DM is told.
    func repaintUsers(of designKey: String) {
        guard let d = visualGuide.entry(designKey), d.kind == SharedDesignRules.kind else { return }
        let users = visualGuide.users(of: designKey)
        for u in users where u.sheet == true {
            sheetsTried.remove(u.key)
            staleSheets.insert(u.key)
            if canMakeSheets { queueSheet(u.key) }
        }
        addHostNote("The player set how \(d.name) looks: \(d.look). Everything that shows it is painted with this. Keep it exactly when you save the visual guide.")
    }

    /// An entry's designs changed: save, and paint its sheet again (members of a kind show the kind's designs).
    private func sharesChanged(at i: Int) {
        store.saveVisualGuide(visualGuide, for: story)
        let e = visualGuide.entries[i]
        let affected = [e] + (e.kind == KindRules.kind ? visualGuide.entries.filter { $0.species == e.key && $0.key != e.key } : [])
        for a in affected where a.sheet == true || (a.referenceImage == nil && a.kind != SharedDesignRules.kind) {
            sheetsTried.remove(a.key)
            staleSheets.insert(a.key)
            if canMakeSheets { queueSheet(a.key) }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
