import Foundation

/// Party mode's sound on this phone: with a shared screen at the table and the host's "The screen plays the
/// sound" on, the screen reads the story aloud and the phones in the room stay silent (no narration, chimes or
/// tones; taps you feel stay). Who is silent is decided in Core/SharedScreen.swift; this applies it.
enum ScreenRoom {
    private static func key(_ story: UUID) -> String { "screen.inRoom.\(story.uuidString)" }

    /// This phone's "I'm in the room with the screen" for a story, nil until its player touches the switch.
    static func inRoom(_ story: UUID?) -> Bool? {
        guard let story else { return nil }
        return UserDefaults.standard.object(forKey: key(story)) as? Bool
    }

    static func set(_ inRoom: Bool, story: UUID?) {
        guard let story else { return }
        UserDefaults.standard.set(inRoom, forKey: key(story))
    }
}

// MARK: The host's phone

extension TableHost {
    /// The host's phone follows the same rule as a joined phone in the room. Called whenever a screen comes or
    /// goes and whenever the story changes (the host's setting is part of it).
    func updateSound() {
        guard let s = session else { return }
        let flag = isOpen ? SharedScreen.soundFlag(hostWants: s.party.screenSound, screenAtTable: hasScreen) : nil
        let quiet = SharedScreen.phoneIsSilent(screenPlaysSound: flag, inRoom: ScreenRoom.inRoom(s.story.id), joinedNearby: true)
        let narrator = s.phoneNarrator
        guard narrator.quiet != quiet else { return }
        narrator.quiet = quiet
        if quiet && s.phase == .speaking { s.stopReading() }      // the screen reads it from here on
    }
}

extension GameSession {
    /// The host's own "I'm in the room with the screen".
    var hostInRoomWithScreen: Bool {
        get { ScreenRoom.inRoom(story.id) ?? SharedScreen.inRoomByDefault(joinedNearby: true) }
        set {
            ScreenRoom.set(newValue, story: story.id)
            phoneTable.updateSound()
            objectWillChange.send()
        }
    }
}

// MARK: Joined phones and the screen

extension TableGuest {
    /// Whether this phone joined nearby (in the room, as far as the app can tell) rather than over iCloud.
    private var joinedNearby: Bool { !usesCloud }

    /// This phone's "I'm in the room with the screen".
    var inRoomWithScreen: Bool {
        get { ScreenRoom.inRoom(state?.storyID) ?? SharedScreen.inRoomByDefault(joinedNearby: joinedNearby) }
        set {
            ScreenRoom.set(newValue, story: state?.storyID)
            updateQuiet()
            objectWillChange.send()
        }
    }

    /// Silences this phone, or lets it speak again, from the latest state. The screen itself speaks only when the
    /// host chose "The screen plays the sound".
    func updateQuiet() {
        guard let s = state else { return }
        let quiet = s.display == true
            ? !SharedScreen.screenSpeaks(s)
            : SharedScreen.phoneIsSilent(screenPlaysSound: s.screenPlaysSound, inRoom: ScreenRoom.inRoom(s.storyID), joinedNearby: joinedNearby)
        talk.quietTone = quiet
        guard narrator.quiet != quiet else { return }
        narrator.quiet = quiet
        if quiet && narrator.isSpeaking { narrator.stop() }
    }
}
