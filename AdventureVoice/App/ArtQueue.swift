import CoreGraphics
import UIKit
import Foundation

// Pictures for the story: scene illustrations, reference sheets, the queue of pictures painting on the PC
// (kept with the story, so they finish even after the app closes) and pictures picked from the PC.
// The stored state is in GameSession.swift (extensions can't hold it).
extension GameSession {
    // MARK: Illustrations

    func illustrate(_ entry: Entry) {
        guard let turn = entry.dmTurn, let scene = entry.parsed?.scene else { return }
        let chapter = story.chapter
        if settings.backendKind != .off, !allowsPicture(scene, turn: turn, chapter: chapter) { return }
        switch settings.backendKind {
        case .off:
            return
        case .apple:
            let prompt = scenePrompt(scene, turn: turn)
            let refFile = sceneEntries(scene).compactMap(\.referenceImage).first
            appleSheet = AppleSheetRequest(chapter: chapter, turn: turn, scene: scene, concepts: prompt.conceptTexts,
                                           referenceURL: refFile.map { store.imageURL($0, story: story) })
            return
        case .phone, .web, .comfyUI:
            break
        }
        if phoneHoldsPictures { return }             // this phone doesn't paint (Settings > On this phone)
        guard phoneSettings.backend != nil else {
            error = settings.backendKind == .phone
                ? PhonePainterError.notDownloaded.localizedDescription
                : "Add your PC's address in Settings > Pictures > Pictures on my PC first."
            return
        }
        queueScene(chapter: chapter, turn: turn, scene: scene)
    }

    /// The visual guide entries in view: the focus people, the rest of the cast in the DM's order (most important
    /// first), then the place.
    func sceneEntries(_ scene: SceneLine) -> [VisualEntry] {
        let focus = SceneShotRules.focus(scene, onPC: true)
        return (focus + scene.cast.filter { !focus.contains($0) } + [scene.place].compactMap { $0 })
            .compactMap { visualGuide.entry($0) }
            .filter { $0.kind != SharedDesignRules.kind }     // a design shows on the entries that use it
    }

    /// Built when the picture is about to be painted, so it uses any reference sheet finished since.
    /// Each entry uses the look it had in `chapter` (looks can change over a story). Only the focus people and
    /// the place get reference pictures (SceneShotRules).
    func scenePrompt(_ scene: SceneLine, turn: Int, chapter: Int? = nil) -> ImagePrompt {
        let chapter = chapter ?? story.chapter
        let moment = StoryMoment(chapter: chapter, turn: turn)
        let entries = sceneEntries(scene)
        var inView = entries.map { e in (key: e.key, look: inViewLook(e, at: moment)) }
        // Adults are called adults and described as adults, whatever the scene line says (AdultLooks).
        let people = zip(entries, inView).filter { $0.0.kind == "character" }.map { person($0.0, look: $0.1.look.look, at: moment) }
        let told = AdultLooks.scene(scene.scene, people: people)
        for i in inView.indices {
            guard let p = people.first(where: { $0.key == inView[i].key }) else { continue }
            inView[i].look.look = AdultLooks.look(p.look, facts: p.facts, calledChild: told.calledChildren.contains(p.key))
        }
        // A stable seed per story keeps the web generator's look steady for a first picture. A repaint gets a
        // fresh one: only one earlier picture is kept now, so counting them would give the same seed every time.
        let storySeed = story.id.uuidString.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 900_000_000 }
        let repaint = !pictures(chapter: chapter, turn: turn).isEmpty
        var prompt = ImagePrompt(scene: told.text, style: visualGuide.style,
                                 looks: inView.map { ($0.look.name, $0.look.look) },
                                 references: [], seed: repaint ? Int.random(in: 1..<900_000_000) : storySeed + 1)
        let qwen = phoneSettings.backend is QwenEditBackend
        let focus = SceneShotRules.focus(scene, onPC: qwen)
        prompt.shot = SceneShotRules.shot(scene.shot)
        let others = inView.filter { $0.key != scene.place && !focus.contains($0.key) }
        prompt.background = SceneShotRules.describesEveryone(scene) ? [] : others.map { $0.look.name }
        prompt.placeName = inView.first { $0.key == scene.place }?.look.name
        prompt.crowds = crowdLines(scene)
        // The PC's edit model gets each person's front view, not the whole sheet, which it painted two or three
        // times (SheetCropRules); the phone keeps whole sheets. A place's picture is never cut.
        func picture(_ e: (key: String, look: InViewLook)) -> CGImage? {
            guard let file = e.look.era.referenceImage, let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) else { return nil }
            return qwen && e.look.era.figureSheet ? ImageFiles.frontView(image) : image
        }
        // A wide shot that names one of the place's views is painted from that spot: the view is picture 1, the
        // focus people after it (record §9, step 3c P1). Without one, or with too many people for
        // it (SceneShotRules.mostInView), the place sheet goes last.
        func show(_ image: CGImage, _ shown: [(key: String, look: InViewLook)]) {
            prompt.references.append(image)
            prompt.referenceShares.append(shown.count)
            prompt.referenceLooks += shown.map { ($0.look.name, $0.look.look) }
            prompt.referenceKeys += shown.map(\.key)
        }
        if SceneShotRules.usesView(SceneShotRules.shot(scene.shot), people: focus.count), let key = scene.place, let place = visualGuide.entry(key),
           let v = PlateRules.view(scene.view, of: place), let image = ImageFiles.cgImage(at: store.imageURL(v.file, story: story)),
           let look = inView.first(where: { $0.key == key }) {
            show(image, [look])
            prompt.fromView = true
        }
        // The focus people, several to a picture when there are more than two (SceneShotRules.shares).
        var fronts: [(entry: (key: String, look: InViewLook), image: CGImage)] = []
        for e in inView where e.key != scene.place && focus.contains(e.key) {
            if let image = picture(e) { fronts.append((entry: e, image: image)) }
        }
        for n in SceneShotRules.shares(people: fronts.count) {
            let these = fronts.prefix(n)
            fronts.removeFirst(n)
            guard let image = ImageFiles.sideBySide(these.map { $0.image }) else { continue }
            show(image, these.map { $0.entry })
        }
        if !prompt.fromView, let e = inView.first(where: { $0.key == scene.place }), let image = picture(e) { show(image, [e]) }
        let left = inView.filter { prompt.background.contains($0.look.name) }.map(\.key)
        prompt.bystanders = prompt.shot == .closeUp ? [] : people.filter { left.contains($0.key) }.compactMap {
            AdultLooks.bystander($0, words: told.words[$0.key], calledChild: told.calledChildren.contains($0.key))
        }
        return prompt
    }

    /// Whether this scene may have a picture at all (IntimateSceneRules); when not, a notice says there's none.
    private func allowsPicture(_ scene: SceneLine, turn: Int, chapter: Int) -> Bool {
        let moment = StoryMoment(chapter: chapter, turn: turn)
        let people = sceneEntries(scene).filter { $0.kind == "character" }.map { person($0, look: inViewLook($0, at: moment).look, at: moment) }
        let named = (scene.focus + scene.cast).map { visualGuide.entry($0)?.key ?? $0 }
        if IntimateSceneRules.allowsPicture(scene.scene, people: people, named: named, place: scene.place) { return true }
        notice = "This scene gets no picture."
        return false
    }

    /// What the story knows of a character, for AdultLooks.
    private func person(_ e: VisualEntry, look: String, at m: StoryMoment?) -> AdultLooks.Person {
        visualGuide.person(e, look: look, at: m)
    }

    /// Unnamed members of a kind may be in a scene whenever the scene names the kind: each is painted different
    /// from the others, within the kind's varying traits.
    func crowdLines(_ scene: SceneLine) -> [String] {
        let words = scene.scene.lowercased()
        return visualGuide.entries.filter { $0.kind == KindRules.kind && words.contains($0.name.lowercased()) }
            .compactMap { DossierRules.crowdLine(kindName: $0.name, card: $0.card, shared: $0.look) }
    }

    /// An entry as it looks at a moment (its dossier with the changes in effect), with its kind's shared look
    /// in front, its shared designs after, and the reference picture of that look.
    typealias InViewLook = (name: String, era: (look: String, referenceImage: String?, figureSheet: Bool), look: String)

    /// `figureSheet`: the reference is a three-view sheet of a character or a kind (painted, or a change's own
    /// sheet), not a scene the player picked.
    private func inViewLook(_ e: VisualEntry, at m: StoryMoment) -> InViewLook {
        let r = visualGuide.resolved(e, at: m)
        let file = PlateRules.sceneReference(e.referenceImage(for: r), of: e)
        let figure = e.kind == "character" || e.kind == KindRules.kind
        let sheet = file != nil && (file != e.referenceImage || e.sheet == true)
        return (name: e.name, era: (r.look, file, figure && sheet), look: visualGuide.pictureLook(e, at: m, world: world))
    }

    // MARK: Painting queue
    //
    // Pictures from the PC take a minute or two each. Every request is kept (nothing is replaced) and saved
    // with the story, so the story goes on and pictures fill in as they finish, even after the app was
    // closed or in the background. With the PC, jobs go straight into ComfyUI's own queue, which paints them
    // in order; a scene only waits for reference sheets of its cast that are still being drawn.


    /// A change's own sheet (Core/Dossier.swift): a whole new body from words with the kept traits written out;
    /// swapped traits edited from the anchor's sheet (picture 1) so it's
    /// clearly the same one. Nil when the layer needs no sheet (a change on top of the look).
    func layerPrompt(_ e: VisualEntry, layer: LookLayer) -> ImagePrompt? {
        let figure = e.kind == "character" || e.kind == KindRules.kind
        let anchor = PlateRules.sceneReference(e.referenceImage, of: e).flatMap { ImageFiles.cgImage(at: store.imageURL($0, story: story)) }
        var p = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [], references: [], seed: 0,
                            kind: figure ? .characterSheet : .placeSheet)
        let r = visualGuide.resolved(e, at: layer.start, without: ["weight"])
        switch layer.paint {
        case .onTop: return nil
        case .replace:
            p.layerSheet = .form
            p.looks = [(e.name, r.look)]
        case .swap:
            let changes = LayerSheetRules.changes(layer.sets ?? [:])
            guard !changes.isEmpty else { return nil }
            p.layerSheet = .swap(changes)
            p.looks = [(e.name, visualGuide.pictureLook(e, at: layer.start, world: world))]
            p.references = anchor.map { [$0] } ?? []
        }
        return p
    }

    /// Paints a change's own sheet.
    func queueLayerSheet(_ key: String, layer: String) {
        guard !artJobs.contains(where: { $0.key == key && $0.layer == layer && $0.promptID == nil }) else { return }
        forgetFailedSheet(key, layer: layer)
        var job = PendingArt(key: key)
        job.layer = layer
        insertBeforeScenes(job)
    }

    /// Keeps a change's sheet on its layer, replacing (and deleting) the one it had.
    func keepLayerSheet(_ image: CGImage, key: String, layer id: String) throws {
        guard let png = ImageFiles.png(SheetBackground.snapped(image)) else { throw DMError(message: "Couldn't encode the picture.") }
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }),
              let j = visualGuide.entries[i].layers?.firstIndex(where: { $0.id == id }) else { return }
        let file = "sheet-\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        if let old = visualGuide.entries[i].layers?[j].sheet, old.hasPrefix("sheet-") {
            try? FileManager.default.removeItem(at: store.imageURL(old, story: story))
        }
        visualGuide.entries[i].layers?[j].sheet = file
        store.saveVisualGuide(visualGuide, for: story)
    }

    var canMakeSheets: Bool { phoneSettings.usesReferenceSheets }
    var pendingURL: URL { store.dir(story).appendingPathComponent("pending-pictures.json") }

    func queueScene(chapter: Int, turn: Int, scene: SceneLine) {
        addArt(PendingArt(chapter: chapter, turn: turn, scene: scene))
    }

    func queueSheet(_ key: String) {
        guard !artJobs.contains(where: { $0.key == key && $0.layer == nil && $0.promptID == nil && $0.draft != true && $0.plate == nil })
        else { return }
        forgetFailedSheet(key, layer: nil)
        insertBeforeScenes(PendingArt(key: key, look: visualGuide.entry(key)?.look))
    }

    /// A plate for an entry (Core/PlateRules.swift). Plates are PC work: the caller asks only on the PC.
    func queuePlate(_ key: String, role: Plate.Role) {
        guard !artJobs.contains(where: { $0.key == key && $0.plate == role && $0.promptID == nil }) else { return }
        if role == .turnaround { forgetFailedSheet(key, layer: nil) }       // it's the creature's sheet
        var job = PendingArt(key: key, look: visualGuide.entry(key)?.look)
        job.plate = role
        insertBeforeScenes(job)
    }

    /// Sheets and plates go before scenes that haven't gone to the PC yet, so those scenes can use them.
    private func insertBeforeScenes(_ job: PendingArt) {
        let at = artJobs.firstIndex { $0.key == nil && $0.promptID == nil && artTasks[$0.id] == nil } ?? artJobs.endIndex
        artJobs.insert(job, at: at)
        artChanged()
    }

    /// The PC paints plates; the phone and the web generator don't (klein 0-1 of 3, picture-foundation step 3b).
    var paintsPlates: Bool { phoneSettings.backend is QwenEditBackend && canMakeSheets }

    func addArt(_ job: PendingArt) {
        artJobs.append(job)
        artChanged()
    }

    /// Saves the list, updates what the story shows as painting, and starts whatever can start.
    func artChanged() {
        if artJobs.isEmpty { try? FileManager.default.removeItem(at: pendingURL) }
        else if let d = try? JSONEncoder().encode(artJobs) { try? d.write(to: pendingURL, options: .atomic) }
        if artJobs.isEmpty { pcUnreachable = false }
        illustrating = Set(artJobs.filter { $0.chapter == story.chapter && $0.redraw != true }.compactMap(\.turn))   // redraws keep showing the old picture
        paintingSheets = Set(artJobs.compactMap(\.key))
        if onPC, !artJobs.isEmpty { Task { await PCHelper.touch("comfy", near: phoneSettings.comfyBaseURL) } }
        pumpArt()
    }

    /// Pictures the PC has but the phone lost touch with are collected again after a short wait, while the app
    /// is open: before, they waited for the app to be reopened, so finished pictures (faces too) never arrived.
    func retryStalledSoon() {
        guard stalledRetry == nil else { return }
        stalledRetry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.stalledRetry = nil
            guard !self.stalled.isEmpty else { return }
            if UIApplication.shared.applicationState == .active { self.stalled = []; self.pumpArt() } else { self.retryStalledSoon() }
        }
    }

    /// Loads pictures still owed from earlier and checks on them (story opened, or back in the app).
    func collectFinishedPictures() {
        removePaintedFaces()
        if artJobs.isEmpty, let d = try? Data(contentsOf: pendingURL),
           let saved = try? JSONDecoder().decode([PendingArt].self, from: ReactionFaceRules.withoutFaceJobs(d)) {
            artJobs = saved.filter { Date().timeIntervalSince($0.created) < 86_400 }
        }
        stalled = []
        // Ones still talking to an address that's no longer set stop, and go to the new one.
        for (id, address) in artAddresses where address != phoneSettings.comfyBaseURL { artTasks[id]?.cancel() }
        artChanged()
    }

    func pumpArt() {
        guard phoneSettings.backend != nil else { return }      // nothing paints: the jobs wait, instead of starting over and over
        let limit = onPC ? 8 : 1                     // the web generator gets one at a time
        // A draft isn't used until kept; a plate isn't a scene's reference, except a creature's turnaround (its sheet).
        let sheetKeys = Set(artJobs.filter { $0.draft != true && ($0.plate == nil || $0.plate == .turnaround) }.compactMap(\.key))
        for job in artJobs where artTasks[job.id] == nil && !stalled.contains(job.id) {
            guard artTasks.count < limit else { return }
            // The painter and the check don't fit on the PC's graphics card together.
            if !sheetsBeingChecked.isEmpty, job.promptID == nil, onPC { continue }
            // A scene that hasn't gone yet waits for the sheets it will use: its focus people's and its place's.
            let focus = SceneShotRules.focus(job.sceneLine, onPC: phoneSettings.backend is QwenEditBackend)
            if job.key == nil, job.world == nil, job.promptID == nil,
               !sheetKeys.isDisjoint(with: focus + [job.place].compactMap { $0 }) { continue }
            let id = job.id
            if onPC { artAddresses[id] = phoneSettings.comfyBaseURL }
            artTasks[id] = Task { [weak self] in
                await self?.runArt(job)
                self?.artTasks[id] = nil
                self?.artAddresses[id] = nil
                self?.pumpArt()
            }
        }
    }

    func runArt(_ asked: PendingArt) async {
        guard let backend = phoneSettings.backend else { return }
        let address = phoneSettings.comfyBaseURL, startedOnPC = onPC
        let job = asked.promptID == nil ? notePaintedFrom(asked) : asked
        // Only the PC edits a sheet set aside for its background, and only while the sheet's words are the same.
        if job.repaints == nil || !(backend is QwenEditBackend) { rejectedSheets[job.id] = nil }
        // Asked for before the phone stopped painting: let go quietly, like a picture the PC lost.
        if backend is PhonePainter, phoneHoldsPictures { finishArt(job.id); return }
        // Checked again: a repaint, one from before the rule, or one the PC already has.
        if job.key == nil, job.world == nil, !allowsPicture(job.sceneLine, turn: job.turn ?? 0, chapter: job.chapter ?? story.chapter) {
            cancelArt(job)
            return
        }
        do {
            if let promptID = job.promptID {
                // Sent to the PC earlier: collect it.
                if let image = try await collect(promptID, tag: job.tag) {
                    if await setAside(image, job: job, by: "PC") { return }
                    attach(image, to: job, by: "PC")
                    mirror(image, job: job, prompt: nil, backend: backend, by: "PC")
                    // A new sheet to compare says so itself (keepDraft).
                    if Date().timeIntervalSince(job.created) > 120, job.draft != true {
                        let link = PictureNotice.link(world: job.world, key: job.key, chapter: job.chapter, turn: job.turn)
                        let name = job.world.flatMap { world.entry($0)?.name } ?? job.key.flatMap { sheetName($0) }
                        tell(PictureNotice.lateFromPC(link, name: name), opens: link)
                    }
                } else if PCReachRules.startsOver(sentTo: job.sentTo, onPC: onPC, now: phoneSettings.comfyBaseURL) {
                    forgetSent(job.id)
                } else {
                    finishArt(job.id)            // the PC no longer has it
                }
                return
            }
            var prompt: ImagePrompt
            if let entryID = job.world {
                guard let e = world.entry(entryID) else { finishArt(job.id); return }
                guard allowsLorePicture(e) else { finishArt(job.id); return }
                prompt = lorePrompt(e)
            } else if let key = job.key, let rejected = rejectedSheets[job.id] {
                guard canMakeSheets, let e = visualGuide.entry(key),
                      job.layer == nil || e.layers?.contains(where: { $0.id == job.layer }) == true else { finishArt(job.id); return }
                prompt = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [], references: [rejected], seed: 0, kind: .characterSheet)
                prompt.words = PictureCheckRules.mendPrompt
                prompt.size = SheetFixRules.size(width: rejected.width, height: rejected.height, pixels: 1280 * 832)
            } else if let key = job.key, job.fix != nil {
                guard canMakeSheets, let e = visualGuide.entry(key), let fix = fixPrompt(job, entry: e) else { finishArt(job.id); return }
                prompt = fix
            } else if let key = job.key, let id = job.layer {
                guard canMakeSheets, let e = visualGuide.entry(key), let layer = e.layers?.first(where: { $0.id == id }),
                      let p = layerPrompt(e, layer: layer) else { finishArt(job.id); return }
                prompt = p
            } else if let key = job.key, job.plate == .view {
                guard let p = viewJobPrompt(job, key: key) else { finishArt(job.id); return }
                prompt = p
            } else if let key = job.key, let role = job.plate {
                guard paintsPlates, let e = visualGuide.entry(key),
                      let words = PlateRules.words(for: role, entry: e, style: paintingStyle) else { finishArt(job.id); return }
                prompt = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [(e.name, e.look)], references: [], seed: 0,
                                     kind: PlateRules.isFigure(role) ? .characterSheet : .placeSheet)
                prompt.words = words
                prompt.size = PlateRules.size(role)
            } else if let key = job.key {
                guard canMakeSheets, let e = visualGuide.entry(key) else { finishArt(job.id); return }
                // The anchor's sheet: from the player's photo if there is one; a member of a made-up kind from
                // words, its kind's look and the traits every member shows (KindRules.memberSheetPrompt).
                let photo = e.kind == "character" ? characterPhoto(e) : nil
                let kind = photo == nil ? visualGuide.kind(of: e) : nil
                let figure = e.kind == "character" || e.kind == KindRules.kind
                prompt = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [(e.name, visualGuide.pictureLook(e, world: world, ownSheet: true, fromPhoto: photo != nil))],
                                     references: photo.map { [$0] } ?? [], seed: 0,
                                     kind: figure ? .characterSheet : .placeSheet)
                if let k = kind {
                    prompt.kindName = k.name
                    prompt.kindLook = k.look
                    prompt.mustShow = DossierRules.mustShowLine(kindName: k.name, look: k.look, card: k.card, own: e.traits)
                }
                // The phone paints a place from its building style's plate (klein 3/3 with it, 0/3 from words);
                // the PC paints places from words (Qwen copied the plate's towers, step 3b).
                if backend is PhonePainter, let arch = PlateRules.architecture(for: e, guide: visualGuide.entries),
                   let image = ImageFiles.cgImage(at: store.imageURL(arch.plate.file, story: story)) {
                    prompt.references = [image]
                    prompt.words = PlateRules.placeSheetPrompt(card: arch.design.look, place: e.look,
                                                               style: ArtStyleRules.forPainting(paintingStyle))
                }
            } else {
                prompt = scenePrompt(job.sceneLine, turn: job.turn ?? 0, chapter: job.chapter)
            }
            if prompt.kind == .characterSheet, let key = job.key, let e = visualGuide.entry(key), e.kind == "character", let l = prompt.looks.first {
                let start = e.layers?.first { $0.id == job.layer }?.start ?? e.firstMet ?? StoryMoment(chapter: 1)
                let who = person(e, look: l.look, at: start)
                prompt.facts = who.facts
                if !AdultLooks.isKnownAdult(who) { prompt.keepBodyPlain() }
            }
            prompt.jobTag = job.tag
            // Painted again after a failed check: a new seed (the PC picks its own each time; the phone uses this one).
            if let n = job.repaints, n > 0 { prompt.seed = prompt.seed &+ n &* 104_729 }
            let jobID = job.id
            prompt.onQueued = { [weak self] promptID in
                Task { @MainActor in self?.sentToPC(jobID, promptID: promptID, at: address) }
            }
            let fallback = job.key == nil       // the web generator can't draw from a picture
            let (image, by) = try await draw(prompt, with: backend, fallback: fallback)
            if await setAside(image, job: job, by: by) { return }
            attach(image, to: job, by: by)
            mirror(image, job: job, prompt: prompt, backend: backend, by: by)
        } catch {
            guard artJobs.contains(where: { $0.id == job.id }) else { return }     // cancelled meanwhile
            guard phoneSettings.backend != nil else { return }      // painting was turned off meanwhile: it waits
            let sent = artJobs.first { $0.id == job.id }?.promptID != nil
            switch PCReachRules.afterFailure(error, sent: sent, startedOnPC: startedOnPC, onPC: onPC,
                                             moved: address != phoneSettings.comfyBaseURL) {
            case .tryAgain: break            // the queue takes it up again as soon as this ends
            case .startOver: forgetSent(job.id)
            case .wait:
                if PCReachRules.isUnreachable(error) { pcUnreachable = true }
                stalled.insert(job.id)
                retryStalledSoon()
            case .drop:
                recordPicture(job, backend: nil, image: nil, outcome: StatsOutcome.of(error))
                finishArt(job.id)
                var what = job.key == nil ? "that scene" : job.fix != nil ? "that sheet fix" : "a reference sheet"
                if job.world != nil { what = "that lore picture" }
                report(error, what: what)
            }
        }
    }

    /// Waits for a job the PC already has: from its history while ComfyUI runs, or from its output folder
    /// through the PC helper after ComfyUI was stopped. nil when the PC has lost it. Throws when the PC can't be
    /// reached, so the job waits instead of being dropped.
    func collect(_ promptID: String, tag: String) async throws -> CGImage? {
        guard let url = phoneSettings.comfyBaseURL else { return nil }
        if let image = await PCHelper.picture(tagged: tag, near: url) { return image }
        let comfy = ComfyClient(baseURL: url)
        do {
            switch try await comfy.check(promptID) {
            case .done(let image): return image
            case .gone: return nil
            case .waiting: return try await comfy.wait(for: promptID)
            }
        } catch {
            guard PCReachRules.isUnreachable(error) || error is CancellationError else { return nil }
            if let image = await PCHelper.picture(tagged: tag, near: url) { return image }
            throw error
        }
    }

    func sentToPC(_ id: UUID, promptID: String, at address: URL?) {
        pcUnreachable = false
        guard let i = artJobs.firstIndex(where: { $0.id == id }) else { return }
        artJobs[i].promptID = promptID
        artJobs[i].sentTo = PCReachRules.mark(address)
        if artJobs[i].sent == nil { artJobs[i].sent = Date() }
        if let d = try? JSONEncoder().encode(artJobs) { try? d.write(to: pendingURL, options: .atomic) }
    }

    /// Back to waiting its turn, as if it was never sent (its task ends now, and the queue takes it up again).
    private func forgetSent(_ id: UUID) {
        guard let i = artJobs.firstIndex(where: { $0.id == id }) else { return }
        artJobs[i].promptID = nil
        artJobs[i].sent = nil
        artJobs[i].sentTo = nil
        artChanged()
    }

    func attach(_ image: CGImage, to job: PendingArt, by: String) {
        defer { finishArt(job.id) }
        records.usage.count(.picture)
        recordPicture(job, backend: by, image: image, outcome: .ok)
        if by == "PC" { pcUnreachable = false }
        if let entryID = job.world {
            do { try keepLorePicture(image, for: entryID) }
            catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
        } else if job.draft == true || paintsOverApproved(job) {
            if let key = job.key, job.draft != true {
                guard sheetDrafts[key] == nil else { repaintAfterDraft(key); return }
                staleSheets.remove(key)
            }
            do { try keepDraft(image, job: job) }
            catch { self.error = "Couldn't save that reference sheet: \(error.localizedDescription)" }
        } else if let key = job.key, let role = job.plate {
            do { try keepPlate(image, key: key, role: role, look: job.look ?? visualGuide.entry(key)?.look ?? "", label: job.viewLabel) }
            catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
        } else if let key = job.key, let layer = job.layer {
            do { try keepLayerSheet(image, key: key, layer: layer) }
            catch { self.error = "Couldn't save that reference sheet: \(error.localizedDescription)" }
        } else if let key = job.key {
            do { try keepSheet(image, key: key, look: job.look ?? visualGuide.entry(key)?.look ?? "") }
            catch { self.error = "Couldn't save that reference sheet: \(error.localizedDescription)" }
        } else if let chapter = job.chapter, let turn = job.turn {
            do { try keepPicture(image, chapter: chapter, turn: turn, scene: job.sceneLine, backend: by, redraw: job.redraw == true) }
            catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
        }
    }

    /// A sheet nobody asked for by hand doesn't take the place of one the host approved: it's shown beside it.
    private func paintsOverApproved(_ job: PendingArt) -> Bool {
        guard let key = job.key, job.layer == nil, job.plate == nil || job.plate == .turnaround,
              let e = visualGuide.entry(key) else { return false }
        return PictureMarks.replacesApproved(e, plate: job.plate)
    }

    func finishArt(_ id: UUID) {
        let promised = artJobs.first { $0.id == id && $0.repaintAfter == true }?.key
        artJobs.removeAll { $0.id == id }
        rejectedSheets[id] = nil
        stalled.remove(id)
        artChanged()
        if let promised { _ = repaintOrWait(promised) }   // the fix was cancelled or failed: nothing to compare first
    }

    /// Takes a picture off the list, and off the PC's queue if it's there.
    func cancelArt(_ job: PendingArt) {
        artTasks.removeValue(forKey: job.id)?.cancel()
        if let promptID = job.promptID, let url = phoneSettings.comfyBaseURL {
            Task { await ComfyClient(baseURL: url).cancel(promptID) }
        }
        finishArt(job.id)
    }

    /// What a scene shows while its picture is on the way.
    func paintStatus(chapter: Int, turn: Int) -> String {
        if wakingPC { return "Waking your PC..." }
        if onPC && pcUnreachable { return PCReachRules.short }
        guard let i = artJobs.firstIndex(where: { $0.chapter == chapter && $0.turn == turn }) else { return "Painting the scene..." }
        if !onPC || i == 0 { return "Painting the scene..." }
        return "Queued (\(Self.ordinal(i + 1)))"
    }

    nonisolated static func ordinal(_ n: Int) -> String {
        let tens = n % 100
        let suffix = (11...13).contains(tens) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        return "\(n)\(suffix)"
    }

    func draw(_ p: ImagePrompt, with backend: ImageBackend, fallback: Bool) async throws -> (CGImage, String) {
        if backend is PhonePainter { return (try await drawOnPhone(p, with: backend), backend.name) }
        do {
            if onPC {
                let up = await PCHelper.wake("comfy", near: phoneSettings.comfyBaseURL) { [weak self] in self?.wakingPC = true }
                wakingPC = false
                // The helper answered but couldn't start ComfyUI: said plainly, since Tailscale isn't the problem.
                guard up else { throw ImageError(message: "Your PC answered, but ComfyUI didn't start there within two minutes.") }
            }
            return (try await backend.generate(p), backend.name)
        } catch let e as URLError where PCReachRules.isUnreachable(e) && fallback && onPC && phoneSettings.comfyFallbackWeb {
            let web = PollinationsBackend()
            return (try await web.generate(p), web.name)
        }
    }

    /// The iPhone paints only while nothing is being read, since it borrows the voices' memory. If a voice
    /// needs to speak meanwhile, the picture stops, and starts again once the reading is over.
    private func drawOnPhone(_ p: ImagePrompt, with backend: ImageBackend) async throws -> CGImage {
        for _ in 0..<8 {
            while narrator.isSpeaking || phoneNarrator.preparing != nil || TTSHost.isPaused {
                try await Task.sleep(nanoseconds: 2_000_000_000)
            }
            do {
                return try await backend.generate(p)
            } catch PhonePainterError.paused {
                continue
            }
        }
        throw PhonePainterError.paused
    }

    /// Counts a picture for the anonymous stats (only once the player said yes; never waits). `backend` is the
    /// painter's name as `draw` gives it, or nil for a failure, which is put down to the painter picked in Settings.
    func recordPicture(_ job: PendingArt, backend: String?, image: CGImage?, outcome: StatsOutcome) {
        let painter: StatsPictureBackend
        if let backend {
            painter = backend == "PC" ? .pc : backend == PhonePainter().name ? .onPhone : .web
        } else {
            painter = settings.backendKind.stats
        }
        let sheet = job.key != nil
        let model: StatsPictureModel
        let steps: Int?
        switch painter {
        case .onPhone:
            model = .flux2Klein
            steps = sheet ? PhonePainter.sheetSteps : PhonePainter.steps
        case .pc where phoneSettings.comfyPreset == .qwenEdit:
            model = .qwenImageEdit
            steps = QwenEditBackend.steps
        case .pc:
            model = .custom
            steps = nil
        default:
            model = .other
            steps = nil
        }
        let kind: StatsPictureKind = sheet ? (visualGuide.entry(job.key ?? "")?.kind == "place" ? .place : .sheet)
            : job.world != nil ? .other : .scene
        let now = Date()
        let sent = artJobs.first { $0.id == job.id }?.sent ?? job.sent ?? job.created
        records.telemetry.record(.picture(kind: kind, backend: painter, model: model,
                                          width: image?.width ?? 0, height: image?.height ?? 0, steps: steps,
                                          waitSeconds: sent.timeIntervalSince(job.created), paintSeconds: now.timeIntervalSince(sent),
                                          outcome: outcome, redo: job.redraw == true || (job.draft == true && job.fix == nil)))
    }

    func report(_ error: Error, what: String) {
        if error is CancellationError { return }
        if PCReachRules.isUnreachable(error) {
            notice = "The picture generator isn't reachable, so \(what) wasn't painted."
        } else {
            self.error = "Couldn't paint \(what): \(error.localizedDescription)"
        }
    }

    // MARK: Pictures on the PC

    var picturesFromPC: Bool { onPC && phoneSettings.comfyBaseURL != nil }

    func pcPictures() async -> [PCHelper.PCPicture] { await PCHelper.pictures(near: phoneSettings.comfyBaseURL) }

    /// A small copy for the list of pictures on the PC (its tiles are about 150 points wide).
    func pcThumbnail(_ name: String) async -> CGImage? {
        await PCHelper.thumbnail(name, near: phoneSettings.comfyBaseURL, side: 400)
    }

    /// Puts a picture from the PC's output folder on a scene.
    func attachPCPicture(_ name: String, to entry: Entry) async {
        guard let turn = entry.dmTurn, let scene = entry.parsed?.scene else { return }
        guard let image = await PCHelper.picture(name, near: phoneSettings.comfyBaseURL) else {
            error = "Couldn't get that picture from your PC."
            return
        }
        do { try keepPicture(image, chapter: story.chapter, turn: turn, scene: scene, backend: "PC") }
        catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
    }

    /// Draws a reference sheet for a character, place or vehicle (again, if it has one). On the PC a kind's picture
    /// is its plate: a people's line-up, a creature's turnaround (which is also its sheet).
    func makeSheet(for key: String) {
        guard canMakeSheets, let e = visualGuide.entry(key) else { return }
        if paintsPlates, e.kind == KindRules.kind, let role = PlateRules.autoRole(for: e, guide: visualGuide.entries, world: world) {
            queuePlate(key, role: role)
            return
        }
        queueSheet(key)
    }

    var paintingStyle: String { visualGuide.style.isEmpty ? ImagePrompt.defaultStyle : visualGuide.style }

    /// Sheets and plates are checked before they're used (PictureCheckRules): one that fails gets two more tries at
    /// most, each checked the same way. True when this picture was set aside: the job starts over, a plate was
    /// dropped, a sheet was given up, or the job was cancelled during the check.
    func setAside(_ image: CGImage, job: PendingArt, by painter: String) async -> Bool {
        guard let key = job.key, job.fix == nil, job.draft != true else { return false }
        let writing = await TextCheck.hasWriting(image)
        let uneven = checksBackground(job, by: painter)
            ? await Task.detached(priority: .utility) { PictureCheckRules.hasUnevenBackground(image) }.value
            : false
        guard let now = artJobs.first(where: { $0.id == job.id }) else { return true }
        let first = rejectedSheets[job.id]
        // Only a sheet that would be kept is looked at for faults, and not the last try, which stays either way: the
        // check takes the PC's graphics card for a while.
        let faulty = (now.repaints ?? 0) < PictureCheckRules.repaints && sheetFate(now, writing: writing, uneven: uneven, mended: first != nil) == .keep
            ? await hasFaults(job, by: painter) : false
        guard let i = artJobs.firstIndex(where: { $0.id == job.id }) else { return true }
        switch sheetFate(artJobs[i], writing: writing, uneven: uneven, faulty: faulty, mended: first != nil) {
        case .keep:
            return false
        case .again(let next):
            replaceJob(at: i, with: next)
        case .edit(let next):
            // Always the first sheet that was set aside, so one edit isn't made on top of another.
            rejectedSheets[next.id] = first ?? image
            replaceJob(at: i, with: next)
        case .drop:
            finishArt(job.id)
        case .giveUp:
            noteFailedSheet(key, layer: job.layer)
            if let notice = failedSheetNotice(key, layer: job.layer) { tell(notice, opens: .look(key)) }
            finishArt(job.id)
        }
        return true
    }

    /// In its own place in the queue, so a scene waiting for this sheet keeps waiting.
    private func replaceJob(at i: Int, with next: PendingArt) {
        rejectedSheets[artJobs[i].id] = nil
        stalled.remove(artJobs[i].id)
        artJobs[i] = next
        artChanged()
    }

    /// The background is checked on what the PC paints on a plain one: characters' sheets and creatures' turnarounds.
    /// A change edited from a scene the host picked as the look's picture keeps that scene's background.
    private func checksBackground(_ job: PendingArt, by painter: String) -> Bool {
        phoneSettings.checkSheets && isFigureSheet(job, by: painter)
    }

    /// Has the PC's vision model look at the sheet, when that's switched on. A sheet it couldn't look at passes.
    private func hasFaults(_ job: PendingArt, by painter: String) async -> Bool {
        guard phoneSettings.checkFaults, isFigureSheet(job, by: painter), let e = job.key.flatMap({ visualGuide.entry($0) }) else { return false }
        let layer = e.layers?.first { $0.id == job.layer }
        // Someone turned into something else isn't held to the words for who they were.
        let look = visualGuide.resolved(e, at: layer?.start).look
        let wants = layer?.paint == .replace ? [:]
            : SheetCheckRules.wants(look: visualGuide.pictureLook(e, at: layer?.start, world: world),
                                    facts: person(e, look: look, at: layer?.start ?? e.firstMet).facts)
        sheetsBeingChecked.insert(job.id)
        defer {
            sheetsBeingChecked.remove(job.id)
            if sheetsBeingChecked.isEmpty { pumpArt() }
        }
        // Switched off or cancelled meanwhile, nobody waits for the answer and nothing is done with it.
        let id = job.id
        let wanted: @MainActor () -> Bool = { [weak self] in
            guard let self else { return false }
            return self.phoneSettings.checkFaults && self.artJobs.contains { $0.id == id }
        }
        let found = await PCHelper.checkSheet(tag: job.tag, wants: wants, near: phoneSettings.comfyBaseURL, wanted: wanted)
        return wanted() && found?.isEmpty == false
    }

    private func isFigureSheet(_ job: PendingArt, by painter: String) -> Bool {
        guard painter == "PC", let e = job.key.flatMap({ visualGuide.entry($0) }) else { return false }
        let kind = e.kind
        if e.sheet != true, e.layers?.first(where: { $0.id == job.layer })?.paint == .swap { return false }
        return (kind == "character" || kind == KindRules.kind) && (job.plate == nil || job.plate == .turnaround)
    }

    /// A sheet that failed the check, as long as the check applies: the PC paints, and it's switched on.
    func sheetFailed(_ key: String, layer: String? = nil) -> Bool {
        canMakeSheets && onPC && phoneSettings.checkSheets && failedSheet(key, layer: layer) != nil
    }

    /// What a look's row says when its own sheet failed the check, or the sheet of one of its changes.
    func failedSheetNote(_ e: VisualEntry) -> String? {
        if sheetFailed(e.key) { return "Its sheet didn't come out right" }
        return e.layers?.first { $0.secret != true && sheetFailed(e.key, layer: $0.id) }
            .map { "Its sheet for \($0.label) didn't come out right" }
    }

    /// The host asks for a failed sheet once more, checked like the first time.
    func paintAgain(_ key: String, layer: String? = nil) {
        guard canMakeSheets else { return }
        if let layer { queueLayerSheet(key, layer: layer) } else { makeSheet(for: key) }
    }

    /// Saves a plate on its entry, in place of the one it had in that role (deleted). A people's line-up becomes
    /// the kind's picture (shown, never a reference); a creature's turnaround becomes its sheet.
    func keepPlate(_ image: CGImage, key: String, role: Plate.Role, look: String, label: String? = nil) throws {
        let id = PlateRules.newID()
        let file = PlateRules.fileName(role, id: id)
        let data = PlateRules.isFigure(role) ? ImageFiles.png(SheetBackground.snapped(image))
                                             : ImageFiles.jpeg(image, quality: PlateRules.jpegQuality)
        guard let data else { throw DMError(message: "Couldn't encode the picture.") }
        try data.write(to: store.imageURL(file, story: story))
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else {
            try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
            return
        }
        var plates = visualGuide.entries[i].plates ?? []
        let engine = phoneSettings.backend is PhonePainter ? PlateRules.phoneEngine : PlateRules.pcEngine
        // Painted from the look it still has, or from one that changed meanwhile.
        let lookHash = visualGuide.entries[i].isLook(look) ? visualGuide.entries[i].pictureHash : PlateRules.lookHash(look)
        if role == .view {
            // A place keeps several views; a new one waits for the host to keep it (PlaceViews.swift).
            plates.append(Plate(id: id, role: .view, file: file, lookHash: lookHash, label: label,
                                draft: true, engine: engine, kept: Date()))
            visualGuide.entries[i].plates = plates
            store.saveVisualGuide(visualGuide, for: story)
            return
        }
        for old in plates where old.role == role {
            try? FileManager.default.removeItem(at: store.imageURL(old.file, story: story))
        }
        plates.removeAll { $0.role == role }
        plates.append(Plate(id: id, role: role, file: file, lookHash: lookHash, engine: engine, kept: Date()))
        visualGuide.entries[i].plates = plates
        if role == .lineup || role == .turnaround {
            let old = visualGuide.entries[i].referenceImage
            deleteKindPicture(old)
            if let old, old.hasPrefix("sheet-") { try? FileManager.default.removeItem(at: store.imageURL(old, story: story)) }
            visualGuide.entries[i].referenceImage = file
            visualGuide.entries[i].sheet = role == .turnaround
            if visualGuide.entries[i].isLook(look) { staleSheets.remove(key) }
        }
        store.saveVisualGuide(visualGuide, for: story)
        if role == .turnaround { repaintChanges(of: key) }
        // The look changed while its line-up was being painted. The members were asked about when it changed.
        if role == .lineup, visualGuide.entry(key)?.isLook(look) == false { offerLateLineup(of: key) }
    }

    /// The anchor's sheet is a new picture: the changes whose sheets were edited from the old one are painted again.
    /// Each keeps its old sheet until its new one is there (keepLayerSheet).
    func repaintChanges(of key: String) {
        guard canMakeSheets, phoneSettings.autoSheets, let e = visualGuide.entry(key) else { return }
        for id in LayerSheetRules.followTheAnchor(e.layers ?? [], now: storyNow) { queueLayerSheet(key, layer: id) }
    }

    /// Characters without a reference picture get a sheet, once, when the PC draws the pictures.
    func makeMissingSheets() {
        adoptPlayerPhotos()
        linkCharacters()
        guard canMakeSheets, phoneSettings.autoSheets else { return }
        let figures = visualGuide.entries.filter { $0.kind == "character" || $0.kind == KindRules.kind }
        for key in figures.map(\.key) {
            guard let e = visualGuide.entry(key), !sheetsTried.contains(key), !sheetFailed(key) else { continue }
            // On the PC a people gets its line-up when it has none, unless the host picked its picture (a "kind-"
            // file); one painted from an earlier look waits for the host's yes (offerRepaint). A creature's turnaround is its sheet: painted like one, when it
            // has none (a line-up from when it was filed as a people isn't one) or its look changed (a sheet the
            // host already has is kept).
            if paintsPlates, e.kind == KindRules.kind, let role = PlateRules.autoRole(for: e, guide: visualGuide.entries, world: world) {
                let wanted = role == .lineup
                    ? PlateRules.plate(.lineup, of: e) == nil
                        && !PictureMarks.guards(e.referenceImage, of: e) && !(e.referenceImage?.hasPrefix(Self.kindPicturePrefix) ?? false)
                    : PictureMarks.wantsTurnaround(e, stale: staleSheets.contains(key))
                guard wanted else { continue }
                if role == .turnaround, sheetDrafts[key] != nil, PictureMarks.replacesApproved(e, plate: role) {
                    repaintAfterDraft(key)
                    continue
                }
                sheetsTried.insert(key)
                queuePlate(key, role: role)
                continue
            }
            guard e.referenceImage == nil || staleSheets.contains(key) else { continue }
            if sheetDrafts[key] != nil, PictureMarks.replacesApproved(e) {
                repaintAfterDraft(key)
                continue
            }
            sheetsTried.insert(key)
            makeSheet(for: key)
        }
        // A building style used by a place gets its architecture plate, which the phone paints that place from.
        if paintsPlates {
            let used = Set(visualGuide.entries.filter { $0.kind == "place" }.flatMap { ($0.shares ?? []).map(\.key) })
            for e in visualGuide.entries where used.contains(e.key) && !sheetsTried.contains(e.key + "#plate") {
                guard PlateRules.autoRole(for: e, guide: visualGuide.entries, world: world) == .architecture,
                      PlateRules.usable(.architecture, of: e) == nil,
                      !PictureMarks.guards(PlateRules.plate(.architecture, of: e)?.file, of: e) else { continue }
                sheetsTried.insert(e.key + "#plate")
                queuePlate(e.key, role: .architecture)
            }
        }
        // Changes that need a sheet of their own (a new body, swapped traits) get one once the anchor has one.
        for e in visualGuide.entries where e.referenceImage != nil || e.kind == "character" {
            for l in e.layers ?? [] where l.sheet == nil && l.paint != .onTop && l.secret != true && !sheetsTried.contains(e.key + "#" + l.id) {
                if l.paint != .replace, e.referenceImage == nil { continue }
                if l.paint == .swap, LayerSheetRules.changes(l.sets ?? [:]).isEmpty { continue }      // only a weight
                if sheetFailed(e.key, layer: l.id) { continue }
                sheetsTried.insert(e.key + "#" + l.id)
                queueLayerSheet(e.key, layer: l.id)
            }
        }
    }

    func keepSheet(_ image: CGImage, key: String, look: String) throws {
        guard let png = ImageFiles.png(SheetBackground.snapped(image)) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = "sheet-\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        deleteKindPicture(visualGuide.entries[i].referenceImage)
        if let old = visualGuide.entries[i].referenceImage, old.hasPrefix("sheet-") {
            try? FileManager.default.removeItem(at: store.imageURL(old, story: story))
        }
        visualGuide.entries[i].referenceImage = file
        visualGuide.entries[i].sheet = true
        if visualGuide.entries[i].isLook(look) { staleSheets.remove(key) }
        store.saveVisualGuide(visualGuide, for: story)
        repaintChanges(of: key)
    }

    /// Called when Apple's Image Playground sheet hands back a picture.
    func appleSheetFinished(_ request: AppleSheetRequest, imageURL: URL) {
        appleSheet = nil
        guard let image = ImageFiles.cgImage(at: imageURL) else {
            error = "Couldn't read the picture from Image Playground."
            records.telemetry.record(.picture(kind: .scene, backend: .apple, model: .apple, width: 0, height: 0, steps: nil,
                                              waitSeconds: 0, paintSeconds: 0, outcome: .failed, redo: false))
            return
        }
        records.usage.count(.picture)
        // Apple's sheet is the player's own time, so no wait or painting time is counted.
        records.telemetry.record(.picture(kind: .scene, backend: .apple, model: .apple, width: image.width, height: image.height,
                                          steps: nil, waitSeconds: 0, paintSeconds: 0, outcome: .ok, redo: false))
        do { try keepPicture(image, chapter: request.chapter, turn: request.turn, scene: request.scene, backend: "Apple") }
        catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
    }

    /// A scene's picture came in. With one already in use it waits beside it as a draft; a redraw replaces it
    /// (ScenePicks.swift).
    func keepPicture(_ image: CGImage, chapter: Int, turn: Int, scene: SceneLine, backend: String, redraw: Bool = false) throws {
        guard let png = ImageFiles.png(image) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = "\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        addScenePicture(Illustration(chapter: chapter, turn: turn, scene: scene.scene, cast: scene.cast,
                                     place: scene.place, shot: scene.shot, focus: scene.focus, view: scene.view,
                                     file: file, backend: backend), redraw: redraw)
    }

    /// Makes a picture the reference for a character, place or vehicle, so later scenes match it.
    func useAsReference(_ picture: Illustration, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        deleteKindPicture(visualGuide.entries[i].referenceImage)
        visualGuide.entries[i].referenceImage = picture.file
        visualGuide.entries[i].sheet = false
        staleSheets.remove(key)
        store.saveVisualGuide(visualGuide, for: story)
    }

    func imageURL(_ p: Illustration) -> URL { store.imageURL(p.file, story: story) }
    func imageURL(file: String) -> URL { store.imageURL(file, story: story) }
}
