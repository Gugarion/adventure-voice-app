import Foundation

/// Keeps saved stories from growing without end: old bible versions, picture files nothing points to, and
/// pictures copied from a host's table that hasn't been joined for a month. Nothing the player can see goes.
extension StoryStore {
    /// How many earlier versions of a bible are kept (the newest ones).
    static let keptBibleVersions = 20

    /// Removes all but the newest `keep` saved versions in a history folder (names are timestamps).
    func pruneHistory(_ folder: URL, keep: Int = StoryStore.keptBibleVersions) {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for f in files.dropLast(keep) { try? fm.removeItem(at: f) }
    }

    /// Picture files in a story's art folder that no picture, look, lore entry, photo or reaction face uses, and that are more than a
    /// day old (so a picture on its way in is never touched).
    func unusedPictures(in s: StoryMeta) -> [URL] {
        let fm = FileManager.default
        let guide = visualGuide(for: s).entries
        var used = Set(illustrations(for: s).map(\.file) + guide.compactMap(\.referenceImage) + lore(for: s).compactMap(\.picture))
        used.formUnion(guide.compactMap(\.photo))                                   // players' photos
        used.formUnion(party(for: s).players.compactMap(\.photo))
        used.formUnion(faces(for: s).values.flatMap(\.allFiles))                    // reaction faces and their photos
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
        return freed
    }
}
