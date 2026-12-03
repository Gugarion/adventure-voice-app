import Combine
import Foundation
import Security
import AVFoundation

/// User settings. The API key goes in the Keychain; everything else in UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    static let models = ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]

    /// What the model picker shows.
    static func modelName(_ id: String) -> String {
        switch id {
        case "claude-opus-5-5": "Opus (best)"
        case "claude-sonnet-5-5": "Sonnet (balanced)"
        case "claude-haiku-5-5": "Haiku (cheapest)"
        default: id
        }
    }
    static let efforts = ["low", "medium", "high"]

    @Published var apiKey: String { didSet { Keychain.set(apiKey, for: "anthropic-api-key") } }
    @Published var model: String { didSet { d.set(model, forKey: "model") } }
    @Published var effort: String { didSet { d.set(effort, forKey: "effort") } }
    @Published var fastMode: Bool { didSet { d.set(fastMode, forKey: "fastMode") } }
    /// Who answers "Ask the DM" questions and lore look-ups. They're short and can't change the story,
    /// so the smallest model does them well for a fraction of the price.
    @Published var askModel: String { didSet { d.set(askModel, forKey: "askModel") } }

    @Published var voiceID: String { didSet { d.set(voiceID, forKey: "voiceID") } }
    @Published var speechRate: Double { didSet { d.set(speechRate, forKey: "speechRate") } }
    /// Who reads the narration: engine, voice, speed, pitch (and style for Qwen3).
    @Published var narratorProfile: VoiceProfile {
        didSet { d.set(try? JSONEncoder().encode(narratorProfile), forKey: "narratorProfile") }
    }
    /// Which engine new characters get by default.
    @Published var characterEngine: TTSEngine { didSet { d.set(characterEngine.rawValue, forKey: "characterEngine") } }
    @Published var kokoroRepo: String { didSet { d.set(kokoroRepo, forKey: "kokoroRepo") } }
    @Published var qwenRepo: String { didSet { d.set(qwenRepo, forKey: "qwenRepo") } }
    @Published var cloneRepo: String { didSet { d.set(cloneRepo, forKey: "cloneRepo") } }
    @Published var designRepo: String { didSet { d.set(designRepo, forKey: "designRepo") } }
    /// Set at launch if a voice engine was switched off after the app ran out of memory.
    @Published var launchNotice: String?

    nonisolated static let defaultKokoroRepo = "mlx-community/Kokoro-82M-bf16"
    nonisolated static let defaultCloneRepo = "mlx-community/Qwen3-TTS-12Hz-0.6B-Base-8bit"
    nonisolated static let defaultDesignRepo = "mlx-community/Qwen3-TTS-12Hz-1.7B-VoiceDesign-4bit"
    nonisolated static let defaultQwenRepo = "mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit"
    /// The full-precision model: about twice the memory, slightly better sound.
    static let fullQwenRepo = "mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-bf16"

    @Published var handsFree: Bool { didSet { d.set(handsFree, forKey: "handsFree.v2") } }
    @Published var silenceSeconds: Double { didSet { d.set(silenceSeconds, forKey: "silenceSeconds") } }
    /// Whether the narrator reads the A/B/C options aloud (they always show on screen).
    @Published var readOptions: Bool { didSet { d.set(readOptions, forKey: "readOptions") } }
    /// What happens once the mic has heard a reply: send it, hold it for a few seconds, or put it in the text box.
    @Published var sendMode: HeardSendMode { didSet { d.set(sendMode.rawValue, forKey: "sendMode") } }
    @Published var sendHoldSeconds: Double { didSet { d.set(sendHoldSeconds, forKey: "sendHoldSeconds") } }

    @Published var imageBackend: String { didSet { d.set(imageBackend, forKey: "imageBackend") } }
    @Published var autoIllustrate: Bool { didSet { d.set(autoIllustrate, forKey: "autoIllustrate") } }
    @Published var comfyWorkflow: String { didSet { d.set(comfyWorkflow, forKey: "comfyWorkflow") } }
    @Published var comfyPreset: ComfyPreset { didSet { d.set(comfyPreset.rawValue, forKey: "comfyPreset") } }
    /// Draw characters' reference sheets on the PC by themselves, once each.
    @Published var autoSheets: Bool { didSet { d.set(autoSheets, forKey: "autoSheets") } }
    /// When the PC can't be reached, draw with the free web generator instead of skipping the picture.
    @Published var comfyFallbackWeb: Bool { didSet { d.set(comfyFallbackWeb, forKey: "comfyFallbackWeb") } }

    private let d = UserDefaults.standard
    private var handsFreeSink: AnyCancellable?

    init() {
        // A new install starts with what works on every phone without downloads: Apple voices, no pictures.
        // Earlier installs keep what they had.
        let fresh = d.object(forKey: "settings.installed") == nil && StoryStore.shared.stories().isEmpty
        if d.object(forKey: "settings.installed") == nil { d.set(Date(), forKey: "settings.installed") }
        apiKey = Keychain.get("anthropic-api-key") ?? ""
        model = d.string(forKey: "model") ?? "claude-opus-5-5"
        effort = d.string(forKey: "effort") ?? "medium"     // GUESS: medium balances speed and story quality
        fastMode = d.bool(forKey: "fastMode")
        askModel = d.string(forKey: "askModel") ?? "claude-haiku-5-5"
        voiceID = d.string(forKey: "voiceID") ?? (Narrator.bestDefaultVoice()?.identifier ?? "")
        speechRate = d.object(forKey: "speechRate") as? Double ?? Double(AVSpeechUtteranceDefaultSpeechRate)
        narratorProfile = d.data(forKey: "narratorProfile").flatMap { try? JSONDecoder().decode(VoiceProfile.self, from: $0) }
            ?? (fresh ? VoiceProfile(engine: .apple, voice: d.string(forKey: "voiceID") ?? (Narrator.bestDefaultVoice()?.identifier ?? ""))
                      : VoiceProfile(engine: .kokoro, voice: VoiceCatalog.defaultVoice(for: .kokoro)))
        characterEngine = TTSEngine(rawValue: d.string(forKey: "characterEngine") ?? "") ?? (fresh ? .apple : .kokoro)
        kokoroRepo = d.string(forKey: "kokoroRepo") ?? Self.defaultKokoroRepo
        // Earlier builds defaulted to the full-precision model, which didn't fit; move those to 8-bit.
        cloneRepo = d.string(forKey: "cloneRepo") ?? Self.defaultCloneRepo
        designRepo = d.string(forKey: "designRepo") ?? Self.defaultDesignRepo
        let savedQwen = d.string(forKey: "qwenRepo")
        qwenRepo = (savedQwen == nil || savedQwen == Self.fullQwenRepo) ? Self.defaultQwenRepo : savedQwen!
        launchNotice = TTSHost.checkLastLaunch()
        // Off unless turned on: listening right after narration too easily picked up talk in the room.
        handsFree = d.object(forKey: "handsFree.v2") as? Bool ?? false
        readOptions = d.object(forKey: "readOptions") as? Bool ?? true
        sendMode = HeardSendMode(rawValue: d.string(forKey: "sendMode") ?? "") ?? .hold
        sendHoldSeconds = d.object(forKey: "sendHoldSeconds") as? Double ?? 3
        silenceSeconds = d.object(forKey: "silenceSeconds") as? Double ?? 2.5
        let savedBackend = d.string(forKey: "imageBackend") ?? ""
        let backend = ImageBackendKind(stored: savedBackend)?.rawValue ?? (fresh ? ImageBackendKind.off : ImageBackendKind.apple).rawValue
        if backend != savedBackend { d.set(backend, forKey: "imageBackend") }     // earlier versions saved the long names
        imageBackend = backend
        YourPC.migrate()
        autoIllustrate = d.object(forKey: "autoIllustrate") as? Bool ?? true
        comfyWorkflow = d.string(forKey: "comfyWorkflow") ?? ""
        comfyPreset = ComfyPreset(rawValue: d.string(forKey: "comfyPreset") ?? "") ?? .qwenEdit
        autoSheets = d.object(forKey: "autoSheets") as? Bool ?? true
        comfyFallbackWeb = d.bool(forKey: "comfyFallbackWeb")
        // A joined phone's "go quiet" voice command turns hands-free off; keep this switch the same.
        handsFreeSink = NotificationCenter.default.publisher(for: .handsFreeChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let on = self.d.object(forKey: "handsFree.v2") as? Bool ?? false
                if self.handsFree != on { self.handsFree = on }
            }
    }

    var client: ClaudeClient {
        ClaudeClient(apiKey: apiKey, model: model, effort: effort, fastMode: fastMode)
    }

    var askClient: ClaudeClient {
        ClaudeClient(apiKey: apiKey, model: askModel, effort: "low", fastMode: false)
    }

    /// The saved model names, readable from anywhere (screens opened from a story don't carry the settings).
    nonisolated static var savedRepos: [TTSEngine: String] {
        let d = UserDefaults.standard
        return [.kokoro: d.string(forKey: "kokoroRepo") ?? defaultKokoroRepo,
                .qwen3: d.string(forKey: "qwenRepo") ?? defaultQwenRepo,
                .custom: d.string(forKey: "cloneRepo") ?? defaultCloneRepo,
                .design: d.string(forKey: "designRepo") ?? defaultDesignRepo]
    }

    var ttsRepos: [TTSEngine: String] { [.kokoro: kokoroRepo, .qwen3: qwenRepo, .custom: cloneRepo, .design: designRepo] }

    /// ComfyUI on the player's PC (Settings > Your PC).
    var comfyBaseURL: URL? { YourPC.comfyURL }

    /// The built-in PC graph and the iPhone model keep characters consistent from their reference sheets.
    var usesReferenceSheets: Bool {
        backendKind == .phone ? PictureModel.folder != nil : backendKind == .comfyUI && comfyPreset == .qwenEdit && comfyBaseURL != nil
    }

    var backendKind: ImageBackendKind { ImageBackendKind(stored: imageBackend) ?? .apple }

    /// The automatic image engine, or nil when pictures come from Apple's sheet (or are off).
    var backend: ImageBackend? {
        switch backendKind {
        case .phone: return PictureModel.folder != nil ? PhonePainter() : nil      // nil until the model is downloaded
        case .web: return PollinationsBackend()
        case .comfyUI:
            guard let url = comfyBaseURL else { return nil }
            switch comfyPreset {
            case .qwenEdit: return QwenEditBackend(baseURL: url)
            case .custom: return ComfyUIBackend(baseURL: url, workflowTemplate: comfyWorkflow)
            }
        case .apple, .off: return nil
        }
    }
}

enum Keychain {
    static func set(_ value: String, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard !value.isEmpty else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// What the app does with a spoken reply once the mic stops.
enum HeardSendMode: String, CaseIterable, Identifiable {
    case now, hold, review
    var id: String { rawValue }
    var label: String {
        switch self {
        case .now: "Send right away"
        case .hold: "Wait a moment so I can cancel"
        case .review: "Put it in the text box to check"
        }
    }
}

/// How pictures are made on the PC.
enum ComfyPreset: String, CaseIterable, Identifiable {
    case qwenEdit, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .qwenEdit: "Consistent characters (Qwen Image Edit)"
        case .custom: "Custom workflow"
        }
    }
}

extension Notification.Name {
    /// Hands-free was switched somewhere other than this settings object (a joined phone's voice command).
    static let handsFreeChanged = Notification.Name("adventureVoice.handsFreeChanged")
}
