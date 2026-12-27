import CryptoKit
import Foundation

/// Locked Qwen3 voices. Qwen3-TTS's CustomVoice model picks a slightly different voice every time it
/// generates, and the app generates once per sentence or quote, so a voice wandered from line to line.
/// Instead, each Qwen3 voice (a speaker plus its description) is generated once as a ~10 second
/// reference clip, its anchor, and every line after that is spoken by the Base model cloning that clip.
/// The Base model copies the clip's timbre closely, so the voice stays the same. Moods don't change a
/// locked voice (the clone copies the clip's delivery), which is the price of consistency.
/// Anchors live with My voices on this phone (hidden from the list) and are shared by every story.
enum VoiceAnchors {
    /// On unless "Steady Qwen3 voices" is turned off in Settings > Narrator voice > More voice options.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "tts.lockQwen") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "tts.lockQwen") }
    }

    /// A neutral, even line of about ten seconds, so the clip carries the voice and not a mood.
    static let line = "The road ran north through the pines, and the evening light was fading slowly. I have walked this way many times before, and I know every turn of it by heart."

    static func key(_ p: VoiceProfile) -> String {
        p.voice.lowercased() + "|" + p.style.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// The same speaker and description always map to the same anchor.
    static func id(_ p: VoiceProfile) -> UUID {
        var b = Array(SHA256.hash(data: Data(key(p).utf8)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    /// Voices that couldn't be locked between turns: not tried there again until the app starts anew.
    @MainActor static var failed: Set<String> = []

    static func exists(_ p: VoiceProfile) -> Bool { CustomVoices.voice(id(p).uuidString) != nil }

    /// Throws the locked clip away, so the next line makes a new take of this voice.
    static func remove(_ p: VoiceProfile) { CustomVoices.delete(id(p)) }

    /// A fixed random seed per voice, so each generation starts from the same place.
    static func seed(_ s: String) -> UInt64 {
        s.utf8.reduce(14_695_981_039_346_656_037 as UInt64) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }
}
