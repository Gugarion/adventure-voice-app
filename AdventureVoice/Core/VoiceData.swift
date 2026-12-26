import Foundation

/// Which speech engine voices a line.
enum TTSEngine: String, Codable, CaseIterable, Identifiable {
    /// `custom` speaks in a designed or cloned voice from My voices (Qwen3-TTS Base model).
    /// `design` is the Qwen3 VoiceDesign model, used only while making a voice; it never reads the story.
    case kokoro, apple, qwen3, custom, design
    var id: String { rawValue }
    var label: String {
        switch self {
        case .kokoro: return "Kokoro (on-device, natural)"
        case .apple: return "Apple voices (built in)"
        case .qwen3: return "Qwen3-TTS (on-device, expressive)"
        case .custom: return "Voice library (designed or cloned)"
        case .design: return "Qwen3 voice designer"
        }
    }
    var displayName: String {
        switch self {
        case .kokoro: return "Kokoro"
        case .apple: return "Apple"
        case .qwen3: return "Qwen3-TTS"
        case .custom: return "Qwen3 voice clone"
        case .design: return "Qwen3 voice designer"
        }
    }
    /// Engines that can read lines (the designer only makes voices).
    static let speaking: [TTSEngine] = [.kokoro, .apple, .qwen3, .custom]
    var isNeural: Bool { self != .apple }
}

/// How one speaker sounds. Saved per character, per story, so it can be chosen and tweaked.
struct VoiceProfile: Codable, Hashable {
    var engine: TTSEngine
    var voice: String            // Apple voice identifier, Kokoro voice id, or Qwen3 speaker name
    var speed: Double = 1.0      // 0.5 to 2.0
    var pitch: Double = 1.0      // 0.5 to 2.0 (1.0 = unchanged)
    var style: String = ""       // Qwen3 only: how the voice should sound, e.g. "low, gravelly, weary"
    /// Their own voice is still to be designed under the id in `voice`; their lines are skipped until it is.
    /// Only this asks for a new voice: a clip that's merely missing was deleted or lost, and stays gone.
    var design: Bool? = nil
    /// How many designed voices came out wrong so far (see `GameSession.designTries`).
    var tries: Int? = nil
    var isWaiting: Bool { design == true }

    /// As a story gets it from its universe: a voice still to be made is made for that story alone.
    var planted: VoiceProfile {
        guard isWaiting else { return self }
        var p = self
        p.voice = UUID().uuidString
        p.tries = nil
        return p
    }

    /// As other players' phones get it. What the voice was made from stays on the host's phone.
    var forTable: VoiceProfile {
        guard engine == .custom else { return self }
        var p = self
        p.style = ""
        p.tries = nil
        return p
    }
}

/// A voice made in the app: designed from a description, or cloned from a recording.
/// Each one is a short reference clip plus its transcript. The Qwen3-TTS Base model speaks new lines in it.
/// Voices live only on this phone (and in story backups); they are personal and never part of the app's code.
struct CustomVoice: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case designed, recorded, anchor }   // anchor: a locked Qwen3 voice (VoiceAnchors)
    var id = UUID()
    var name: String
    var kind: Kind
    var description: String = ""      // designed: the prompt it was made from
    var transcript: String            // exactly what the clip says
    var female: Bool?
    var consent = false               // recorded: the speaker is the player, or agreed to be cloned
    var created = Date()
    var shareWithTable: Bool? = nil   // recorded: the owner lets players' phones at their table use it
    var fromTable: Bool? = nil        // a host's voice kept on a joined phone only while at that table
    var madeFor: UUID? = nil          // the story whose character the app made it for; goes when nothing uses it

    /// The same voice, no longer tied to a story: for a universe file, a table, or the player's own voices.
    var untied: CustomVoice { var v = self; v.madeFor = nil; return v }

    /// Whether a host's phone may send this voice's clip to players' phones.
    var shareable: Bool { kind != .recorded || shareWithTable == true }
}

/// The host's voices for a story, as joined phones get them: who reads the narration, each character's
/// voice, and whether players may change them on their own phone (locked by default).
struct TableVoiceSet: Codable, Hashable {
    var locked: Bool
    var narrator: VoiceProfile
    var characters: [String: VoiceProfile]     // by visual guide key
    var names: [String: String]                // those characters' names, for the voice settings
    var clips: [String]                        // the host's own voices these use (designed, cloned, locked Qwen3)

    /// Lists these speakers' voices under the aliases that the text other phones read aloud uses for them.
    mutating func addAliases(for speakers: [String], story: UUID) {
        for key in speakers {
            if let voice = characters[key] { characters[SpeechMarks.alias(key, story: story)] = voice }
        }
    }
}

/// One of the host's own voices for a joined phone: its details and a compressed copy of its clip,
/// so the phone speaks it exactly as the host's does.
struct TableVoiceClip: Codable {
    var voice: CustomVoice
    var audio: Data                            // AAC in an .m4a file, small enough to send between phones
}

/// A player's own voice choices for one story, used only when the host has unlocked voices.
struct VoiceOverrides: Codable {
    var narrator: VoiceProfile?
    var characters: [String: VoiceProfile] = [:]
    var isEmpty: Bool { narrator == nil && characters.isEmpty }
    var voiceIDs: [String] { ([narrator].compactMap { $0 } + characters.values).map(\.voice) }
}
