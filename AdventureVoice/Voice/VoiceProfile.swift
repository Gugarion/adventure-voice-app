import AVFoundation

/// The speaker's name and engine in words (the data itself is in Core/VoiceData.swift).
extension VoiceProfile {
    var summary: String {
        let name: String
        switch engine {
        case .apple: name = AVSpeechSynthesisVoice(identifier: voice)?.name ?? "Apple voice"
        case .custom: name = CustomVoices.voice(voice)?.name ?? "Missing voice"
        default: name = voice
        }
        return "\(name) · \(engine == .custom ? "Voice library" : engine.displayName)"
    }
}

/// Voice lists for each engine, and automatic voice casting for new characters.
enum VoiceCatalog {
    struct Option: Hashable { var id: String; var label: String; var female: Bool; var british: Bool }

    private static let kokoroRaw: [(String, String, Bool, Bool)] = [
        ("af_heart", "Heart", true, false), ("af_bella", "Bella", true, false), ("af_nicole", "Nicole", true, false),
        ("af_sarah", "Sarah", true, false), ("af_nova", "Nova", true, false), ("af_sky", "Sky", true, false),
        ("af_jessica", "Jessica", true, false), ("af_river", "River", true, false), ("af_kore", "Kore", true, false),
        ("af_aoede", "Aoede", true, false), ("af_alloy", "Alloy", true, false),
        ("am_michael", "Michael", false, false), ("am_adam", "Adam", false, false), ("am_eric", "Eric", false, false),
        ("am_liam", "Liam", false, false), ("am_onyx", "Onyx", false, false), ("am_fenrir", "Fenrir", false, false),
        ("am_puck", "Puck", false, false), ("am_echo", "Echo", false, false), ("am_santa", "Santa", false, false),
        ("bf_emma", "Emma (British)", true, true), ("bf_isabella", "Isabella (British)", true, true),
        ("bf_alice", "Alice (British)", true, true), ("bf_lily", "Lily (British)", true, true),
        ("bm_george", "George (British)", false, true), ("bm_fable", "Fable (British)", false, true),
        ("bm_lewis", "Lewis (British)", false, true), ("bm_daniel", "Daniel (British)", false, true),
    ]
    static let kokoro: [Option] = kokoroRaw.map { Option(id: $0.0, label: $0.1, female: $0.2, british: $0.3) }

    /// Preset speakers of the Qwen3-TTS CustomVoice checkpoints (they all speak English).
    private static let qwen3Raw: [(String, String, Bool, Bool)] = [
        ("Ryan", "Ryan", false, false), ("Aiden", "Aiden", false, false), ("Eric", "Eric", false, false),
        ("Dylan", "Dylan", false, false), ("Uncle_Fu", "Uncle Fu", false, false),
        ("Vivian", "Vivian", true, false), ("Serena", "Serena", true, false),
    ]
    static let qwen3: [Option] = qwen3Raw.map { Option(id: $0.0, label: $0.1, female: $0.2, british: $0.3) }

    static func appleVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }
            .sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
    }

    static func options(for engine: TTSEngine) -> [Option] {
        switch engine {
        case .kokoro: return kokoro
        case .qwen3: return qwen3
        case .design: return []
        case .custom:
            return CustomVoices.all().map {
                Option(id: $0.id.uuidString, label: $0.name, female: $0.female ?? false, british: false)
            }
        case .apple:
            return appleVoices().map {
                Option(id: $0.identifier, label: "\($0.name) (\(qualityLabel($0.quality)), \($0.language))",
                       female: $0.gender == .female, british: $0.language == "en-GB")
            }
        }
    }

    static func qualityLabel(_ q: AVSpeechSynthesisVoiceQuality) -> String {
        switch q {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return "Default"
        }
    }

    static func defaultVoice(for engine: TTSEngine) -> String {
        switch engine {
        case .kokoro: return "af_heart"
        case .qwen3: return "Ryan"
        case .custom: return CustomVoices.all().first?.id.uuidString ?? ""
        case .design: return ""
        case .apple:
            return (appleVoices().first { $0.quality == .premium } ?? appleVoices().first)?.identifier ?? ""
        }
    }

    /// Picks a voice for a new character from the DM's description ("female, 40s, gravelly, Scottish"),
    /// avoiding voices already in use where possible. Deterministic, so the same character gets the same voice.
    static func cast(key: String, description: String, engine requested: TTSEngine, avoid: Set<String>) -> VoiceProfile {
        // With no saved voices yet, "My voices" casts like Qwen3 (same family, styled from the description).
        var engine = requested == .design ? .qwen3 : requested
        if engine == .custom && CustomVoices.all().isEmpty { engine = .qwen3 }
        let d = " " + description.lowercased() + " "
        let female = [" female", "woman", " girl", " she ", " her ", "lady", "feminine"].contains { d.contains($0) }
        let male = !female && [" male", " man", " boy", " he ", " his ", "masculine"].contains { d.contains($0) }
        let british = ["british", "english accent", "scottish", "irish", "welsh", "london", "posh"].contains { d.contains($0) }
        var pool = options(for: engine)
        if female { pool = pool.filter(\.female) } else if male { pool = pool.filter { !$0.female } }
        if engine == .kokoro, british, pool.contains(where: \.british) { pool = pool.filter(\.british) }
        let fresh = pool.filter { !avoid.contains($0.id) }
        let candidates = fresh.isEmpty ? (pool.isEmpty ? options(for: engine) : pool) : fresh
        let hash = key.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7fffffff }
        let pick = candidates.isEmpty ? defaultVoice(for: engine) : candidates[hash % candidates.count].id
        // Older or younger voices sit a little lower or higher.
        var pitch = 1.0
        if ["old", "elderly", "aged", "deep", "gravel", "60s", "70s"].contains(where: { d.contains($0) }) { pitch = 0.92 }
        if ["child", "young", "teen", "high-pitched", "squeak"].contains(where: { d.contains($0) }) { pitch = 1.08 }
        return VoiceProfile(engine: engine, voice: pick, speed: 1.0, pitch: pitch,
                            style: engine == .qwen3 ? description : "")
    }
}
