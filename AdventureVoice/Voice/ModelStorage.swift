import Foundation

/// The voice models downloaded onto this phone, so they can be listed with their sizes and deleted to free
/// space. A deleted model downloads again the next time a voice needs it.
enum ModelStorage {
    struct Item: Identifiable, Hashable {
        var repo: String           // "org/name"
        var folder: URL
        var bytes: Int64
        var id: String { folder.path }
    }

    private static let fm = FileManager.default

    /// Remembers where a model landed, so it can be found again (called after each download).
    static func remember(_ repo: String, dir: URL) {
        UserDefaults.standard.set(storedPath(modelRoot(for: dir)), forKey: "tts.dir.\(repo)")
    }

    /// A folder as it's saved (see ModelPaths).
    static func storedPath(_ url: URL) -> String { ModelPaths.stored(url.standardizedFileURL.path, home: NSHomeDirectory()) }

    /// A saved folder in this install's home folder.
    static func resolve(_ stored: String) -> URL { URL(fileURLWithPath: ModelPaths.resolve(stored, home: NSHomeDirectory())) }

    /// Deletes a model's whole folder (with the cache's shared copies of its files, which a damaged download
    /// would otherwise be rebuilt from), so the next use downloads it fresh.
    static func forget(_ repo: String, dir: URL) {
        try? fm.removeItem(at: modelRoot(for: dir))
        UserDefaults.standard.removeObject(forKey: "tts.dir.\(repo)")
        UserDefaults.standard.removeObject(forKey: "tts.downloaded.\(repo)")
    }

    /// A Hugging Face style cache keeps each model in "models--org--name" (with snapshots inside);
    /// other layouts keep it in ".../org/name". Either way, the whole model folder is what to delete.
    private static func modelRoot(for dir: URL) -> URL {
        var u = dir.standardizedFileURL
        for _ in 0..<4 {
            if u.lastPathComponent.hasPrefix("models--") { return u }
            u.deleteLastPathComponent()
        }
        return dir.standardizedFileURL
    }

    /// Every downloaded model found in the app's own folders.
    static func items() -> [Item] {
        var found: [String: Item] = [:]
        func add(_ repo: String, _ folder: URL) {
            guard fm.fileExists(atPath: folder.path), found[folder.path] == nil else { return }
            found[folder.path] = Item(repo: repo, folder: folder, bytes: size(of: folder))
        }
        // Folders recorded at download time.
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() where key.hasPrefix("tts.dir.") {
            if let path = value as? String { add(String(key.dropFirst(8)), resolve(path)) }
        }
        // Anything else that looks like a model cache folder.
        let roots = [fm.urls(for: .cachesDirectory, in: .userDomainMask)[0],
                     fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
                     fm.urls(for: .documentDirectory, in: .userDomainMask)[0]]
        let skip: Set<String> = ["Stories", "Universes", "Voices"]
        for root in roots {
            guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                           options: [.skipsPackageDescendants]) else { continue }
            for case let url as URL in walk {
                let name = url.lastPathComponent
                if walk.level > 6 || skip.contains(name) { walk.skipDescendants(); continue }
                if name.hasPrefix("models--"), (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    let parts = name.dropFirst(8).components(separatedBy: "--")
                    add(parts.joined(separator: "/"), url)
                    walk.skipDescendants()
                } else if name.hasSuffix(".safetensors") {
                    // A plain ".../org/name/model.safetensors" layout.
                    let folder = url.deletingLastPathComponent()
                    let repo = folder.deletingLastPathComponent().lastPathComponent + "/" + folder.lastPathComponent
                    if found.values.contains(where: { folder.path.hasPrefix($0.folder.path) }) == false { add(repo, folder) }
                }
            }
        }
        return found.values.sorted { $0.bytes > $1.bytes }
    }

    /// Whether a model folder still holds its weights (a .safetensors file somewhere inside).
    static func hasWeights(_ folder: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: folder.path),
              let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return false }
        for case let url as URL in walk where url.pathExtension == "safetensors" {
            if FileManager.default.fileExists(atPath: url.resolvingSymlinksInPath().path) { return true }
        }
        return false
    }

    static func size(of folder: URL) -> Int64 {
        guard let walk = fm.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey, .isSymbolicLinkKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walk {
            guard let v = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
                  v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    /// Deletes a model's folder and forgets it was downloaded. Unload models from memory first.
    static func delete(_ item: Item) throws {
        try fm.removeItem(at: item.folder)
        UserDefaults.standard.removeObject(forKey: "tts.dir.\(item.repo)")
        UserDefaults.standard.removeObject(forKey: "tts.downloaded.\(item.repo)")
    }

    /// Space used by locked Qwen3 voices and by My voices clips (shown, not deleted from here).
    static func voiceClips() -> (anchors: Int64, mine: Int64) {
        var anchors: Int64 = 0, mine: Int64 = 0
        let dirs = (try? fm.contentsOfDirectory(at: CustomVoices.root, includingPropertiesForKeys: nil)) ?? []
        for d in dirs {
            let bytes = size(of: d)
            if let id = UUID(uuidString: d.lastPathComponent), CustomVoices.voice(id.uuidString)?.kind == .anchor { anchors += bytes }
            else { mine += bytes }
        }
        return (anchors, mine)
    }

    static func label(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
