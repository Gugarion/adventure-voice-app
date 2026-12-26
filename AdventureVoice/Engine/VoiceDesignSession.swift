import Foundation

/// A character whose own voice is still to be made, as the voice designer gets it.
struct VoiceToDesign: Equatable {
    var key: String
    /// The voice's id once it's made; the character's profile already names it.
    var id: UUID
    var name: String
    var description: String
    var facts: AdultLooks.Facts
    /// 0 for the first try. Each try sounds different.
    var attempt: Int
}

// Designed voices for this story's characters: whose turn it is, and what comes of it. The device makes them
// between turns (App/SessionOnPhone.swift, Voice/NeuralTTS.swift).
extension GameSession {
    /// After this many voices that came out wrong, the app stops trying and leaves it to the player.
    static let designTries = 3

    /// The next character to make a voice for. Someone of whom nothing is known yet waits.
    func nextVoiceToDesign() -> VoiceToDesign? {
        guard !closed else { return nil }
        for (key, profile) in voices.sorted(by: { $0.key < $1.key }) where profile.isWaiting && (profile.tries ?? 0) < Self.designTries {
            let entry = visualGuide.entry(key), voice = entry?.voice ?? "", look = entry?.look ?? ""
            guard let id = UUID(uuidString: profile.voice), let text = VoiceCasting.designText(voice: voice, look: look) else { continue }
            return VoiceToDesign(key: key, id: id, name: speakers.first { $0.key == key }?.name ?? "A character", description: text,
                                 facts: AdultLooks.facts(look: look, voice: voice), attempt: profile.tries ?? 0)
        }
        return nil
    }

    /// Whether the character still waits for this very voice: the player may have picked another meanwhile.
    func stillNeeds(_ v: VoiceToDesign) -> Bool {
        !closed && voices[v.key]?.isWaiting == true && voices[v.key]?.voice == v.id.uuidString
    }

    /// The voice is saved on this device: the character speaks in it from now on.
    func voiceMade(_ v: VoiceToDesign) {
        guard stillNeeds(v), var profile = voices[v.key] else { return }
        profile.design = nil
        profile.tries = nil
        setVoice(profile, for: v.key)
        notice = "\(v.name) has a voice now."
    }

    /// It came out wrong and wasn't kept. Counted with the story, so closing the app doesn't start the count again.
    func voiceCameOutWrong(_ v: VoiceToDesign) {
        guard stillNeeds(v), var profile = voices[v.key] else { return }
        profile.tries = v.attempt + 1
        setVoice(profile, for: v.key)
        if v.attempt + 1 >= Self.designTries {
            notice = "\(v.name)'s voice didn't come out right. Under Voices you can design one or pick another."
        }
    }
}
