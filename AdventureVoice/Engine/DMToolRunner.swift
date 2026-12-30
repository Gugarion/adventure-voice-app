import Foundation

/// Runs the tools the DM calls during a turn. The rules live in DMToolRules (unit-tested); this applies them
/// to the open story. Every change is saved straight away; if the turn then fails, GameSession puts the
/// story back from the snapshot it took before the turn.
extension GameSession {
    func runTool(_ call: DMToolCall, invalid: Set<String>, truncated: Bool) -> DMToolResult {
        let id = call.id
        let input = call.input
        func result(_ text: String, error: Bool = false) -> DMToolResult { DMToolRules.result(id: id, text, error: error) }
        if truncated || invalid.contains(id) {
            return result("The input was cut off or wasn't valid JSON, so nothing was saved. Send it again in full.", error: true)
        }
        switch call.name {
        case "save_bible":
            guard let list = input["sections"]?.arrayValue else { return result(NotesSections.missingList.text, error: true) }
            let title = input["title"]?.stringValue?.trimmingCharacters(in: .whitespaces) ?? ""
            let summary = input["universe_summary"]?.stringValue ?? ""
            let complete = input["chapter_complete"]?.boolValue == true
            let old = store.bible(for: story)
            var report = "Saved. The bible is unchanged."
            if !list.isEmpty || NotesSections.isEmpty(old) {
                switch NotesSections.save(list, into: old, firstNeedsVault: true) {
                case .failure(let refusal): return result(refusal.text, error: true)
                case .success(let saved):
                    store.saveBible(saved.text, for: story)
                    report = saved.report
                }
            } else if !complete, title.isEmpty, summary.isEmpty {
                return result(NotesSections.nothingSent.text, error: true)
            }
            updateStory { s in
                if complete { s.chapterComplete = true }
                if !summary.isEmpty { s.universeSummary = summary }
                if !title.isEmpty, s.title == "New adventure" { s.title = title }
            }
            return result(report)

        case LookTools.saveLooks:
            guard let raw = input["entries"]?.arrayValue else { return result("entries is missing. Nothing was saved.", error: true) }
            return result(saveLooks(raw, style: input["style"]?.stringValue))

        case LookTools.changeLook:
            guard let key = input["key"]?.stringValue?.lowercased(), let e = visualGuide.entry(key) else {
                return result("No visual guide entry with that key. Add it with save_looks first.", error: true)
            }
            switch LookTools.change(input, now: storyNow, existing: e.layers ?? []) {
            case .failure(let err): return result(err.message + " Nothing was saved.", error: true)
            case .success(.add(let l)):
                setLayer(l, on: key, tellDM: false)
                let saved = visualGuide.entry(key)?.layers?.last { $0.label == l.label }?.id ?? l.id
                return result("Saved on \(e.name)'s timeline as \(saved), from \(storyNow.label.lowercased()). End it or make it lasting by that id when the story does.")
            case .success(.end(let id)):
                endLayer(id, on: key)
                return result("Ended \(id) on \(e.name)'s timeline.")
            case .success(.lasting(let id, let text)):
                makeLayerPermanent(id, on: key, text: text)
                return result("\(id) on \(e.name) is lasting from now.")
            }

        case LookTools.setClock:
            guard let year = LookTools.int(input["year"]) else { return result("year is missing. Nothing was saved.", error: true) }
            setClock(year: year)
            return result("The year is \(year) from chapter \(story.chapter).")

        case "save_universe_bible":
            guard let u = store.universe(story.universeID) else {
                return result("This story isn't part of a universe, so there's no universe bible to save.", error: true)
            }
            guard let list = input["sections"]?.arrayValue else { return result(NotesSections.missingList.text, error: true) }
            guard !list.isEmpty else { return result(NotesSections.nothingSent.text, error: true) }
            switch NotesSections.save(list, into: store.universeNotes(u, for: story), firstNeedsVault: false) {
            case .failure(let refusal): return result(refusal.text, error: true)
            case .success(let saved):
                let own = store.ownNotes(saving: saved.text, u, for: story)
                onItsWay?.savedUniverse = RewindRules.digest(own)
                if let turn = onItsWay { store.noteUniverseSaved(own, at: turn.id, for: story) }
                saveUnsent()
                store.saveUniverseBible(own, for: u)
                return result(saved.report)
            }

        case "update_party":
            return result(updateParty(input), error: false)

        case "private_beat":
            guard party.isMultiplayer else { return result("This story has one player, so there's nobody to keep it private from. Put it in the narration.", error: true) }
            guard let name = input["player"]?.stringValue, let p = party.find(name) else {
                return result("No player by that name. The players are: \(party.players.map(\.name).joined(separator: ", ")).", error: true)
            }
            guard let text = input["text"]?.stringValue, !text.isEmpty else { return result("text is missing.", error: true) }
            let options = (input["options"]?.arrayValue ?? []).compactMap(\.stringValue).prefix(3)
            updateParty { $0.update(p.id) { $0.inbox.append(PrivateBeat(text: text, options: Array(options))) } }
            return result(p.present
                ? "Delivered privately to \(p.name), on their own phone or a pass-the-phone screen after this turn is read out."
                : "\(p.name) is away, so it waits until they're back.")

        case WorldTool.name:
            guard let read = DMToolRules.worldPatches(input) else { return result("entries is missing. Nothing was saved.", error: true) }
            let patches = DMToolRules.canonicalKnowers(read.patches, characters: worldCharacterIDs)
            let issues = updateWorld(patches, by: .dm)
            // The free checks, for the entries this call touched: two entries with one name, links to nothing.
            let touched = Set(patches.map(\.id))
            let found = WorldRules.check(world).filter { touched.contains($0.id) }
            let problems = read.problems + (issues + found).map(\.message)
            return result(problems.isEmpty ? "Saved \(patches.count) entries." : "Saved, except: " + problems.joined(separator: " "),
                          error: patches.isEmpty)

        case "save_pronunciations":
            guard let merged = DMToolRules.mergePronunciations(input, into: pronunciations, inUniverse: story.universeID != nil) else {
                return result("entries is missing. Nothing was saved.", error: true)
            }
            updatePronunciations(merged.list)
            return result("Saved \(merged.saved) pronunciations.")

        case "save_framework_note":
            guard let note = input["note"]?.stringValue, !note.isEmpty else { return result("note is missing.", error: true) }
            onItsWay?.savedFramework = RewindRules.digest(store.frameworkNotes() + "- \(note)\n")
            saveUnsent()
            store.addFrameworkNote(note)
            return result("Recorded. It applies from the next chapter, and you should follow it from now on.")

        case TableRules.toolName:
            // Only the host (or the one player of a solo story) sets the rules; a joined phone's words can't.
            guard turnFromHost else { return result(DMToolRules.onlyHostChangesRules, error: true) }
            let update = DMToolRules.applyTableRules(input, to: store.tableRules(for: story))
            guard let rules = update.rules else { return result(update.summary, error: true) }
            store.saveTableRules(rules.asChosen, for: story)
            return result(update.summary)

        case TableTheme.toolName:
            // The story's look is a table setting, so the same: the host's (or the solo player's) words only.
            guard turnFromHost else { return result(DMToolRules.onlyHostSetsTheme, error: true) }
            let s = DMToolRules.applyThemeSuggestion(input, to: tableTheme)
            guard let theme = s.theme else { return result(s.summary, error: true) }
            saveTableTheme(theme)
            return result(s.summary)

        default:
            return result("Unknown tool.", error: true)
        }
    }

    /// The DM's update_party tool.
    func updateParty(_ input: JSON) -> String {
        var p = party
        let r = DMToolRules.applyPartyUpdate(input, to: &p)
        guard r.changed else { return r.summary }
        updateParty { $0 = p }
        if r.clearDeclarations { clearDeclarations() }
        return r.summary
    }
}

extension GameSession {
    /// The DM's save_looks: each entry sent is added or corrected; every entry left out stays as saved.
    func saveLooks(_ raw: [JSON], style: String?) -> String {
        var guide = visualGuide
        var changedSheets: [String] = []
        var locked: [String] = []
        var lockedDesigns: [String] = []
        var takenOff: [(key: String, designs: Set<String>)] = []
        var written: [(name: String, kind: String, look: String)] = []
        var results: [(name: String, result: LookWriteResult)] = []
        var settled: [String] = []
        var count = 0
        for sentEntry in raw {
            var e = sentEntry
            guard let key = e["key"]?.stringValue?.trimmingCharacters(in: .whitespaces).lowercased(), !key.isEmpty else { continue }
            let old = guide.entry(key)
            let settles = old?.kind == KindRules.kind ? LookTools.settles(e) : nil
            if settles != nil { e = LookTools.withoutLocked(e) }
            let traits = LookTools.traits(e["traits"]).flatMap { $0.isEmpty ? nil : $0 }
            let sent = traits ?? e["look"]?.stringValue.map { [LookTrait(key: LookFacts.prose, text: $0)] } ?? []
            guard old != nil || !sent.isEmpty else { continue }
            let kind = old?.kind ?? e["kind"]?.stringValue ?? "object"
            let shares: [SharedUse]?
            if let sent = SharedDesignRules.uses(e["shares"]) { shares = sent.isEmpty ? nil : sent } else { shares = old?.shares }
            var entry = old ?? VisualEntry(key: key, kind: kind, name: e["name"]?.stringValue ?? key, firstMet: storyNow)
            if let n = e["name"]?.stringValue, !n.isEmpty { entry.name = n }
            if let v = e["voice"]?.stringValue, !v.isEmpty { entry.voice = v }
            if let sp = e["species"]?.stringValue, !sp.isEmpty { entry.species = sp.lowercased() }
            if let f = FaceRecipe(json: e["face"]) { entry.face = f }
            if let f = e["form"]?.stringValue.flatMap({ SharedDesignRules.Form(rawValue: $0.lowercased())?.rawValue }) { entry.form = f }
            if let b = LookTools.int(e["born"]) { entry.born = b }
            if let w = LookTools.strings(e["worn_by"]), !w.isEmpty { entry.wornBy = w }
            if let st = e["setting"]?.stringValue, !st.isEmpty { entry.setting = st }
            entry.shares = shares
            let gone = Set((old?.shares ?? []).map(\.key)).subtracting((shares ?? []).map(\.key))
            if !gone.isEmpty { takenOff.append((key, gone)) }
            if e["age_hidden"]?.boolValue == true { entry.ageHidden = true }
            let lockedLook = !sent.isEmpty && old.map { ($0.kind == KindRules.kind || $0.kind == SharedDesignRules.kind) && KindRules.isLockedChange(old: $0.look, new: DossierRules.text(sent)) } ?? false
            if lockedLook, let old {
                // Kinds and designs are locked once written: everything that shows them keeps matching. Only the
                // host redesigns them; `settle` moves out one detail of a kind.
                if old.kind == KindRules.kind { locked.append(old.name) } else { lockedDesigns.append(old.name) }
            } else {
                let result = entry.write(sent, after: old, asked: e["player_asked"]?.boolValue == true, also: guide.ownKeys(of: entry), clock: guide.clock)
                results.append((entry.name, result))
            }
            if entry.kind == KindRules.kind {
                let c = LookTools.card(e, old: old?.card)
                entry.card = c.card
                if c.locked, !locked.contains(entry.name) { locked.append(entry.name) }
            }
            count += 1
            let isRewritten = old?.look != entry.look
            // A member newly tied to a kind, new shared designs or a corrected look: the old sheet would pull
            // pictures back to what it showed, so it's painted again.
            if let old, old.sheet == true || old.referenceImage != nil,
               old.species != entry.species || old.shares != entry.shares || old.pictureHash != entry.pictureHash || old.card?.mustShow != entry.card?.mustShow {
                changedSheets.append(key)
            }
            // After the sheets are worked out: taking a detail out of the shared words makes no picture stale.
            if entry.kind == KindRules.kind {
                for s in settles ?? [] {
                    switch entry.settle(s, hostAsked: e["player_asked"]?.boolValue == true && turnFromHost) {
                    case .success(let said): settled.append(said)
                    case .failure(let why): settled.append(why.message)
                    }
                }
                if let settles, settles.count < e["settle"]?.arrayValue?.count ?? 0 { settled.append("Every `settle` needs a trait and `differs`.") }
                let before = entry.card?.moved ?? []
                entry.settle()
                let traits = Set((entry.card?.moved ?? []).filter { !before.contains($0) }.map(\.trait))
                if !traits.isEmpty { settled.append(KindRules.movedNote(entry.name, traits.sorted())) }
            }
            if isRewritten { written.append((entry.name, entry.kind, entry.look)) }
            if let i = guide.entries.firstIndex(where: { $0.key == key }) { guide.entries[i] = entry } else { guide.entries.append(entry) }
        }
        let fixed = guide.entries.filter { reimagining.contains($0.key) && $0.look != visualGuide.entry($0.key)?.look }.map(\.key)
        let newStyle = style?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let check = DescriptionCheck.dmNote(changed: written, style: newStyle.isEmpty || newStyle == visualGuide.style ? nil : newStyle)
        if guide.style.isEmpty, !newStyle.isEmpty { guide.style = newStyle }
        replaceVisualGuide(guide, changedSheets: changedSheets)
        for t in takenOff { changeWorldDesigns { WorldRules.dropDesigns(t.designs, from: t.key, in: $0) } }
        if !newStyle.isEmpty, newStyle != visualGuide.style { changeStyle(newStyle, byHost: false) }
        for key in fixed { reimagining.remove(key); offerRedraw(key: key) }
        let gaps = LookUpkeep.gaps(guide: visualGuide, now: storyNow)
        let parts: [String?] = ["Saved \(count) entries; the others stay as they were.",
                                locked.isEmpty ? nil : KindRules.lockedNote(locked),
                                lockedDesigns.isEmpty ? nil : SharedDesignRules.lockedNote(lockedDesigns),
                                settled.isEmpty ? nil : settled.joined(separator: " "),
                                LookWriteResult.note(results),
                                check, gaps.isEmpty ? nil : LookUpkeep.note(gaps)]
        return parts.compactMap { $0 }.joined(separator: " ")
    }
}
