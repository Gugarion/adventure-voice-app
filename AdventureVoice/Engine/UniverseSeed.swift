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

    /// The number a story's planted number is compared with; nil without a seed. A seed planted by an older build has
    /// no note: its number is still the one in library.json, because the next share writes the note first.
    func seedNumber(_ u: UniverseMeta) -> Int? {
        guard hasSeed(u) else { return nil }
        return load(UniverseSeed.self, seedNoteURL(u))?.version ?? libraryInfo(for: u)?.manifest.version
    }

    func saveSeedNote(_ note: UniverseSeed, for u: UniverseMeta) { store(note, seedNoteURL(u)) }

    /// Writes down the number of a seed that has no note yet, before anything moves the one in library.json.
    func keepSeedNumber(_ u: UniverseMeta) {
        guard hasSeed(u), !FileManager.default.fileExists(atPath: seedNoteURL(u).path), let info = libraryInfo(for: u) else { return }
        saveSeedNote(UniverseSeed(version: info.manifest.version, made: info.installed), for: u)
    }
}
