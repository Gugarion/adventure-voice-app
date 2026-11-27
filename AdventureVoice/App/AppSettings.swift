import Foundation
import Security
import AVFoundation

/// User settings. The API key goes in the Keychain; everything else in UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    static let models = ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]
    static let efforts = ["low", "medium", "high"]

    @Published var apiKey: String { didSet { Keychain.set(apiKey, for: "anthropic-api-key") } }
    @Published var model: String { didSet { d.set(model, forKey: "model") } }
    @Published var effort: String { didSet { d.set(effort, forKey: "effort") } }
    @Published var fastMode: Bool { didSet { d.set(fastMode, forKey: "fastMode") } }

    @Published var voiceID: String { didSet { d.set(voiceID, forKey: "voiceID") } }
    @Published var speechRate: Double { didSet { d.set(speechRate, forKey: "speechRate") } }
    @Published var handsFree: Bool { didSet { d.set(handsFree, forKey: "handsFree") } }
    @Published var silenceSeconds: Double { didSet { d.set(silenceSeconds, forKey: "silenceSeconds") } }

    @Published var imageBackend: String { didSet { d.set(imageBackend, forKey: "imageBackend") } }
    @Published var autoIllustrate: Bool { didSet { d.set(autoIllustrate, forKey: "autoIllustrate") } }
    @Published var comfyURL: String { didSet { d.set(comfyURL, forKey: "comfyURL") } }
    @Published var comfyWorkflow: String { didSet { d.set(comfyWorkflow, forKey: "comfyWorkflow") } }

    private let d = UserDefaults.standard

    init() {
        apiKey = Keychain.get("anthropic-api-key") ?? ""
        model = d.string(forKey: "model") ?? "claude-opus-5-5"
        effort = d.string(forKey: "effort") ?? "medium"     // GUESS: medium balances speed and story quality
        fastMode = d.bool(forKey: "fastMode")
        voiceID = d.string(forKey: "voiceID") ?? (Narrator.bestDefaultVoice()?.identifier ?? "")
        speechRate = d.object(forKey: "speechRate") as? Double ?? Double(AVSpeechUtteranceDefaultSpeechRate)
        handsFree = d.object(forKey: "handsFree") as? Bool ?? true
        silenceSeconds = d.object(forKey: "silenceSeconds") as? Double ?? 2.5
        let savedBackend = d.string(forKey: "imageBackend") ?? ""
        imageBackend = ImageBackendKind(rawValue: savedBackend)?.rawValue ?? ImageBackendKind.apple.rawValue
        autoIllustrate = d.object(forKey: "autoIllustrate") as? Bool ?? true
        comfyURL = d.string(forKey: "comfyURL") ?? "http://192.168.1.50:8188"
        comfyWorkflow = d.string(forKey: "comfyWorkflow") ?? ""
    }

    var client: ClaudeClient {
        ClaudeClient(apiKey: apiKey, model: model, effort: effort, fastMode: fastMode)
    }

    var backendKind: ImageBackendKind { ImageBackendKind(rawValue: imageBackend) ?? .apple }

    /// The automatic image engine, or nil when pictures come from Apple's sheet (or are off).
    var backend: ImageBackend? {
        switch backendKind {
        case .web: return PollinationsBackend()
        case .comfyUI:
            guard let url = URL(string: comfyURL) else { return nil }
            return ComfyUIBackend(baseURL: url, workflowTemplate: comfyWorkflow)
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
