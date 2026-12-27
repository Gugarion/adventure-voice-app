import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// A single-file backup of stories (with their chapters, pictures, visual guides and voices), the universes
/// they belong to, and framework notes. Used to move everything to another install of the app, for example
/// one signed with a different bundle ID. File contents are stored base64-encoded inside JSON, so bibles and
/// their DM Vaults can't be read at a glance if the file is opened.
enum StoryBackup {
    struct Archive: Codable {
        var format = "adventure-voice-backup"
        var version = 1
        var created = Date()
        var files: [String: Data]          // path relative to Application Support -> contents
    }

    struct ImportResult {
        var stories = 0
        var universes = 0
        var voices = 0
        var skipped = 0                    // already on this phone, left as they are
    }

    private static let fm = FileManager.default
    private static var base: URL { StoryStore.shared.root.deletingLastPathComponent() }

    // MARK: Export

    /// Everything, or just one story plus its universe.
    static func export(only story: StoryMeta? = nil) throws -> Data {
        let store = StoryStore.shared
        var folders: [URL] = []
        var single: [URL] = [store.frameworkNotesURL, store.globalPronunciationsURL]
        if let story {
            folders.append(store.dir(story))
            if let u = store.universe(story.universeID) { folders.append(store.dir(u)) }
            // The designed or cloned voices this story's characters use.
            for p in store.voices(for: story).values where p.engine == .custom {
                if let id = UUID(uuidString: p.voice) { folders.append(CustomVoices.dir(id)) }
            }
        } else {
            folders = [store.root, store.universeRoot, CustomVoices.root]
            single = []
        }
        // A host's voices kept on this phone for a table are theirs, not this phone's to back up.
        let tableCopies = ((try? fm.contentsOfDirectory(at: CustomVoices.root, includingPropertiesForKeys: nil)) ?? [])
            .filter(TableVoices.isTableCopy).map { $0.standardizedFileURL.path + "/" }
        var files: [String: Data] = [:]
        for url in single + folders.flatMap(allFiles) {
            let path = url.standardizedFileURL.path
            if tableCopies.contains(where: { path.hasPrefix($0) }) { continue }
            // Earlier bible versions stay on the phone; the backup carries the current one.
            if path.contains("/bible-history/") || (path.contains("/Universes/") && path.contains("/history/")) { continue }
            if path.contains("/rewind/") { continue }       // undo history stays on this phone
            if path.contains("/.seed-") || path.contains("/Universes/.") { continue }      // a universe being replaced
            // One story may go to somebody else: words not sent yet, secret moves among them, stay here.
            if story != nil, path.hasSuffix("/unsent.json") { continue }
            guard let rel = relativePath(url), let data = try? Data(contentsOf: url) else { continue }
            files[rel] = data
        }
        guard !files.isEmpty else { throw DMError(message: "There's nothing to back up yet.") }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return try e.encode(Archive(files: files))
    }

    static func filename(for story: StoryMeta?) -> String {
        let day = Date().formatted(.iso8601.year().month().day())
        guard let story else { return "Adventure Together backup \(day)" }
        let safe = story.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        return "\(safe) backup \(day)"
    }

    private static func allFiles(in folder: URL) -> [URL] {
        guard let walk = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return walk.compactMap { $0 as? URL }.filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        }
    }

    private static func relativePath(_ url: URL) -> String? {
        let full = url.standardizedFileURL.path, prefix = base.standardizedFileURL.path + "/"
        return full.hasPrefix(prefix) ? String(full.dropFirst(prefix.count)) : nil
    }

    // MARK: Import

    /// Restores a backup. Stories and universes already on this phone are kept as they are.
    static func restore(_ data: Data) throws -> ImportResult {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let archive = try? d.decode(Archive.self, from: data), archive.format == "adventure-voice-backup" else {
            throw DMError(message: "That file isn't an Adventure Together backup.")
        }
        guard archive.version <= 1 else {
            throw DMError(message: "That backup was made by a newer version of the app. Update the app first.")
        }

        // Group files by the story or universe folder they belong to.
        var groups: [String: [(String, Data)]] = [:]      // "Stories/<id>" or "Universes/<id>"
        var notes: Data?
        var sayings: Data?
        for (path, contents) in archive.files {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 2, !parts.contains(".."), !parts.contains("."),
                  ["Stories", "Universes", "Voices"].contains(parts[0]) else { continue }
            if parts == ["Stories", "framework-notes.md"] { notes = contents; continue }
            if parts == ["Stories", "pronunciations.json"] { sayings = contents; continue }
            guard parts.count >= 3, UUID(uuidString: parts[1]) != nil else { continue }
            groups[parts[0] + "/" + parts[1], default: []].append((path, contents))
        }

        var result = ImportResult()
        for (folder, files) in groups {
            let target = base.appendingPathComponent(folder, isDirectory: true)
            if fm.fileExists(atPath: target.path) { result.skipped += 1; continue }
            for (path, saved) in files {
                guard let contents = folder.hasPrefix("Universes/") ? UniverseLibrary.withoutOurMark(path, saved) : saved else { continue }
                let url = base.appendingPathComponent(path)
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try contents.write(to: url, options: .atomic)
            }
            if folder.hasPrefix("Stories/") { result.stories += 1 }
            else if folder.hasPrefix("Universes/") { result.universes += 1 }
            else { result.voices += 1 }
        }
        if let notes { mergeNotes(notes) }
        if let sayings { StoryStore.shared.mergeGlobalPronunciations(sayings) }
        return result
    }

    /// Adds framework notes from the backup that aren't already here.
    private static func mergeNotes(_ data: Data) {
        let url = StoryStore.shared.frameworkNotesURL
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let have = Set(existing.split(separator: "\n").map(String.init))
        let new = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !have.contains($0) }
        guard !new.isEmpty else { return }
        let joined = existing + (existing.isEmpty || existing.hasSuffix("\n") ? "" : "\n") + new.joined(separator: "\n") + "\n"
        try? joined.write(to: url, atomically: true, encoding: .utf8)
    }
}

/// Wraps backup bytes for SwiftUI's file exporter.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
