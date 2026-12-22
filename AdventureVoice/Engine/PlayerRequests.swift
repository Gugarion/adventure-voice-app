import Foundation

// MARK: Things any player can ask for from their own phone (the host's phone does them)

extension GameSession {
    /// "Ask for a picture" from a joined phone: the host's phone paints that turn when it can. Nothing waits on it.
    /// A turn that has its picture already keeps it: that phone just hasn't got it yet.
    func paintForTable(_ entryID: Int) {
        guard settings.backendKind.isAutomatic, settings.hasBackend,
              let entry = entries.first(where: { $0.id == entryID && $0.role == .dm }),
              let turn = entry.dmTurn, entry.parsed?.scene != nil,
              !illustrating.contains(turn),
              !illustrations.contains(where: { $0.chapter == story.chapter && $0.turn == turn }) else { return }
        pictures.illustrate(entry)
    }

    /// "Paint that again", said aloud on this phone: the latest scene is painted again, and the old picture stays a
    /// swipe away. Said back briefly, so a request never vanishes without a word.
    func paintAgainAloud() {
        guard let entry = entries.last(where: { $0.role == .dm && $0.parsed?.scene != nil }), let turn = entry.dmTurn else {
            narrator.sayBrief("There's no scene to paint yet.")
            return
        }
        if illustrating.contains(turn) {
            narrator.sayBrief("That picture is already being painted.")
            return
        }
        switch settings.backendKind {
        case .off:
            narrator.sayBrief("Pictures are off. Turn them on in Settings, under Pictures.")
        case .apple:
            pictures.illustrate(entry)                    // Image Playground opens on screen
        case .phone where pictures.heldHere:
            notice = OnDeviceFeature.pictures.heldNotice
            narrator.sayBrief("Pictures aren't painted on this phone right now. Settings, On this phone, has the details.")
        case .phone, .web, .comfyUI:
            records.telemetry.record(.feature(.redoPicture))
            pictures.illustrate(entry)
            narrator.sayBrief(illustrating.contains(turn) ? "Painting it again on \(painter)." : "The picture couldn't start. The reason is on screen.")
        }
    }

    /// A player says how their own character's name is said. It's added to (or replaces) this story's entry for it.
    func pronounceFromPlayer(_ id: UUID, _ sounds: String) {
        guard let p = party.player(id), !p.character.isEmpty else { return }
        var entry = pronunciations.first { $0.term == p.character && $0.where_ == .story } ?? Pronunciation(term: p.character, sounds: sounds)
        entry.sounds = sounds
        savePronunciation(entry)
        notice = "\(p.name) says \(p.character) is pronounced \u{201C}\(sounds)\u{201D}."
    }
}
