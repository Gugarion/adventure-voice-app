import Foundation

// A scene painted again lands as a draft beside the picture in use; the host keeps one and the other is deleted
// at once (RepaintRules). Older stories that kept every attempt are tidied when they open.
extension GameSession {
    func pictures(chapter: Int, turn: Int) -> [Illustration] {
        illustrations.filter { $0.chapter == chapter && $0.turn == turn }
    }

    /// Picture files the story uses outside its scene list: looks (the anchors and each change's own sheet), world entries, photos.
    var picturesInUse: Set<String> {
        var used = Set(visualGuide.entries.compactMap(\.referenceImage))
        used.formUnion(visualGuide.entries.flatMap { ($0.layers ?? []).compactMap(\.sheet) })
        used.formUnion(visualGuide.entries.compactMap(\.photo))
        used.formUnion(PlateRules.files(visualGuide.entries))
        used.formUnion(world.entries.compactMap(\.picture))
        return used
    }

    /// Saves a scene picture already written to `file`: a draft beside the one in use, or the picture itself
    /// when there's none yet or it's a redraw (which replaces the old one).
    func addScenePicture(_ picture: Illustration, redraw: Bool) {
        let result = RepaintRules.arrive(picture, redraw: redraw, in: illustrations)
        settle(result.list, dropping: result.drop)
        if !redraw, result.list.last?.draft == true {
            tell("A new painting is ready. Keep it or the old one.", opens: .scene(chapter: picture.chapter, turn: picture.turn))
        }
    }

    /// The host keeps the new painting (the old one is deleted) or the old one (the new one is deleted).
    func keepRepaint(new: Bool, chapter: Int, turn: Int) {
        let result = RepaintRules.keep(new: new, chapter: chapter, turn: turn, in: illustrations)
        settle(result.list, dropping: result.drop)
    }

    /// Drops the attempts an older story kept, so each turn has its picture and at most one draft.
    func tidyScenePictures() {
        guard RepaintRules.needsTidy(illustrations) else { return }
        let result = RepaintRules.tidy(illustrations)
        settle(result.keep, dropping: result.drop)
    }

    private func settle(_ list: [Illustration], dropping drop: [Illustration]) {
        illustrations = list
        store.saveIllustrations(list, for: story)
        for file in RepaintRules.deletable(drop, keeping: list, inUse: picturesInUse) {
            try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
            jpegCache[URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent] = nil
        }
    }
}
