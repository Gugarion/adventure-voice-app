import CoreGraphics
import UIKit
import Foundation
import Vision

// Pictures for the story: scene illustrations, reference sheets, the queue of pictures painting on the PC
// (kept with the story, so they finish even after the app closes) and pictures picked from the PC.
// The stored state is in GameSession.swift (extensions can't hold it).
extension GameSession {
    // MARK: Illustrations

    func illustrate(_ entry: Entry) {
        guard let turn = entry.dmTurn, let scene = entry.parsed?.scene else { return }
        let chapter = story.chapter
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
        let focus = SceneShotRules.focus(scene)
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
        let inView = sceneEntries(scene).map { e in (key: e.key, look: inViewLook(e, at: moment)) }
        // A stable seed per story keeps the web generator's look steady for a first picture. A repaint gets a
        // fresh one: only one earlier picture is kept now, so counting them would give the same seed every time.
        let storySeed = story.id.uuidString.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 900_000_000 }
        let repaint = !pictures(chapter: chapter, turn: turn).isEmpty
        var prompt = ImagePrompt(scene: scene.scene, style: visualGuide.style,
                                 looks: inView.map { ($0.look.name, $0.look.look) },
                                 references: [], seed: repaint ? Int.random(in: 1..<900_000_000) : storySeed + 1)
        let focus = SceneShotRules.focus(scene)
        prompt.shot = SceneShotRules.shot(scene.shot)
        let others = inView.filter { $0.key != scene.place && !focus.contains($0.key) }
        prompt.background = SceneShotRules.describesEveryone(scene) ? [] : others.map { $0.look.name }
        prompt.placeName = inView.first { $0.key == scene.place }?.look.name
        prompt.crowds = crowdLines(scene)
        for e in inView where prompt.references.count < 3 && (focus.contains(e.key) || e.key == scene.place) {
            guard let file = e.look.era.referenceImage, let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) else { continue }
            prompt.references.append(image)
            prompt.referenceLooks.append((e.look.name, e.look.look))
            prompt.referenceKeys.append(e.key)
        }
        return prompt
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
    private func inViewLook(_ e: VisualEntry, at m: StoryMoment) -> (name: String, era: (look: String, referenceImage: String?), look: String) {
        let r = visualGuide.resolved(e, at: m)
        return (name: e.name, era: (r.look, e.referenceImage(for: r)), look: visualGuide.pictureLook(e, at: m, world: world))
    }

    /// A member's kind and the head of its reference picture, to paint the member's own sheet from.
    func kindSheet(_ e: VisualEntry) -> (name: String, image: CGImage)? {
        // A human kind has no species marks to carry, only a face: with its head as picture 1 the painter copied
        // that face, sex and ears onto every member (a young woman painted as the kind's bearded man in 3 of 3;
        // from words alone 3 of 3 right, PC test, Qwen Image Edit, 2026-12-11). Non-human kinds keep it.
        guard let k = visualGuide.kind(of: e), !KindRules.isHuman(k.name), let file = k.referenceImage,
              let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) else { return nil }
        // A picture the player gave is used whole; a painted sheet only by the front view's head.
        guard k.sheet == true else { return (k.name, image) }
        return (k.name, Self.kindHead(image) ?? image)
    }

    // MARK: Painting queue
    //
    // Pictures from the PC take a minute or two each. Every request is kept (nothing is replaced) and saved
    // with the story, so the story goes on and pictures fill in as they finish, even after the app was
    // closed or in the background. With the PC, jobs go straight into ComfyUI's own queue, which paints them
    // in order; a scene only waits for reference sheets of its cast that are still being drawn.


    /// A change's own sheet (Core/Dossier.swift): a whole new body from words with the kept traits written out;
    /// swapped traits, or a look an older story restated, edited from the anchor's sheet (picture 1) so it's
    /// clearly the same one. Nil when the layer needs no sheet (a change on top of the look).
    func layerPrompt(_ e: VisualEntry, layer: LookLayer) -> ImagePrompt? {
        let figure = e.kind == "character" || e.kind == KindRules.kind
        let anchor = e.referenceImage.flatMap { ImageFiles.cgImage(at: store.imageURL($0, story: story)) }
        var p = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [], references: [], seed: 0,
                            kind: figure ? .characterSheet : .placeSheet)
        let r = visualGuide.resolved(e, at: layer.start)
        switch layer.paint {
        case .onTop: return nil
        case .replace:
            p.layerSheet = .form
            p.looks = [(e.name, r.look)]
        case .swap:
            p.layerSheet = .swap(LayerSheetRules.changes(layer.sets ?? [:]))
            p.looks = [(e.name, visualGuide.pictureLook(e, at: layer.start, world: world))]
            p.references = anchor.map { [$0] } ?? []
        case .restated:
            p.layerSheet = .restated
            p.looks = [(e.name, visualGuide.pictureLook(e, at: layer.start, world: world))]
            p.references = anchor.map { [$0] } ?? []
        }
        return p
    }

    /// Paints a change's own sheet.
    func queueLayerSheet(_ key: String, layer: String) {
        guard !artJobs.contains(where: { $0.key == key && $0.layer == layer && $0.promptID == nil }) else { return }
        var job = PendingArt(key: key)
        job.layer = layer
        let at = artJobs.firstIndex { $0.key == nil && $0.promptID == nil && artTasks[$0.id] == nil } ?? artJobs.endIndex
        artJobs.insert(job, at: at)
        artChanged()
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
        guard !artJobs.contains(where: { $0.key == key && $0.promptID == nil && $0.draft != true }) else { return }
        // Sheets go before scenes that haven't gone to the PC yet, so those scenes can use them.
        let job = PendingArt(key: key, look: visualGuide.entry(key)?.look)
        let at = artJobs.firstIndex { $0.key == nil && $0.promptID == nil && artTasks[$0.id] == nil } ?? artJobs.endIndex
        artJobs.insert(job, at: at)
        artChanged()
    }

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
        artChanged()
    }

    func pumpArt() {
        let limit = onPC ? 8 : 1                     // the web generator gets one at a time
        let sheetKeys = Set(artJobs.filter { $0.draft != true }.compactMap(\.key))    // a draft isn't used until kept
        for job in artJobs where artTasks[job.id] == nil && !stalled.contains(job.id) {
            guard artTasks.count < limit else { return }
            // A scene that hasn't gone yet waits for the sheets it will use: its focus people's and its place's.
            if job.key == nil, job.world == nil, job.promptID == nil,
               !sheetKeys.isDisjoint(with: SceneShotRules.focus(job.sceneLine) + [job.place].compactMap { $0 }) { continue }
            let id = job.id
            artTasks[id] = Task { [weak self] in
                await self?.runArt(job)
                self?.artTasks[id] = nil
                self?.pumpArt()
            }
        }
    }

    func runArt(_ job: PendingArt) async {
        guard let backend = phoneSettings.backend else { return }
        // Asked for before the phone stopped painting: let go quietly, like a picture the PC lost.
        if backend is PhonePainter, phoneHoldsPictures { finishArt(job.id); return }
        do {
            if let promptID = job.promptID {
                // Sent to the PC earlier: collect it.
                if let image = try await collect(promptID, tag: job.tag) {
                    attach(image, to: job, by: "PC")
                    mirror(image, job: job, prompt: nil, backend: backend, by: "PC")
                    // A new sheet to compare says so itself (keepDraft).
                    if Date().timeIntervalSince(job.created) > 120, job.draft != true {
                        let link = PictureNotice.link(world: job.world, key: job.key, chapter: job.chapter, turn: job.turn)
                        let name = job.world.flatMap { world.entry($0)?.name } ?? job.key.flatMap { visualGuide.entry($0)?.name }
                        tell(PictureNotice.lateFromPC(link, name: name), opens: link)
                    }
                } else {
                    finishArt(job.id)            // the PC no longer has it
                }
                return
            }
            var prompt: ImagePrompt
            if let entryID = job.world {
                guard let e = world.entry(entryID) else { finishArt(job.id); return }
                prompt = lorePrompt(e)
            } else if let key = job.key, job.fix != nil {
                guard canMakeSheets, let e = visualGuide.entry(key), let fix = fixPrompt(job, entry: e) else { finishArt(job.id); return }
                prompt = fix
            } else if let key = job.key, let id = job.layer {
                guard canMakeSheets, let e = visualGuide.entry(key), let layer = e.layers?.first(where: { $0.id == id }),
                      let p = layerPrompt(e, layer: layer) else { finishArt(job.id); return }
                prompt = p
            } else if let key = job.key {
                guard canMakeSheets, let e = visualGuide.entry(key) else { finishArt(job.id); return }
                // The anchor's sheet: from the player's photo if there is one, or for a member of a made-up kind,
                // from the kind's sheet with the traits every member shows.
                let photo = e.kind == "character" ? characterPhoto(e) : nil
                let kind = photo == nil ? kindSheet(e) : nil
                let figure = e.kind == "character" || e.kind == KindRules.kind
                var look = visualGuide.pictureLook(e, world: world)
                // A human kind's member is painted from words (see kindSheet): its traits every member shows go in them.
                if photo == nil, kind == nil, let k = visualGuide.kind(of: e), KindRules.isHuman(k.name),
                   let line = DossierRules.mustShowLine(kindName: k.name, card: k.card) {
                    look += (look.isEmpty ? "" : " ") + line
                }
                prompt = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [(e.name, look)],
                                     references: (photo ?? kind?.image).map { [$0] } ?? [], seed: 0,
                                     kind: figure ? .characterSheet : .placeSheet)
                prompt.kindName = kind?.name
                if kind != nil, let k = visualGuide.kind(of: e) {
                    prompt.kindLook = k.look
                    prompt.mustShow = DossierRules.mustShowLine(kindName: k.name, card: k.card)
                    prompt.memberVaries = DossierRules.varyingKeys(k.card)
                }
            } else {
                prompt = scenePrompt(job.sceneLine, turn: job.turn ?? 0, chapter: job.chapter)
            }
            prompt.jobTag = job.tag
            let jobID = job.id
            prompt.onQueued = { [weak self] promptID in
                Task { @MainActor in self?.sentToPC(jobID, promptID: promptID) }
            }
            let fallback = job.key == nil       // the web generator can't draw from a picture
            let (image, by) = try await draw(prompt, with: backend, fallback: fallback)
            attach(image, to: job, by: by)
            mirror(image, job: job, prompt: prompt, backend: backend, by: by)
        } catch {
            guard artJobs.contains(where: { $0.id == job.id }) else { return }     // cancelled meanwhile
            let sent = artJobs.first { $0.id == job.id }?.promptID != nil
            if PCReachRules.keepsWaiting(onPC: onPC, error: error) || (sent && error is CancellationError) {
                // Not sent yet: it waits for the PC (never another painter, never a smaller picture).
                // Sent already: the PC has it, so it's collected once the phone can reach the PC again.
                if PCReachRules.isUnreachable(error) { pcUnreachable = true }
                stalled.insert(job.id)
                retryStalledSoon()
            } else {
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

    func sentToPC(_ id: UUID, promptID: String) {
        pcUnreachable = false
        guard let i = artJobs.firstIndex(where: { $0.id == id }) else { return }
        artJobs[i].promptID = promptID
        if artJobs[i].sent == nil { artJobs[i].sent = Date() }
        if let d = try? JSONEncoder().encode(artJobs) { try? d.write(to: pendingURL, options: .atomic) }
    }

    func attach(_ image: CGImage, to job: PendingArt, by: String) {
        defer { finishArt(job.id) }
        records.usage.count(.picture)
        recordPicture(job, backend: by, image: image, outcome: .ok)
        if by == "PC" { pcUnreachable = false }
        if let entryID = job.world {
            do { try keepLorePicture(image, for: entryID) }
            catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
        } else if job.draft == true {
            do { try keepDraft(image, job: job) }
            catch { self.error = "Couldn't save that reference sheet: \(error.localizedDescription)" }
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

    func finishArt(_ id: UUID) {
        artJobs.removeAll { $0.id == id }
        stalled.remove(id)
        artChanged()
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

    /// Draws a reference sheet for a character, place or vehicle (again, if it has one).
    func makeSheet(for key: String) {
        guard canMakeSheets, visualGuide.entry(key) != nil else { return }
        queueSheet(key)
    }

    /// Characters without a reference picture get a sheet, once, when the PC draws the pictures.
    func makeMissingSheets() {
        adoptPlayerPhotos()
        linkCharacters()
        guard canMakeSheets, phoneSettings.autoSheets else { return }
        let figures = visualGuide.entries.filter { $0.kind == "character" || $0.kind == KindRules.kind }
        for key in KindRules.sheetOrder(figures.map { (key: $0.key, kind: $0.kind) }) {
            guard let e = visualGuide.entry(key), e.referenceImage == nil || staleSheets.contains(key), !sheetsTried.contains(key) else { continue }
            sheetsTried.insert(key)
            makeSheet(for: key)
        }
        // Changes that need a sheet of their own (a new body, swapped traits) get one once the anchor has one.
        for e in visualGuide.entries where e.referenceImage != nil || e.kind == "character" {
            for l in e.layers ?? [] where l.sheet == nil && l.paint != .onTop && l.secret != true && !sheetsTried.contains(e.key + "#" + l.id) {
                if l.paint != .replace, e.referenceImage == nil { continue }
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
        if visualGuide.entries[i].look == look { staleSheets.remove(key) }
        store.saveVisualGuide(visualGuide, for: story)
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
                                     place: scene.place, shot: scene.shot, focus: scene.focus,
                                     file: file, backend: backend), redraw: redraw)
    }

    func pictures(chapter: Int, turn: Int) -> [Illustration] {
        illustrations.filter { $0.chapter == chapter && $0.turn == turn }
    }

    /// Makes a picture the reference for a character, place or vehicle, so later scenes match it.
    func useAsReference(_ picture: Illustration, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        deleteKindPicture(visualGuide.entries[i].referenceImage)
        visualGuide.entries[i].referenceImage = picture.file
        visualGuide.entries[i].sheet = false
        staleSheets.remove(key)
        store.saveVisualGuide(visualGuide, for: story)
        repaintMembers(of: key)
    }

    func imageURL(_ p: Illustration) -> URL { store.imageURL(p.file, story: story) }
    func imageURL(file: String) -> URL { store.imageURL(file, story: story) }
}

extension GameSession {
    /// The head and shoulders of a kind sheet's front view, scaled up (KindRules.headCrop).
    nonisolated static func kindHead(_ sheet: CGImage) -> CGImage? {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: sheet, options: [:]).perform([request])
        let faces = (request.results ?? []).map(\.boundingBox)
        let square = KindRules.headCrop(width: sheet.width, height: sheet.height, faces: faces)
        guard let crop = sheet.cropping(to: square) else { return nil }
        let side = KindRules.headSide
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: side, height: side))
        return ctx.makeImage()
    }
}
