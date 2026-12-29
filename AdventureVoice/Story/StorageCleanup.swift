import Foundation

/// Keeps saved stories from growing without end: old bible versions, picture files nothing points to, and
/// pictures copied from a host's table that hasn't been joined for a month. Nothing the player can see goes.
extension StoryStore {
    /// Picture files in a story's art folder that no picture, look, world entry or photo uses, and that are more than a
    /// day old (so a picture on its way in is never touched).
    func unusedPictures(in s: StoryMeta) -> [URL] {
        guard !looksState(of: s).isBlocked else { return [] }        // its looks can't say which pictures they use
        let fm = FileManager.default
        let guide = visualGuide(for: s).entries
        var used = Set(illustrations(for: s).map(\.file) + guide.compactMap(\.referenceImage) + world(for: s).entries.compactMap(\.picture))
        used.formUnion((loadList(LoreEntry.self, loreURL(for: s)) ?? []).compactMap(\.picture))   // a story not moved over yet
        used.formUnion(guide.compactMap(\.photo))                                   // players' photos
        used.formUnion(guide.flatMap { ($0.layers ?? []).compactMap(\.sheet) })      // changes' own sheets
        used.formUnion(PlateRules.files(guide))                                     // plates
        used.formUnion(party(for: s).players.compactMap(\.photo))
        used.formUnion(sheetDrafts(for: s).values.flatMap { [$0.file, $0.base] })      // sheets waiting for the host
        let dayAgo = Date().addingTimeInterval(-86_400)
        let files = (try? fm.contentsOfDirectory(at: artDir(s), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { url in
            guard ["png", "jpg", "jpeg", "heic"].contains(url.pathExtension.lowercased()),
                  !used.contains(url.lastPathComponent) else { return false }
            let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return changed < dayAgo
        }
    }

    /// Frees space and returns how many bytes went.
    @discardableResult
    func cleanUp() -> Int64 {
        let fm = FileManager.default
        var freed: Int64 = 0
        func remove(_ url: URL) {
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            freed += isFolder ? ModelStorage.size(of: url)
                              : Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
            try? fm.removeItem(at: url)
        }
        for s in stories() {
            let history = dir(s).appendingPathComponent("bible-history")
            let before = ModelStorage.size(of: history)
            pruneHistory(history)
            freed += before - ModelStorage.size(of: history)
            // Repaints older builds kept beside the picture in use (a story tidies itself when it opens, too).
            let pics = illustrations(for: s)
            if RepaintRules.needsTidy(pics) { saveIllustrations(RepaintRules.tidy(pics).keep, for: s) }
            unusedPictures(in: s).forEach(remove)
        }
        for u in universes() {
            let history = dir(u).appendingPathComponent("history")
            let before = ModelStorage.size(of: history)
            pruneHistory(history)
            freed += before - ModelStorage.size(of: history)
        }
        // A host's pictures kept for a table: they come back from the host when the table is joined again.
        let tables = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TablePictures")
        let monthAgo = Date().addingTimeInterval(-30 * 86_400)
        for folder in (try? fm.contentsOfDirectory(at: tables, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let changed = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if changed < monthAgo { remove(folder) }
        }
        TablePictures.forget()
        return freed
    }
}
