import SwiftUI
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var s: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var voices = Narrator.availableVoices()
    @StateObject private var previewNarrator = Narrator()
    @State private var previewNote: String?
    @State private var stayActive = StayActive.enabled
    @State private var pcCheck: String?
    @State private var helperAddress = PCHelper.address
    @State private var helperToken = PCHelper.token
    @State private var checkingPC = false
    @AppStorage("highlightReading") private var highlightReading = true
    @AppStorage("preciseWords") private var preciseWords = true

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
                        ForEach(AppSettings.models, id: \.self) { Text(AppSettings.modelName($0)).tag($0) }
                    }
                    Picker("Effort", selection: $s.effort) {
                        ForEach(AppSettings.efforts, id: \.self) { Text($0.capitalized) }
                    }
                    Toggle("Fast mode (about 2x the price)", isOn: $s.fastMode)
                    Picker("Questions and lore", selection: $s.askModel) {
                        ForEach(AppSettings.models, id: \.self) { Text(AppSettings.modelName($0)).tag($0) }
                    }
                } header: { Text("Dungeon Master") } footer: {
                    Text("Low effort answers fastest. Medium is a good default for storytelling. \"Questions and lore\" answers Ask the DM and look-ups, which can't change the story; Haiku costs the least.")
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
                    Toggle("Highlight words as they're read", isOn: $highlightReading)
                    if highlightReading {
                        Toggle("Precise word highlighting for AI voices", isOn: $preciseWords)
                        Text("Apple voices mark each word themselves. For Kokoro, Qwen3 and My voices, the phone listens to each line with its own speech recognition to find the words; when it can't be sure, the sentence is highlighted instead. Needs speech recognition allowed (the mic button asks).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Hands-free (listen after narration)", isOn: $s.handsFree)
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
                    NavigationLink("Voice commands") { VoiceCommandsView() }
                } header: {
                    Text("Listening")
                } footer: {
                    Text("With hands-free on, a short tone plays just before the mic opens; if it hears nothing it listens once more, then waits for a tap. Problems are read out too. While it listens you can cancel or send early, and while the DM is thinking you can cancel the turn to get your words back. These settings apply when you join a friend's game as well.")
                }

                Section {
                    Toggle("Stay active in the background", isOn: $stayActive)
                        .onChange(of: stayActive) { _, on in StayActive.enabled = on }
                } header: { Text("Tables") } footer: {
                    Text("While you host or join a table, switching to the camera or another app keeps you at the table. Narration switches to Apple voices until you come back, and a banner tells you when the DM answers. If a phone drops off anyway, it rejoins by itself when you return.")
                }

                Section {
                    Picker("Drawn by", selection: $s.imageBackend) {
                        ForEach(ImageBackendKind.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    if s.backendKind.isAutomatic {
                        Toggle("Illustrate every turn", isOn: $s.autoIllustrate)
                    }
                    if s.imageBackend == ImageBackendKind.comfyUI.rawValue {
                        TextField("PC address, like https://my-pc.tailnet.ts.net", text: $s.comfyURL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        Picker("Pictures made with", selection: $s.comfyPreset) {
                            ForEach(ComfyPreset.allCases) { Text($0.label).tag($0) }
                        }
                        if s.comfyPreset == .custom {
                            TextField("Paste the ComfyUI workflow (Export API)", text: $s.comfyWorkflow, axis: .vertical)
                                .lineLimit(3...8).font(.caption.monospaced())
                        } else {
                            Toggle("Draw character reference sheets automatically", isOn: $s.autoSheets)
                        }
                        Toggle("Use the free web generator when the PC is off", isOn: $s.comfyFallbackWeb)
                        Button {
                            testPC()
                        } label: {
                            HStack {
                                Text("Test connection")
                                if checkingPC { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(checkingPC || s.comfyBaseURL == nil)
                        if let pcCheck { Text(pcCheck).font(.caption).foregroundStyle(.secondary) }
                    }
                } header: { Text("Illustrations") } footer: {
                    Text(illustrationFooter)
                }

                Section {
                    TextField("PC helper address (optional)", text: $helperAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .onChange(of: helperAddress) { _, a in PCHelper.address = a }
                    SecureField("PC helper token (if you set one)", text: $helperToken)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: helperToken) { _, t in PCHelper.token = t }
                } header: { Text("Your PC") } footer: {
                    Text("The PC helper starts ComfyUI and the table relay when the app needs them, and stops them when idle. Leave the address empty to use the same computer as ComfyUI or the relay, on port 8444. If you started the helper with a token, type the same one here.")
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
            return s.comfyPreset == .qwenEdit
                ? "The PC helper, if you run it, starts ComfyUI when a picture is needed and stops it after it sits idle. Best consistency. Your PC draws each character once on a reference sheet (front, three-quarter and profile), then paints every scene from those sheets, so faces and outfits stay the same. Each picture takes a minute or two, so they paint in the background while the story goes on. Re-roll or replace a sheet in the Visual guide."
                : "Run ComfyUI on your PC and paste a workflow (Export API) with \"%PROMPT%\", \"%SEED%\" and optionally %REF_IMAGE% placeholders."
        case .off:
            return "No pictures."
        }
    }

    /// Asks the PC what it is and, for the built-in pictures, whether the model files are there.
    private func testPC() {
        guard let url = s.comfyBaseURL else { return }
        checkingPC = true
        pcCheck = nil
        let preset = s.comfyPreset
        Task {
            defer { checkingPC = false }
            let comfy = ComfyClient(baseURL: url)
            guard await PCHelper.wake("comfy", near: url, waiting: { pcCheck = "Waking your PC..." }) else {
                pcCheck = "The PC helper answered, but ComfyUI didn't start within two minutes. Its log on the PC says why."
                return
            }
            do {
                try await comfy.waitUntilReady()
                let about = try await comfy.systemStats()
                if preset == .qwenEdit {
                    _ = try await comfy.qwenEditModels()
                    pcCheck = "Connected: \(about). The Qwen Image Edit models are all there."
                } else {
                    pcCheck = "Connected: \(about)."
                }
            } catch let e as URLError where e.code == .cannotConnectToHost {
                pcCheck = "Your PC didn't answer yet. If it was just starting, try again in a minute."
            } catch {
                pcCheck = "Couldn't use the PC: \(error.localizedDescription)"
            }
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

/// Everything the app does when you say it, instead of sending it to the story.
struct VoiceCommandsView: View {
    var body: some View {
        List {
            Section {
                ForEach(VoiceCommand.help, id: \.said) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.said).font(.callout.bold())
                        Text(c.does).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Say one on its own when the mic is open. Anything else goes to the story as your move. They work the same on a joined phone, except the host-only ones.")
            }
        }
        .navigationTitle("Voice commands")
    }
}
