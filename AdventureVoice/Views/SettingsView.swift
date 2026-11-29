import SwiftUI
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var s: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var voices = Narrator.availableVoices()
    @StateObject private var previewNarrator = Narrator()
    @State private var previewNote: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("sk-ant-...", text: $s.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Anthropic API key") } footer: {
                    Text("Create one at console.anthropic.com. It's stored in your iPhone's Keychain and only sent to Anthropic.")
                }

                Section {
                    Picker("Model", selection: $s.model) {
                        ForEach(AppSettings.models, id: \.self) { Text($0) }
                    }
                    Picker("Effort", selection: $s.effort) {
                        ForEach(AppSettings.efforts, id: \.self) { Text($0.capitalized) }
                    }
                    Toggle("Fast mode (about 2x the price)", isOn: $s.fastMode)
                } header: { Text("Dungeon Master") } footer: {
                    Text("Low effort answers fastest. Medium is a good default for storytelling.")
                }

                Section {
                    VoiceEditor(profile: $s.narratorProfile)
                    Button("Hear the narrator", systemImage: "play.circle") {
                        preview("The hull groans as the ship turns into the wind. What do you do?", s.narratorProfile)
                    }
                    VoiceDownloadBars()
                    if let note = previewNote { Text(note).font(.caption).foregroundStyle(.secondary) }
                } header: { Text("Narrator") } footer: {
                    Text("Kokoro and Qwen3-TTS run on your iPhone. Each downloads once (use Wi-Fi), and Apple voices read until it's ready. Qwen3-TTS sounds the most expressive but needs much more memory; check it with Test voice engines below.")
                }

                Section {
                    Picker("New characters use", selection: $s.characterEngine) {
                        ForEach(TTSEngine.speaking) { Text($0.label).tag($0) }
                    }
                } header: { Text("Character voices") } footer: {
                    Text("Each character gets their own voice the first time they speak, picked from how the DM describes them. Change any of them during a story from the menu > Character voices.")
                }

                Section {
                    Picker("Apple voice", selection: $s.voiceID) {
                        ForEach(voices, id: \.identifier) { v in
                            Text("\(v.name) (\(VoiceCatalog.qualityLabel(v.quality)), \(v.language))").tag(v.identifier)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    VStack(alignment: .leading) {
                        Text("Apple speaking rate")
                        Slider(value: $s.speechRate, in: Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate))
                    }
                    Button("Refresh voice list") { voices = Narrator.availableVoices() }
                } header: { Text("Apple voices") } footer: {
                    Text("Used when the narrator is set to Apple, and as the backup while a neural voice downloads, when memory is short, or when the app is in the background. For the best ones, download a Premium voice in iPhone Settings > Accessibility > Read & Speak > Voices > English, then tap Refresh. iOS doesn't let other apps use Siri's own voices.")
                }

                Section {
                    NavigationLink("My voices: design or clone") { MyVoicesView() }
                    NavigationLink("Test voice engines") { VoiceEngineTestView() }
                    DisclosureGroup("Model downloads (advanced)") {
                        TextField("Kokoro model", text: $s.kokoroRepo)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().font(.caption.monospaced())
                        TextField("Qwen3-TTS model", text: $s.qwenRepo)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().font(.caption.monospaced())
                        TextField("Voice clone model", text: $s.cloneRepo)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().font(.caption.monospaced())
                        TextField("Voice designer model", text: $s.designRepo)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().font(.caption.monospaced())
                        Button("Reset to defaults") {
                            s.kokoroRepo = AppSettings.defaultKokoroRepo
                            s.qwenRepo = AppSettings.defaultQwenRepo
                            s.cloneRepo = AppSettings.defaultCloneRepo
                            s.designRepo = AppSettings.defaultDesignRepo
                        }
                    }
                } footer: {
                    Text("Hugging Face model names. The defaults are the tested ones.")
                }

                Section {
                    Toggle("Read the A/B/C options aloud", isOn: $s.readOptions)
                    Toggle("Listen automatically after narration", isOn: $s.handsFree)
                    VStack(alignment: .leading) {
                        Text("Pause before I stop listening: \(s.silenceSeconds, specifier: "%.1f") s")
                        Slider(value: $s.silenceSeconds, in: 0.8...4, step: 0.1)
                    }
                    Picker("After I stop talking", selection: $s.sendMode) {
                        ForEach(HeardSendMode.allCases) { Text($0.label).tag($0) }
                    }
                    if s.sendMode == .hold {
                        VStack(alignment: .leading) {
                            Text("Wait before sending: \(Int(s.sendHoldSeconds)) s")
                            Slider(value: $s.sendHoldSeconds, in: 2...8, step: 1)
                        }
                    }
                } header: {
                    Text("Listening")
                } footer: {
                    Text("When listening is automatic, a short tone plays just before the mic opens. While it listens you can cancel or send early, and while the DM is thinking you can cancel the turn to get your words back.")
                }

                Section {
                    Picker("Drawn by", selection: $s.imageBackend) {
                        ForEach(ImageBackendKind.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    if s.backendKind.isAutomatic {
                        Toggle("Illustrate every turn", isOn: $s.autoIllustrate)
                    }
                    if s.imageBackend == ImageBackendKind.comfyUI.rawValue {
                        TextField("http://your-pc:8188", text: $s.comfyURL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        TextField("Paste the ComfyUI workflow (Export API)", text: $s.comfyWorkflow, axis: .vertical)
                            .lineLimit(3...8).font(.caption.monospaced())
                    }
                } header: { Text("Illustrations") } footer: {
                    Text(illustrationFooter)
                }
            }
            .navigationTitle("Settings")
            .onDisappear { previewNarrator.stop() }
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private var illustrationFooter: String {
        switch s.backendKind {
        case .apple:
            return "Apple's generator runs on your iPhone and needs Apple Intelligence. Since iOS 27, Apple only allows it through its own Image Playground screen, so tap Illustrate and then confirm the picture there. It opens with the scene, the fixed looks and any reference picture already filled in."
        case .web:
            return "Free and automatic, with no account. The scene description (never names or story text) is sent to pollinations.ai, a third-party service. Consistency comes from the fixed style and looks; it can't use reference pictures."
        case .comfyUI:
            return "Best consistency. Run ComfyUI on your PC and paste a workflow (Export API) with \"%PROMPT%\", \"%SEED%\" and optionally %REF_IMAGE% placeholders. Use a character LoRA or IP-Adapter for faces that stay the same."
        case .off:
            return "No pictures."
        }
    }

    private func preview(_ text: String, _ profile: VoiceProfile) {
        previewNarrator.repos = s.ttsRepos
        previewNarrator.voiceIdentifier = s.voiceID
        previewNarrator.rate = Float(s.speechRate)
        previewNarrator.narratorProfile = profile
        previewNarrator.onNotice = { note in previewNote = note }
        previewNote = nil
        previewNarrator.preview(text, profile: profile)
    }
}
