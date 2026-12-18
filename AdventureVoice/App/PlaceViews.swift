import CoreGraphics
import Foundation

// A place's views (picture-foundation record §9): the place seen from one spot, kept as a plate. A wide shot whose
// scene line names a view is painted from it (ArtQueue.scenePrompt). Two ways to make one, both the host's: paint it
// from the place sheet, or keep a wide scene with everyone taken out. Either way it arrives as a draft to keep.
extension GameSession {
    /// Whether this place can get another view now: it has its sheet, the PC paints plates (views were tested on
    /// Qwen; a scene drawn FROM a view works on the phone too, klein 12/12), and it has room.
    func canAddView(_ key: String) -> Bool {
        guard paintsPlates, let e = visualGuide.entry(key), e.kind == "place", e.referenceImage != nil else { return false }
        let waiting = artJobs.filter { $0.key == key && $0.plate == .view }.count
        return PlateRules.views(of: e).count + PlateRules.viewDrafts(of: e).count + waiting < PlateRules.maxViews
    }

    /// Paints the place seen from `label` ("north hill" or "from the north hill"), from its place sheet.
    func paintView(_ key: String, label typed: String) {
        queueView(key, label: PlateRules.viewLabel(typed), from: nil)
    }

    /// Keeps a wide scene of a place as one of its views, with everyone taken out.
    func keepAsView(_ picture: Illustration, label typed: String) {
        guard let key = picture.place else { return }
        queueView(key, label: PlateRules.viewLabel(typed), from: picture.file)
    }

    private func queueView(_ key: String, label: String, from file: String?) {
        guard !label.isEmpty, canAddView(key), let e = visualGuide.entry(key) else { return }
        let id = PlateRules.viewID(label)
        guard !(e.plates ?? []).contains(where: { $0.role == .view && PlateRules.viewID($0.label ?? "") == id }) else {
            notice = "This place already has a view \(label)."
            return
        }
        var job = PendingArt(key: key, look: visualGuide.entry(key)?.look)
        job.plate = .view
        job.viewLabel = label
        job.fromPicture = file
        addArt(job)
        notice = "Painting the view \(label). It waits on the place's page for you to keep it."
    }

    /// The prompt for a view job: picture 1 is the place sheet (a painted view) or the kept scene (emptied).
    func viewJobPrompt(_ job: PendingArt, key: String) -> ImagePrompt? {
        guard paintsPlates, let e = visualGuide.entry(key), let label = job.viewLabel,
              let file = job.fromPicture ?? e.referenceImage,
              let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) else { return nil }
        var prompt = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [(e.name, e.look)], references: [image],
                                 seed: 0, kind: .placeSheet)
        if job.fromPicture != nil {
            prompt.words = PlateRules.emptiedViewPrompt
        } else {
            let card = PlateRules.buildingDesigns(of: e, guide: visualGuide.entries).first?.look
            prompt.words = PlateRules.viewPrompt(label: label, card: card, style: ArtStyleRules.forPainting(paintingStyle))
        }
        prompt.size = PlateRules.size(.view)
        return prompt
    }

    /// The host keeps a painted view: the DM may name it from the next turn on.
    func keepView(_ id: String, on key: String) {
        editViews(key) { plates in
            guard let i = plates.firstIndex(where: { $0.id == id }) else { return }
            plates[i].draft = nil
            plates[i].kept = Date()
        }
    }

    /// Drops a view, kept or not, and its picture.
    func removeView(_ id: String, on key: String) {
        editViews(key) { plates in
            for p in plates where p.id == id { try? FileManager.default.removeItem(at: store.imageURL(p.file, story: story)) }
            plates.removeAll { $0.id == id }
        }
    }

    /// A new viewpoint name for a view (the DM's name for it follows: PlateRules.viewID).
    func renameView(_ id: String, on key: String, label typed: String) {
        let label = PlateRules.viewLabel(typed)
        guard !label.isEmpty else { return }
        editViews(key) { plates in
            guard let i = plates.firstIndex(where: { $0.id == id }) else { return }
            plates[i].label = label
        }
    }

    private func editViews(_ key: String, _ change: (inout [Plate]) -> Void) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        var plates = visualGuide.entries[i].plates ?? []
        change(&plates)
        visualGuide.entries[i].plates = plates.isEmpty ? nil : plates
        store.saveVisualGuide(visualGuide, for: story)
    }
}
