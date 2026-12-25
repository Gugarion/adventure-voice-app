import Foundation

// Character sheets that failed the picture check every time (Core/PictureCheckRules.swift). They're remembered with
// the story, so they aren't painted again at every start, and the look's page says so and offers "Paint again".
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

    private func stillHolds(_ f: FailedSheet) -> Bool {
        guard let now = paintedFrom(f.key, layer: f.layer) else { return false }
        return f.holds(look: now.look, style: visualGuide.style, picture: now.picture)
    }

    /// The words a sheet is painted from now and the picture in use. A change's sheet is edited from the look's own
    /// sheet, so both pictures count for it.
    private func paintedFrom(_ key: String, layer id: String?) -> (look: String, picture: String?)? {
        guard let e = visualGuide.entry(key) else { return nil }
        guard let id else { return (visualGuide.pictureLook(e, world: world), e.referenceImage) }
        guard let l = e.layers?.first(where: { $0.id == id }) else { return nil }
        return (visualGuide.pictureLook(e, at: l.start, world: world),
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
