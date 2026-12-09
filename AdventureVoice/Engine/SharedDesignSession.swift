import Foundation

// Shared designs (SharedDesignRules): a sigil, uniform, pattern or building style that several characters,
// peoples, places and vehicles show. The player can link any entry to a design in Looks, name a new one, and
// rewrite a design's look; the reference sheets that show it then get the new design by a fix, which the host
// compares before it's used (fixUsers in SheetFixes.swift).
extension GameSession {
    /// The player links an entry to a design, or says where on it the design shows (nil: its usual place).
    /// A painted sheet is painted again.
    func setDesign(_ designKey: String, on: String? = nil, for key: String) {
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
        addHostNote("The player says \(e.name) shows the shared design \(d.name) (design key \(d.key))\(on.map { " on: \($0)" } ?? " in its usual place"). Keep it in \(e.name)'s `shares` when you save the visual guide, and leave it out of their own look.")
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
        offerRedraw(key: key)                       // scenes painted with it can be painted again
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
            ? "The player added a shared design, \(name) (design key \(designKey), form \(form.rawValue)). When you next save the visual guide, write what it looks like in its look, by shape, colour and material, to match the story."
            : "The player added a shared design, \(name) (design key \(designKey), form \(form.rawValue)): \(look). Keep it exactly when you save the visual guide.")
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
        for u in users where u.sheet == true {
            sheetsTried.remove(u.key)
            staleSheets.insert(u.key)
            if pictures.canMakeSheets { pictures.queueSheet(u.key) }
        }
        addHostNote("The player deleted the shared design \(d.name) (design key \(d.key)). Leave it out of the visual guide and out of every entry's `shares`.")
    }

    /// After a design's form changed (it shows somewhere else now): every painted sheet that shows it is
    /// painted again, and the DM is told.
    func repaintUsers(of designKey: String) {
        guard let d = visualGuide.entry(designKey), d.kind == SharedDesignRules.kind else { return }
        let users = visualGuide.users(of: designKey)
        for u in users where u.sheet == true {
            sheetsTried.remove(u.key)
            staleSheets.insert(u.key)
            if pictures.canMakeSheets { pictures.queueSheet(u.key) }
        }
        addHostNote("The player set how \(d.name) looks (form \(SharedDesignRules.Form(d.form).rawValue)): \(d.look). Everything that shows it is painted with this. Keep it exactly when you save the visual guide.")
    }

    /// An entry's designs changed: save, and paint its sheet again (members of a kind show the kind's designs).
    private func sharesChanged(at i: Int) {
        store.saveVisualGuide(visualGuide, for: story)
        let e = visualGuide.entries[i]
        let affected = [e] + (e.kind == KindRules.kind ? visualGuide.entries.filter { $0.species == e.key && $0.key != e.key } : [])
        for a in affected where a.sheet == true || (a.referenceImage == nil && a.kind != SharedDesignRules.kind) {
            sheetsTried.remove(a.key)
            staleSheets.insert(a.key)
            if pictures.canMakeSheets { pictures.queueSheet(a.key) }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
