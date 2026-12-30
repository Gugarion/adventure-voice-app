import CoreGraphics
import Foundation

// Fixing a detail on a reference sheet, and repaints the host asked for (SheetFixRules). The new sheet is a
// draft beside the old one until the host keeps it; keeping it also saves the look with the fix in it, so
// scenes and later repaints keep the fix. The stored drafts are in GameSession.swift.
extension GameSession {
    func loadSheetDrafts() {
        sheetDrafts = store.sheetDrafts(for: story)
        dropOrphanDrafts()
    }

    private func saveSheetDrafts() {
        store.saveSheetDrafts(sheetDrafts, for: story)
    }

    /// Drafts whose entry or picture is gone are dropped, with their files.
    func dropOrphanDrafts() {
        let orphans = sheetDrafts.values.filter { d in
            visualGuide.entry(d.key) == nil || !FileManager.default.fileExists(atPath: store.imageURL(d.file, story: story).path)
        }
        guard !orphans.isEmpty else { return }
        for d in orphans { deleteDraftFiles(d, keepFile: false) }
        sheetDrafts = sheetDrafts.filter { k, _ in !orphans.contains { $0.key == k } }
        saveSheetDrafts()
    }

    /// The sheet a fix starts from: the draft waiting, if any, else the sheet in use.
    private func fixBase(_ key: String) -> (file: String, look: String, changes: [String])? {
        if let d = sheetDrafts[key] { return (d.file, d.look, d.changes) }
        guard let e = visualGuide.entry(key), e.sheet == true, let file = e.referenceImage else { return nil }
        return (file, e.look, [])
    }

    /// The host asks for one change on a sheet ("remove the tabard"). The asking model, which sees the sheet,
    /// turns it into a precise edit and the look with the fix in it; then the edit is painted as a draft.
    func fixSheet(_ key: String, change: String) {
        let change = change.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !change.isEmpty, canMakeSheets, let e = visualGuide.entry(key), let base = fixBase(key) else { return }
        fixingSheets.insert(key)
        Task {
            let plan = await planFix(name: e.name, file: base.file, look: base.look, change: change,
                                     character: e.kind == "character" || e.kind == KindRules.kind)
            fixingSheets.remove(key)
            queueDraft(PendingArt(key: key, look: e.look, fix: plan?.edit ?? change, base: base.file, draft: true,
                                  changes: base.changes + [change], newLook: plan?.look ?? base.look))
        }
    }

    /// The asking model reads the sheet and writes the edit and the new look. Nil without a key, or if it can't
    /// answer in time; then the player's own words are the edit and the look stays for the host to write.
    private func planFix(name: String, file: String, look: String, change: String, character: Bool) async -> (edit: String, look: String)? {
        guard !settings.apiKey.isEmpty, let jpeg = TablePictures.jpeg(from: store.imageURL(file, story: story)) else { return nil }
        let message = DMMessage(.table, [.picture(DMPicture(data: jpeg)),
                                         .text(SheetFixRules.askerRequest(name: name, look: look, change: change, character: character))])
        let ask = DMRequest(instructions: DMInstructions(SheetFixRules.askerRules), messages: [message], maxReply: 1500)
        let asker = settings.asker
        let call = Task { try await asker.stream(ask) { _ in } }
        let timer = Task {
            try await Task.sleep(nanoseconds: SheetFixRules.askSeconds * 1_000_000_000)
            call.cancel()
        }
        defer { timer.cancel() }
        guard let reply = try? await call.value, reply.stop != .refused else { return nil }
        return SheetFixRules.parse(reply.text, change: change, look: look)
    }

    /// The host paints a sheet again from scratch. With a sheet already in use, the new one is a draft to compare.
    func repaintSheet(_ key: String) {
        guard canMakeSheets, let e = visualGuide.entry(key) else { return }
        guard e.sheet == true, e.referenceImage != nil else { makeSheet(for: key); return }
        queueDraft(PendingArt(key: key, look: e.look, draft: true, changes: [], newLook: e.look))
    }

    /// Paints a sheet again with its people's. A fix the host asked for and hasn't compared yet isn't thrown away: the
    /// repaint comes after it, and this is false.
    func repaintOrWait(_ key: String) -> Bool {
        if sheetDrafts[key]?.edit != nil { repaintAfterDraft(key); return false }
        if let i = artJobs.firstIndex(where: { $0.key == key && $0.draft == true && $0.fix != nil }) {
            artJobs[i].repaintAfter = true
            artChanged()
            return false
        }
        if fixingSheets.contains(key) {
            repaintAfterFix.insert(key)
            return false
        }
        repaintSheet(key)
        return true
    }

    /// Paints the draft again: the same edit from the same sheet, or the same repaint, with a new seed.
    func retryDraft(_ key: String) {
        guard let d = sheetDrafts[key], let e = visualGuide.entry(key) else { return }
        queueDraft(PendingArt(key: key, look: e.look, fix: d.edit, base: d.edit == nil ? nil : d.base, draft: true,
                              changes: d.changes, newLook: d.look))
    }

    private func queueDraft(_ job: PendingArt) {
        guard let key = job.key else { return }
        // Taken before the check below: the job already waiting paints the sheet, so the promise must not stay for a later fix.
        let promised = job.fix != nil && repaintAfterFix.remove(key) != nil
        guard !artJobs.contains(where: { $0.key == key && $0.draft == true && $0.promptID == nil }) else { return }
        // Before scenes that haven't gone to the PC yet, like any sheet.
        let at = artJobs.firstIndex { $0.key == nil && $0.promptID == nil && artTasks[$0.id] == nil } ?? artJobs.endIndex
        var job = job
        if promised { job.repaintAfter = true }
        artJobs.insert(job, at: at)
        artChanged()
    }

    /// The prompt for a fix job: the sheet it starts from is picture 1. Nil when that picture is gone.
    func fixPrompt(_ job: PendingArt, entry e: VisualEntry) -> ImagePrompt? {
        guard let edit = job.fix, let base = job.base,
              let image = ImageFiles.cgImage(at: store.imageURL(base, story: story)) else { return nil }
        let figure = e.kind == "character" || e.kind == KindRules.kind
        var p = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [(e.name, visualGuide.pictureLook(e, world: world))],
                            references: [image], seed: 0, kind: figure ? .characterSheet : .placeSheet)
        p.fixEdit = edit
        return p
    }

    /// A draft came in: it replaces the one waiting (whose files go, unless the new one was made from it).
    func keepDraft(_ image: CGImage, job: PendingArt) throws {
        guard let key = job.key, let e = visualGuide.entry(key) else { return }
        guard let png = ImageFiles.png(SheetBackground.snapped(image)) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = SheetFixRules.draftPrefix + UUID().uuidString + ".png"
        try png.write(to: store.imageURL(file, story: story))
        let base = job.base ?? e.referenceImage ?? ""
        if let old = sheetDrafts[key] {
            if old.file != base { deleteDraftFile(old.file) }
            if old.base != base, old.base != old.file { deleteDraftFile(old.base) }
        }
        // The draft keeps the promise from here on. It may have been made after `job` was sent.
        var waits = false
        if let i = artJobs.firstIndex(where: { $0.id == job.id }), artJobs[i].repaintAfter == true {
            waits = true
            artJobs[i].repaintAfter = nil
        }
        sheetDrafts[key] = SheetDraft(key: key, file: file, base: base, edit: job.fix, changes: job.changes ?? [],
                                      look: job.newLook ?? e.look, lookBefore: e.look,
                                      repaintAfter: job.fix == nil ? nil : (waits ? true : sheetDrafts[key]?.repaintAfter))
        saveSheetDrafts()
        tell("A new sheet for \(e.name) is ready to compare in the Codex's Looks.", opens: .look(key))
    }

    /// A sheet painted unasked would take the place of the new one the host still has to compare: it's painted once
    /// that's settled, also after a restart.
    func repaintAfterDraft(_ key: String) {
        guard sheetDrafts[key] != nil else { return }
        staleSheets.remove(key)
        sheetDrafts[key]?.repaintAfter = true
        saveSheetDrafts()
    }

    /// The host keeps the new sheet: it's used from now on, the old one is deleted, and the look is saved with
    /// the fix. Pictures that show it can be painted again.
    func acceptDraft(_ key: String, look: String) {
        guard let d = sheetDrafts[key], let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        let file = "sheet-\(UUID().uuidString).png"
        do {
            try FileManager.default.moveItem(at: store.imageURL(d.file, story: story), to: store.imageURL(file, story: story))
        } catch {
            self.error = "Couldn't keep that sheet: \(error.localizedDescription)"
            return
        }
        let old = visualGuide.entries[i].referenceImage
        deleteKindPicture(old)
        if let old, old.hasPrefix("sheet-") { try? FileManager.default.removeItem(at: store.imageURL(old, story: story)) }
        deleteDraftFile(d.base)
        visualGuide.entries[i].referenceImage = file
        visualGuide.entries[i].sheet = true
        staleSheets.remove(key)
        // A plain repaint whose words the host left alone changes no look: the story may have added to it since.
        let lookChanged = (d.edit != nil || look != d.look) && describeLook(key, look, asked: true)
        if lookChanged {
            addHostNote("The host fixed \(visualGuide.entries[i].name)'s look: \(visualGuide.entries[i].look). It's saved: don't send it again with save_looks.")
        }
        sheetDrafts[key] = nil
        saveSheetDrafts()
        store.saveVisualGuide(visualGuide, for: story)
        if lookChanged { kindChanged(key) }   // members are painted from the kind's look, not its sheet
        repaintChanges(of: key)
        offerRedraw(key: key)
        if d.repaintAfter == true { repaintSheet(key) }
    }

    /// The host keeps the old sheet: the draft goes. `repaint` is off when a fix follows at once.
    func discardDraft(_ key: String, repaint: Bool = true) {
        guard let d = sheetDrafts[key] else { return }
        deleteDraftFiles(d, keepFile: false)
        sheetDrafts[key] = nil
        saveSheetDrafts()
        if repaint, d.repaintAfter == true { repaintSheet(key) }
    }

    /// A shared design's look changed from `was`: every painted sheet that shows it gets the new design by a fix,
    /// so its faces, clothes and poses stay, and the host compares each before it's used. The asking model names
    /// the part on each sheet by what it's on (\"the emblem on the chest of his grey surcoat\"); the general
    /// wording (SheetFixRules.designEdit) let the new design's colours spread to the clothing in the PC test.
    func fixUsers(of designKey: String, was: String) {
        guard let d = visualGuide.entry(designKey), d.kind == SharedDesignRules.kind else { return }
        addHostNote("The player set how \(d.name) looks (form \(SharedDesignRules.Form(d.form).rawValue)): \(d.look). Everything that shows it is painted with this. It's saved and locked.")
        guard canMakeSheets, d.look != was else { return }
        let form = SharedDesignRules.Form(d.form)
        var count = 0
        for u in visualGuide.users(of: designKey) where u.sheet == true && u.referenceImage != nil {
            guard let use = visualGuide.designUses(u).first(where: { $0.design.key == designKey }),
                  let fallback = SheetFixRules.designEdit(look: d.look, form: form, on: use.on, entryKind: u.kind),
                  let file = u.referenceImage else { continue }
            if sheetDrafts[u.key] != nil { discardDraft(u.key, repaint: false) }
            let request = SheetFixRules.designRequest(was: was, now: d.look, form: form, on: use.on, entryKind: u.kind)
            let character = u.kind == "character" || u.kind == KindRules.kind
            fixingSheets.insert(u.key)
            count += 1
            Task {
                let plan = await planFix(name: u.name, file: file, look: u.look, change: request, character: character)
                fixingSheets.remove(u.key)
                queueDraft(PendingArt(key: u.key, look: u.look, fix: plan?.edit ?? fallback, base: file, draft: true,
                                      changes: [SheetFixRules.designChange(d.name)], newLook: u.look))
            }
        }
        if count > 0 { tell("\(painterAtStart) is painting the new \(d.name) onto \(count) sheet\(count == 1 ? "" : "s"). You compare each one in the Codex's Looks before it's used.", opens: .looks) }
    }

    private func deleteDraftFiles(_ d: SheetDraft, keepFile: Bool) {
        if !keepFile { deleteDraftFile(d.file) }
        deleteDraftFile(d.base)
    }

    /// Only draft files are ever deleted here; a sheet in use is not.
    private func deleteDraftFile(_ file: String?) {
        guard let file, SheetFixRules.isDraftFile(file) else { return }
        try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
    }
}

extension StoryStore {
    func sheetDrafts(for s: StoryMeta) -> [String: SheetDraft] {
        guard let d = try? Data(contentsOf: dir(s).appendingPathComponent(SheetFixRules.draftsFile)),
              let list = try? JSONDecoder().decode([SheetDraft].self, from: d) else { return [:] }
        return Dictionary(list.map { ($0.key, $0) }) { a, _ in a }
    }

    func saveSheetDrafts(_ drafts: [String: SheetDraft], for s: StoryMeta) {
        let url = dir(s).appendingPathComponent(SheetFixRules.draftsFile)
        if drafts.isEmpty { try? FileManager.default.removeItem(at: url); return }
        if let d = try? JSONEncoder().encode(drafts.values.sorted { $0.key < $1.key }) { try? d.write(to: url, options: .atomic) }
    }
}
