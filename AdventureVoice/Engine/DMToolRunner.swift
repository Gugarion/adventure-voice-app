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
            guard let bible = input["bible_markdown"]?.stringValue, !bible.isEmpty else {
                return result("bible_markdown is missing. Nothing was saved.", error: true)
            }
            let old = store.bible(for: story)
            if DMToolRules.looksPartial(old: old, new: bible) {
                return result("This bible is much shorter than the saved one (\(bible.count) vs \(old.count) characters), so it looks partial. Nothing was saved. Send the complete bible, every section.", error: true)
            }
            store.saveBible(bible, for: story)
            updateStory { s in
                if input["chapter_complete"]?.boolValue == true { s.chapterComplete = true }
                if let summary = input["universe_summary"]?.stringValue, !summary.isEmpty { s.universeSummary = summary }
                if let title = input["title"]?.stringValue?.trimmingCharacters(in: .whitespaces), !title.isEmpty, s.title == "New adventure" { s.title = title }
            }
            return result("Saved (\(bible.count) characters).")

        case "save_visual_guide":
            guard let style = input["style"]?.stringValue, let raw = input["entries"]?.arrayValue else {
                return result("style and entries are required. Nothing was saved.", error: true)
            }
            var guide = VisualGuide(style: style)
            var changedSheets: [String] = []
            var lockedKinds: [String] = []
            var lockedDesigns: [String] = []
            for e in raw {
                guard let key = e["key"]?.stringValue?.lowercased(), let look = e["look"]?.stringValue else { continue }
                let voice = e["voice"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? visualGuide.entry(key)?.voice
                let old = visualGuide.entry(key)
                // Designs left out stay as saved; an empty list takes them all off.
                let shares: [SharedUse]?
                if let sent = SharedDesignRules.uses(e["shares"]) { shares = sent.isEmpty ? nil : sent } else { shares = old?.shares }
                var entry = VisualEntry(
                    key: key, kind: e["kind"]?.stringValue ?? "object", name: e["name"]?.stringValue ?? key, look: look,
                    referenceImage: old?.referenceImage, voice: voice, sheet: old?.sheet, photo: old?.photo,
                    species: e["species"]?.stringValue.flatMap { $0.isEmpty ? nil : $0.lowercased() } ?? old?.species,
                    face: FaceRecipe(json: e["face"]) ?? old?.face,
                    shares: shares,
                    form: e["form"]?.stringValue.flatMap { SharedDesignRules.Form(rawValue: $0.lowercased())?.rawValue } ?? old?.form,
                    traits: old?.traits, firstMet: old?.firstMet ?? StoryMoment(chapter: story.chapter), born: old?.born,
                    layers: old?.layers, card: old?.card, wornBy: old?.wornBy, setting: old?.setting)
                let why = e["changed"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
                if let old, old.kind == SharedDesignRules.kind, why == nil, KindRules.isLockedChange(old: old.look, new: look) {
                    // A design's look is locked against rewording, so everything that shows it keeps matching;
                    // a change in the story (with `changed`) still goes through below.
                    entry.look = old.look
                    entry.kind = SharedDesignRules.kind
                    lockedDesigns.append(old.name)
                } else if let old, old.kind == KindRules.kind, KindRules.isLockedChange(old: old.look, new: look) {
                    // A kind's look is locked: only the player changes it (in Looks), so its members keep matching.
                    entry.look = old.look
                    entry.kind = KindRules.kind
                    lockedKinds.append(old.name)
                } else if let old, old.look != look || old.shares != entry.shares, let why {
                    // A change in the story: the old look and designs are kept for pictures of earlier chapters.
                    entry.look = old.look
                    entry.traits = old.traits
                    entry.shares = old.shares
                    var l = LookLayer(id: DossierRules.uniqueID(DossierRules.slug(why), in: entry.layers ?? []), label: why,
                                      start: storyNow, lasts: .permanent, paint: .restated, text: look)
                    l.shares = shares
                    entry.layers = (entry.layers ?? []) + [l]
                }
                guide.entries.append(entry)
                // A member newly tied to a kind is painted again, now with the kind's look and picture.
                if let old, old.species == nil, entry.species != nil, old.sheet == true { changedSheets.append(key) }
                // So is one whose shared designs changed (a sigil or uniform now shows on the sheet).
                else if let old, old.shares != entry.shares, old.sheet == true { changedSheets.append(key) }
                // A drawn sheet of an old look would pull scenes back to it, so draw a new one.
                else if old?.look != look, old?.sheet == true || (old?.referenceImage != nil && entry.referenceImage == nil) {
                    changedSheets.append(key)
                }
            }
            // Kinds belong to the player once written: one the DM left out stays.
            for old in visualGuide.entries where old.kind == KindRules.kind || old.kind == SharedDesignRules.kind {
                if guide.entry(old.key) == nil { guide.entries.append(old) }
            }
            // Sheets that show a design whose look changed in the story are painted again.
            for d in guide.entries where d.kind == SharedDesignRules.kind && d.look != visualGuide.entry(d.key)?.look {
                for u in guide.users(of: d.key) where u.sheet == true && !changedSheets.contains(u.key) { changedSheets.append(u.key) }
            }
            let fixed = guide.entries.filter { e in reimagining.contains(e.key) && e.look != visualGuide.entry(e.key)?.look }.map(\.key)
            // Looks the DM wrote or changed this time, and a new style, get the quick picture checks back.
            let written = guide.entries.filter { $0.look != visualGuide.entry($0.key)?.look }.map { (name: $0.name, kind: $0.kind, look: $0.look) }
            let check = DescriptionCheck.dmNote(changed: written, style: style == visualGuide.style ? nil : style)
            let newStyle = style
            guide.style = visualGuide.style.isEmpty ? style : visualGuide.style
            replaceVisualGuide(guide, changedSheets: changedSheets)
            changeStyle(newStyle, byHost: false)
            for key in fixed { reimagining.remove(key); offerRedraw(key: key) }
            let saved: [String?] = ["Saved \(guide.entries.count) entries.", lockedKinds.isEmpty ? nil : KindRules.lockedNote(lockedKinds),
                                   lockedDesigns.isEmpty ? nil : SharedDesignRules.lockedNote(lockedDesigns), check]
            return result(saved.compactMap { $0 }.joined(separator: " "))

        case "save_universe_bible":
            guard let u = store.universe(story.universeID) else {
                return result("This story isn't part of a universe, so there's no universe bible to save.", error: true)
            }
            guard let text = input["universe_markdown"]?.stringValue, !text.isEmpty else {
                return result("universe_markdown is missing. Nothing was saved.", error: true)
            }
            let old = store.universeBible(u)
            if DMToolRules.looksPartial(old: old, new: text) {
                return result("This universe bible is much shorter than the saved one, so it looks partial. Nothing was saved. Send the complete document.", error: true)
            }
            store.saveUniverseBible(text, for: u)
            return result("Saved (\(text.count) characters).")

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
            store.addFrameworkNote(note)
            return result("Recorded. It applies from the next chapter, and you should follow it from now on.")

        case TableRules.toolName:
            // Only the host (or the one player of a solo story) sets the rules; a joined phone's words can't.
            guard turnFromHost else { return result(DMToolRules.onlyHostChangesRules, error: true) }
            let update = DMToolRules.applyTableRules(input, to: store.tableRules(for: story))
            guard let rules = update.rules else { return result(update.summary, error: true) }
            store.saveTableRules(rules, for: story)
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
        if r.clearDeclarations { clearDeclarations() }
        updateParty { $0 = p }
        return r.summary
    }
}
