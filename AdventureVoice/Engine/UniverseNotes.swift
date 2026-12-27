import Foundation

/// Where the two layers of a universe's notes are kept (Core/NotesLayers.swift).
///
/// - `universe-bible.md` in the universe's folder: its own notes, which every save goes into.
/// - `notes-began.md` beside it: the file's notes those started as. Missing for a universe installed before it was kept.
/// - `seed/notes.md`: the file's notes of the newest update.
/// - `base-notes.md` in a story's folder: the file's notes of the update that story has.
extension StoryStore {
    func beganNotesURL(_ u: UniverseMeta) -> URL { dir(u).appendingPathComponent("notes-began.md") }
    func seedNotesURL(_ u: UniverseMeta) -> URL { seedDir(u).appendingPathComponent("notes.md") }
    func baseNotesURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("base-notes.md") }

    private func notes(at url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    func beganNotes(_ u: UniverseMeta) -> String? { notes(at: beganNotesURL(u)) }
    func seedNotes(_ u: UniverseMeta) -> String? { notes(at: seedNotesURL(u)) }

    /// The file's notes this story has; nil for a story that never took any, or took another universe's.
    func baseNotes(for s: StoryMeta, in u: UniverseMeta) -> String? {
        savedPlanting(for: s)?.universe == u.id ? notes(at: baseNotesURL(s)) : nil
    }

    /// nil takes the story's away.
    func saveBaseNotes(_ text: String?, for s: StoryMeta) {
        if let text { writeText(text, to: baseNotesURL(s)) } else { try? FileManager.default.removeItem(at: baseNotesURL(s)) }
    }

    /// The universe's notes as this story's DM reads them.
    func universeNotes(_ u: UniverseMeta, for s: StoryMeta) -> String {
        NotesLayers.reading(own: universeBible(u), began: beganNotes(u), ours: baseNotes(for: s, in: u))
    }

    /// The universe's notes with its newest update, for its own page.
    func universeNotes(_ u: UniverseMeta) -> String {
        NotesLayers.reading(own: universeBible(u), began: beganNotes(u), ours: seedNotes(u))
    }

    /// The universe's own notes once a story's DM has saved `text`, which started from what `universeNotes(_:for:)` gave.
    func ownNotes(saving text: String, _ u: UniverseMeta, for s: StoryMeta) -> String {
        NotesLayers.saving(text, own: universeBible(u), began: beganNotes(u), ours: baseNotes(for: s, in: u))
    }

    /// The story's DM would read other notes with the universe's newest update.
    func notesAreNewer(_ u: UniverseMeta, for s: StoryMeta) -> Bool {
        seedNotes(u) != nil && universeNotes(u) != universeNotes(u, for: s)
    }
}
