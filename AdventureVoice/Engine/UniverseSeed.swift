import Foundation

/// Which update of a universe its seed is, kept as seed.json inside the seed's folder, so it goes when the seed goes.
/// Stories are compared with this number, never with the file's own number in library.json: sharing a universe moves
/// that one up although the seed stays as it was.
struct UniverseSeed: Codable, Equatable {
    /// The number of the file that made this seed.
    var version: Int
    var made: Date
}

extension StoryStore {
    func seedNoteURL(_ u: UniverseMeta) -> URL { seedDir(u).appendingPathComponent("seed.json") }

    /// True when the universe has a seed: it came from a file. The file is looked for, not read.
    func hasSeed(_ u: UniverseMeta) -> Bool {
        FileManager.default.fileExists(atPath: seedDir(u).appendingPathComponent("looks.json").path)
    }

    /// The number a story's planted number is compared with; nil without a seed. Until the universe is shared from
    /// here, library.json still holds the file the seed came from, so its number is right even when an older build
    /// planted the seed and left the note behind. After a share the note has it; without one (shared by an older
    /// build) it's the number of the file the share was based on.
    func seedNumber(_ u: UniverseMeta) -> Int? {
        guard hasSeed(u), let info = libraryInfo(for: u) else { return nil }
        guard info.own else { return info.manifest.version }
        return load(UniverseSeed.self, seedNoteURL(u))?.version ?? info.manifest.basedOn.last?.version ?? info.manifest.version
    }

    func saveSeedNote(_ note: UniverseSeed, for u: UniverseMeta) { store(note, seedNoteURL(u)) }

    /// Writes down the seed's number before a share moves the one in library.json.
    func keepSeedNumber(_ u: UniverseMeta) {
        guard let version = seedNumber(u), let info = libraryInfo(for: u) else { return }
        let note = load(UniverseSeed.self, seedNoteURL(u))
        guard note?.version != version else { return }
        saveSeedNote(UniverseSeed(version: version, made: info.installed), for: u)
    }
}
