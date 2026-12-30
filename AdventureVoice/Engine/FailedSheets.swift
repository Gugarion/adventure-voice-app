import Foundation

// What happens to a character sheet that fails the picture check (Core/PictureCheckRules.swift). One that failed every
// time is remembered with the story, so it isn't painted again at every start, and the look's page says so and offers
// "Paint again".
extension GameSession {
    /// The failed sheet of a look, or of one of its changes, while the record still counts.
    func failedSheet(_ key: String, layer: String? = nil) -> FailedSheet? {
        failedSheets.first { $0.key == key && $0.layer == layer && stillHolds($0) }
    }

    /// Remembers that a sheet failed its last try.
    func noteFailedSheet(_ key: String, layer: String?) {
        guard let now = paintedFrom(key, layer: layer) else { return }
        failedSheets.removeAll { $0.key == key && $0.layer == layer }
        failedSheets.append(FailedSheet(key: key, layer: layer, look: now.look, style: visualGuide.style, picture: now.picture))
        store.saveFailedSheets(failedSheets, for: story)
    }

    /// The sheet is asked for again: the old failure no longer counts.
    func forgetFailedSheet(_ key: String, layer: String?) {
        guard failedSheets.contains(where: { $0.key == key && $0.layer == layer }) else { return }
        failedSheets.removeAll { $0.key == key && $0.layer == layer }
        store.saveFailedSheets(failedSheets, for: story)
    }

    /// Reads the story's failed sheets and lets go of those whose look, style or picture has changed since.
    func loadFailedSheets() {
        let kept = store.failedSheets(for: story)
        failedSheets = kept.filter(stillHolds)
        if failedSheets != kept { store.saveFailedSheets(failedSheets, for: story) }
    }

    // MARK: A sheet that failed just now

    /// What a sheet would be painted from now, as one mark; nil when the look or the change is gone.
    func sheetMark(_ key: String, layer: String?) -> String? {
        paintedFrom(key, layer: layer).map { FailedSheet.mark(look: $0.look, style: visualGuide.style) + "|" + ($0.picture ?? "") }
    }

    /// Whether a mark is of what the sheet would be painted from now, or would have been before the app took what
    /// varies out of the people's look: that alone makes no new sheet.
    private func isMark(_ mark: String, of key: String, layer: String?) -> Bool {
        guides(for: key).contains { g in
            paintedFrom(key, layer: layer, in: g).map { FailedSheet.mark(look: $0.look, style: g.style) + "|" + ($0.picture ?? "") } == mark
        }
    }

    /// The looks of now, then those with this entry's people as it was before each move.
    private func guides(for key: String) -> [VisualGuide] {
        let now = visualGuide
        guard let people = now.entry(key).flatMap({ $0.kind == KindRules.kind ? $0 : now.kind(of: $0) }),
              let i = now.entries.firstIndex(where: { $0.key == people.key }) else { return [now] }
        return [now] + people.beforeMoves.map { var g = now; g.entries[i] = $0; return g }
    }

    /// Notes on a sheet's job what it's painted from, right before its words are made. If that changed since its last
    /// try, it's a new sheet: its tries start over, under a new tag, so a picture of the old words the PC still
    /// finishes isn't taken for it.
    func notePaintedFrom(_ job: PendingArt) -> PendingArt {
        guard let key = job.key, job.fix == nil, job.draft != true, job.plate == nil || job.plate == .turnaround,
              let i = artJobs.firstIndex(where: { $0.id == job.id }), let now = sheetMark(key, layer: job.layer) else { return job }
        if let before = artJobs[i].paintedFrom, !isMark(before, of: key, layer: job.layer) {
            artJobs[i].repaints = nil
            artJobs[i].tag = PendingArt().tag
        }
        artJobs[i].paintedFrom = now
        if artJobs[i].look != nil { artJobs[i].look = visualGuide.entry(key)?.look }
        return artJobs[i]
    }

    enum SheetFate: Equatable {
        case keep, drop, giveUp
        /// The job of the next try, painted anew or edited from the first sheet that failed.
        case again(PendingArt), edit(PendingArt)
    }

    /// What becomes of a checked sheet or plate. One that failed is let go when its look or change is gone, or when
    /// another job paints the same picture; and when its words, style or pictures changed meanwhile, its tries start over.
    func sheetFate(_ job: PendingArt, writing: Bool, uneven: Bool, faulty: Bool = false, mended: Bool) -> SheetFate {
        // A creature's picture from all sides counts as a sheet: a plate still written on after its last try is let
        // go, and this one would be painted again at every start of the app.
        let plate = job.plate != nil && job.plate != .turnaround
        let outcome = PictureCheckRules.outcome(writing: writing, uneven: uneven, faulty: faulty, done: job.repaints ?? 0,
                                                plate: plate, person: showsAPerson(job), mended: mended)
        if outcome == .keep { return .keep }
        guard outcome != .drop, let key = job.key, sheetMark(key, layer: job.layer) != nil, !hasTwin(job, key: key) else { return .drop }
        if let before = job.paintedFrom, !isMark(before, of: key, layer: job.layer) {
            var new = job.again()
            new.repaints = nil
            new.paintedFrom = nil
            return .again(new)
        }
        switch outcome {
        case .repaint: return .again(job.again())
        case .edit: return .edit(job.again())
        default: return .giveUp
        }
    }

    /// Whether the sheet shows a person, whose background can be edited (`SheetSubject`). A change that gives someone
    /// a whole other body may give them an animal's.
    private func showsAPerson(_ job: PendingArt) -> Bool {
        guard job.plate == nil, let e = job.key.flatMap({ visualGuide.entry($0) }),
              e.kind == "character" || e.kind == KindRules.kind else { return false }
        let change = job.layer.flatMap { id in e.layers?.first { $0.id == id } }
        if change?.paint == .replace { return false }
        var subject = SheetSubject(look: e.look, page: NamePages.entry(for: e, in: world)?.kind)
        if let kind = e.kind == KindRules.kind ? e : visualGuide.kind(of: e) {
            subject.kind = .init(name: kind.name, look: kind.look, mustShow: kind.card?.mustShow ?? [],
                                 page: NamePages.entry(for: kind, in: world)?.kind)
        } else if let named = e.species { subject.kind = .init(name: named) }
        return subject.isPerson
    }

    /// Whether another job paints the same picture from the words of now, or hasn't started yet and will.
    private func hasTwin(_ job: PendingArt, key: String) -> Bool {
        artJobs.contains {
            $0.id != job.id && $0.key == job.key && $0.layer == job.layer && $0.plate == job.plate && $0.viewLabel == job.viewLabel
                && $0.fromPicture == job.fromPicture && $0.fix == nil && $0.draft != true
                && ($0.paintedFrom.map { isMark($0, of: key, layer: job.layer) } ?? true)
        }
    }

    /// The name a sheet's job goes by on the host's screen; nil for someone they haven't met.
    func sheetName(_ key: String) -> String? { hostLooks.first { $0.key == key }?.name }

    /// The host's note about a sheet that was given up. None about a look or a change they don't know of.
    func failedSheetNotice(_ key: String, layer id: String?) -> String? {
        guard let e = hostLooks.first(where: { $0.key == key }) else { return nil }
        guard let id else { return "\(e.name)'s new reference sheet didn't come out right, so it wasn't kept." }
        guard let l = visualGuide.entry(key)?.layers?.first(where: { $0.id == id }), l.secret != true else { return nil }
        return "\(e.name)'s new sheet for \"\(l.label)\" didn't come out right, so it wasn't kept."
    }

    private func stillHolds(_ f: FailedSheet) -> Bool {
        guides(for: f.key).contains { g in
            paintedFrom(f.key, layer: f.layer, in: g).map { f.holds(look: $0.look, style: g.style, picture: $0.picture) } ?? false
        }
    }

    /// The words a sheet is painted from now and the picture in use. A change's sheet is edited from the look's own
    /// sheet, so both pictures count for it. What the app fills in for a body is no other look (fromPhoto leaves it out).
    private func paintedFrom(_ key: String, layer id: String?, in other: VisualGuide? = nil) -> (look: String, picture: String?)? {
        let guide = other ?? visualGuide
        guard let e = guide.entry(key) else { return nil }
        guard let id else { return (guide.pictureLook(e, world: world, fromPhoto: true), e.referenceImage) }
        guard let l = e.layers?.first(where: { $0.id == id }) else { return nil }
        return (guide.pictureLook(e, at: l.start, world: world, fromPhoto: true),
                [e.referenceImage, l.sheet].map { $0 ?? "" }.joined(separator: "|"))
    }
}

extension StoryStore {
    private func failedSheetsURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent(FailedSheet.fileName) }

    func failedSheets(for s: StoryMeta) -> [FailedSheet] {
        guard let d = try? Data(contentsOf: failedSheetsURL(s)) else { return [] }
        return (try? JSONDecoder().decode([FailedSheet].self, from: d)) ?? []
    }

    func saveFailedSheets(_ list: [FailedSheet], for s: StoryMeta) {
        let url = failedSheetsURL(s)
        if list.isEmpty { try? FileManager.default.removeItem(at: url); return }
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: url, options: .atomic) }
    }
}

extension PendingArt {
    /// The same picture as a new job, to be painted once more with a new seed.
    func again() -> PendingArt {
        let new = PendingArt()
        var job = self
        job.id = new.id
        job.tag = new.tag
        job.created = new.created
        job.promptID = nil
        job.sent = nil
        job.repaints = (repaints ?? 0) + 1
        return job
    }
}
