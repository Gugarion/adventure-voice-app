import SwiftUI
import AVFoundation

/// Settings in seven groups, everyday choices first and technical ones under Advanced.
/// Each control lives in exactly one place.
/// Reachable from the Library and from inside a story.
struct SettingsView: View {
    @EnvironmentObject var s: AppSettings
    @Environment(\.dismiss) private var dismiss
    @StateObject private var previewNarrator = Narrator()
    @State private var previewNote: String?
    @State private var stayActive = StayActive.enabled
    @State private var joinName = TableGuest.savedName
    @State private var keyCheck: String?
    @State private var checkingKey = false
    @State private var storage: String?
    @State private var cleaning = false
    @State private var cleanResult: String?
    @AppStorage("highlightReading") private var highlightReading = true
    @AppStorage("preciseWords") private var preciseWords = true
    @AppStorage(NarrationStart.key) private var narrationStart = NarrationStart.smart.rawValue
    @AppStorage("table.readAloud") private var readAloudJoined = true
    @AppStorage(TurnAlerts.enabledKey) private var alertsOn = false
    @AppStorage(TurnAlerts.tableKey) private var alertTable = ""
    @AppStorage(TurnAlerts.serverKey) private var alertServer = ""
    @State private var alertNote: String?
    @State private var showTopic = false
    @Environment(\.openURL) private var openURL
    @AppStorage(YourPC.hostKey) private var pcHost = ""

    var body: some View {
        NavigationStack {
            Form {
                storyteller
                voices
                handsFree
                pictures
                yourPC
                friends
                backups
            }
            .navigationTitle("Settings")
            .onDisappear { previewNarrator.stop() }
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    // MARK: Storyteller

    private var storyteller: some View {
        Section {
            SecureField("Anthropic API key (sk-ant-...)", text: $s.apiKey)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onChange(of: s.apiKey) { _, _ in keyCheck = nil }
            Button {
                testKey()
            } label: {
                HStack { Text("Test the key"); if checkingKey { Spacer(); ProgressView() } }
            }
            .disabled(s.apiKey.isEmpty || checkingKey)
            if let keyCheck { Text(keyCheck).font(.caption).foregroundStyle(.secondary) }
            Picker("Storytelling", selection: Binding(get: { QualityPreset.current(s) }, set: { $0.apply(to: s) })) {
                ForEach(QualityPreset.allCases) { Text($0.label).tag($0) }
            }
            NavigationLink("Advanced") { StorytellerAdvanced() }
        } header: { Text("Storyteller") } footer: {
            Text("The story runs on Claude with your API key, from console.anthropic.com. It's kept in your iPhone's Keychain and only sent to Anthropic; testing it doesn't use any of your credit. You don't need a key to join a friend's game.")
        }
    }

    private func testKey() {
        checkingKey = true
        keyCheck = nil
        let key = s.apiKey
        Task {
            keyCheck = await ClaudeClient.checkKey(key)
            checkingKey = false
        }
    }

    // MARK: Voices

    private var voices: some View {
        Section {
            VoiceEditor(profile: $s.narratorProfile)
            Button("Hear the narrator", systemImage: "play.circle") {
                preview("The hull groans as the ship turns into the wind. What do you do?", s.narratorProfile)
            }
            VoiceDownloadBars()
            if let note = previewNote { Text(note).font(.caption).foregroundStyle(.secondary) }
            Picker("New characters use", selection: $s.characterEngine) {
                ForEach(TTSEngine.speaking) { Text($0.label).tag($0) }
            }
            NavigationLink("Voice library: design or clone") { MyVoicesView() }
            Picker("Start reading when", selection: $narrationStart) {
                ForEach(NarrationStart.allCases) { Text($0.label).tag($0.rawValue) }
            }
            Toggle("Read the A/B/C options aloud", isOn: $s.readOptions)
            Toggle("Read the story aloud on joined phones", isOn: $readAloudJoined)
            Toggle("Highlight words as they're read", isOn: $highlightReading)
            if highlightReading {
                Toggle("Precise word highlighting for AI voices", isOn: $preciseWords)
            }
            NavigationLink("Advanced") { VoicesAdvanced() }
        } header: { Text("Voices") } footer: {
            Text("Kokoro and Qwen3-TTS run on your iPhone; each downloads once (use Wi-Fi) and Apple voices read until it's ready. This narrator is the default for every story; a story can have its own, and each character gets their own voice the first time they speak (both in the story's menu, under Customize > Voices). Precise highlighting listens to each line on the phone to find the words, and highlights the sentence when it can't be sure. AI voices are made just ahead of the reading. Smart learns how fast each voice is on this phone and starts as soon as the reading won't catch up with it; waiting for the whole turn is the safest, right away the quickest. The text shows as it arrives either way.")
        }
    }

    // MARK: Hands-free

    private var handsFree: some View {
        Section {
            Toggle("Hands-free", isOn: $s.handsFree)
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
        } header: { Text("Hands-free") } footer: {
            Text("Hands-free listens after each turn is read: a short tone plays just before the mic opens, and if it hears nothing it listens once more, then waits for a tap. Problems are read out too. These apply when you join a friend's game as well.")
        }
    }

    // MARK: Pictures

    private var pictures: some View {
        Section {
            Picker("Drawn by", selection: Binding(get: { s.backendKind }, set: { s.imageBackend = $0.rawValue })) {
                ForEach(ImageBackendKind.allCases) { Text($0.label).tag($0) }
            }
            if s.backendKind == .phone {
                PictureModelRow()
            }
            if s.backendKind.isAutomatic {
                Toggle("Paint every turn", isOn: $s.autoIllustrate)
            }
            if s.backendKind == .comfyUI {
                NavigationLink("Pictures on my PC") { MyPCSettings() }
            }
        } header: { Text("Pictures") } footer: {
            Text(illustrationFooter)
        }
    }

    // MARK: Playing with friends

    private var friends: some View {
        Section {
            TextField("Your name when you join", text: $joinName)
                .onChange(of: joinName) { _, n in TableGuest.savedName = n.trimmingCharacters(in: .whitespaces) }
            Toggle("Stay at the table in the background", isOn: $stayActive)
                .onChange(of: stayActive) { _, on in StayActive.enabled = on }
            Toggle("Turn alerts (ntfy)", isOn: $alertsOn)
            if alertsOn {
                Button("Set up in ntfy", systemImage: "bell.badge") {
                    guard let url = TurnAlerts.subscribeURL else { showTopic = true; return }
                    openURL(url) { opened in if !opened { showTopic = true } }
                }
                Button("Send a test alert", systemImage: "paperplane") {
                    alertNote = "Sending..."
                    Task {
                        let ok = await TurnAlerts.post(topic: TurnAlerts.topic, reason: .test)
                        alertNote = ok ? "Sent. It should arrive in the ntfy app in a moment." : "Couldn't reach the alert server. Check your connection, or the server under Alert server."
                    }
                }
                if showTopic {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("In the ntfy app, tap + and subscribe to this topic (keep it to yourself):").font(.caption)
                        Text(TurnAlerts.topic).font(.callout.monospaced()).textSelection(.enabled)
                        Button("Copy topic") { UIPasteboard.general.string = TurnAlerts.topic }.font(.caption)
                    }
                } else {
                    Button("Show my topic") { showTopic = true }.font(.caption)
                }
                if let n = alertNote { Text(n).font(.caption).foregroundStyle(.secondary) }
            }
            TextField("Table name in alerts (when you host)", text: $alertTable)
            DisclosureGroup("Alert server") {
                TextField(TurnAlertRules.defaultServer, text: $alertServer)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            }
        } header: { Text("Playing with friends") } footer: {
            Text("While you host or join, switching to another app keeps you at the table; narration uses Apple voices until you're back. Friends playing from anywhere connect through the relay on your PC. Turn alerts reach you even when Adventure Together is closed: install the free ntfy app, subscribe once with Set up in ntfy, and the host's phone tells you when it's your turn. Alerts only say \u{201C}Your turn at\u{201D} and the table's name, never anything from the story.")
        }
    }

    // MARK: Your PC

    private var yourPC: some View {
        Section {
            NavigationLink { YourPCSettings() } label: {
                LabeledContent("Your PC", value: pcHost.isEmpty ? "Not set" : YourPC.displayName)
            }
        } header: { Text("Your PC") } footer: {
            Text("Optional. One address for the computer that paints pictures (ComfyUI), runs the PC helper, and hosts the table relay for friends who play from anywhere.")
        }
    }

    // MARK: Backups and storage

    private var backups: some View {
        Section {
            BackupControls()
            LabeledContent("Stories and pictures", value: storage ?? "...")
            Button {
                cleaning = true
                Task {
                    let freed = await Task.detached { StoryStore.shared.cleanUp() }.value
                    cleanResult = freed > 0 ? "Freed \(ModelStorage.label(freed))." : "Nothing to clear."
                    cleaning = false
                    await measureStorage()
                }
            } label: {
                HStack {
                    Text("Free up space")
                    Spacer()
                    if cleaning { ProgressView() } else if let cleanResult { Text(cleanResult).foregroundStyle(.secondary) }
                }
            }
            .disabled(cleaning)
        } header: { Text("Backups and storage") } footer: {
            Text("A backup is one file with all your stories, pictures, looks and voices; press and hold a story in the Library to back up just that one. Free up space keeps the newest \(StoryStore.keptBibleVersions) versions of each story's notes, removes picture files nothing uses, and drops pictures from tables you haven't joined for a month. Your stories, chosen pictures and looks stay.")
        }
        .task { await measureStorage() }
    }

    private func measureStorage() async {
        let root = StoryStore.shared.root.deletingLastPathComponent()
        let bytes = await Task.detached {
            ModelStorage.size(of: root.appendingPathComponent("Stories")) + ModelStorage.size(of: root.appendingPathComponent("Universes"))
                + ModelStorage.size(of: root.appendingPathComponent("TablePictures"))
        }.value
        storage = ModelStorage.label(bytes)
    }

    private var illustrationFooter: String {
        switch s.backendKind {
        case .phone:
            return "Paints on your iPhone with FLUX.2 klein, a free open model, with no PC or internet needed once it's downloaded. Each character is drawn once on a reference sheet (from their photo if they have one), and every scene is painted from those sheets, so faces and outfits stay the same. A picture takes about a minute and paints only while nothing is being read: the voices step aside while it paints and come back by themselves, and if the story needs to speak, the picture waits."
        case .apple:
            return "Apple's generator runs on your iPhone and needs Apple Intelligence. Since iOS 27, Apple only allows it through its own Image Playground screen, so tap Illustrate and then confirm the picture there. It opens with the scene, the fixed looks and any reference picture already filled in."
        case .web:
            return "Free and automatic, with no account. The scene description (never names or story text) is sent to pollinations.ai, a third-party service. Consistency comes from the fixed style and looks; it can't use reference pictures."
        case .comfyUI:
            return s.comfyPreset == .qwenEdit
                ? "Best consistency. The PC helper, if you run it, starts ComfyUI when a picture is needed and stops it after it sits idle. Your PC draws each character once on a reference sheet (front, three-quarter and profile), then paints every scene from those sheets, so faces and outfits stay the same. Each picture takes a minute or two, so they paint in the background while the story goes on. Re-roll or replace a sheet in Looks."
                : "Run ComfyUI on your PC and paste a workflow (Export API) with \"%PROMPT%\", \"%SEED%\" and optionally %REF_IMAGE% placeholders."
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


/// Best, balanced or cheapest storytelling, which sets the model and effort together.
enum QualityPreset: String, CaseIterable, Identifiable {
    case best, balanced, cheapest, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .best: "Best (Opus)"
        case .balanced: "Balanced (Sonnet)"
        case .cheapest: "Cheapest (Haiku)"
        case .custom: "Custom (see Advanced)"
        }
    }
    private var setting: (model: String, effort: String)? {
        switch self {
        case .best: ("claude-opus-5-5", "medium")
        case .balanced: ("claude-sonnet-5-5", "medium")
        case .cheapest: ("claude-haiku-5-5", "low")
        case .custom: nil
        }
    }
    @MainActor static func current(_ s: AppSettings) -> QualityPreset {
        allCases.first { $0.setting.map { $0.model == s.model && $0.effort == s.effort && !s.fastMode } ?? false } ?? .custom
    }
    @MainActor func apply(to s: AppSettings) {
        guard let set = setting else { return }
        s.model = set.model
        s.effort = set.effort
        s.fastMode = false
    }
}

/// Model, effort, fast mode and the model for questions.
struct StorytellerAdvanced: View {
    @EnvironmentObject var s: AppSettings

    var body: some View {
        Form {
            Section {
                Picker("Model", selection: $s.model) {
                    ForEach(AppSettings.models, id: \.self) { Text(AppSettings.modelName($0)).tag($0) }
                }
                Picker("Effort", selection: $s.effort) {
                    ForEach(AppSettings.efforts, id: \.self) { Text($0.capitalized) }
                }
                Toggle("Fast mode (about 2x the price)", isOn: $s.fastMode)
            } footer: {
                Text("Low effort answers fastest. Medium is a good default for storytelling.")
            }
            Section {
                Picker("Questions and lore", selection: $s.askModel) {
                    ForEach(AppSettings.models, id: \.self) { Text(AppSettings.modelName($0)).tag($0) }
                }
            } footer: {
                Text("Answers Ask the DM and lore look-ups, which can't change the story. Haiku costs the least.")
            }
        }
        .navigationTitle("Storyteller")
    }
}

/// The Apple fallback voice, steady Qwen3 voices, engine tests, downloaded models and model names.
struct VoicesAdvanced: View {
    @EnvironmentObject var s: AppSettings
    @State private var voices = Narrator.availableVoices()
    @AppStorage("tts.lockQwen") private var lockQwen = true

    var body: some View {
        Form {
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
                Text("Used when the narrator is set to Apple, and as the backup while a neural voice downloads, when memory is short, or in the background. For the best ones, download a Premium voice in iPhone Settings > Accessibility > Read & Speak > Voices > English, then tap Refresh.")
            }
            Section {
                Toggle("Steady Qwen3 voices", isOn: $lockQwen)
                NavigationLink("Test voice engines") { VoiceEngineTestView() }
                NavigationLink("Downloaded voice models") { Form { DownloadedModelsSection() }.navigationTitle("Voice models") }
            } footer: {
                Text("Steady voices record each Qwen3 voice once and speak every line from that recording, so a character sounds the same all story. Downloaded voice models shows what's on this phone and lets you delete them.")
            }
            Section {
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
            } header: { Text("Model downloads") } footer: {
                Text("Hugging Face model names. The defaults are the tested ones.")
            }
        }
        .navigationTitle("Voices")
    }
}

/// Pictures on the player's PC: picture preset, workflow, sheets, fallback and a check of the models.
/// The PC's address is in Your PC.
struct MyPCSettings: View {
    @EnvironmentObject var s: AppSettings
    @State private var pcCheck: String?
    @State private var checkingPC = false
    @AppStorage(YourPC.hostKey) private var pcHost = ""

    var body: some View {
        Form {
            Section {
                NavigationLink { YourPCSettings() } label: {
                    LabeledContent("Your PC", value: pcHost.isEmpty ? "Not set" : YourPC.displayName)
                }
            } footer: {
                Text(pcHost.isEmpty ? "Add your PC's address first." : "Change the address, token or ports here.")
            }
            Section {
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
                        Text(s.comfyPreset == .qwenEdit ? "Check the picture models" : "Check ComfyUI")
                        if checkingPC { Spacer(); ProgressView() }
                    }
                }
                .disabled(checkingPC || s.comfyBaseURL == nil)
                if let pcCheck { Text(pcCheck).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Pictures on my PC")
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

/// The player's computer: one address for pictures, the PC helper and the table relay, the helper's token,
/// a connection test, and the ports for anyone who set things up differently.
struct YourPCSettings: View {
    @AppStorage(YourPC.hostKey) private var host = ""
    @AppStorage("pcHelperToken") private var token = ""
    @AppStorage(YourPC.comfyPortKey) private var comfyPort = YourPC.defaultComfyPort
    @AppStorage(YourPC.helperPortKey) private var helperPort = YourPC.defaultHelperPort
    @AppStorage(YourPC.relayPortKey) private var relayPort = YourPC.defaultRelayPort
    @State private var result: String?
    @State private var testing = false

    var body: some View {
        Form {
            Section {
                TextField("PC address, like my-pc.tailnet.ts.net", text: $host)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .onSubmit { host = YourPC.clean(host) }
                SecureField("PC helper token (if you set one)", text: $token)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    test()
                } label: {
                    HStack { Text("Test connection"); if testing { Spacer(); ProgressView() } }
                }
                .disabled(testing || YourPC.url(port: nil) == nil)
                if let result { Text(result).font(.caption).foregroundStyle(.secondary) }
            } footer: {
                Text("Your PC's name on your tailnet (or its address at home). Pictures from ComfyUI, the PC helper and the table relay all use it. Type the token if you started the PC helper with one.")
            }
            Section {
                DisclosureGroup("Ports") {
                    port("Pictures (ComfyUI)", $comfyPort, YourPC.defaultComfyPort)
                    port("PC helper", $helperPort, YourPC.defaultHelperPort)
                    port("Table relay", $relayPort, YourPC.defaultRelayPort)
                    Button("Reset to defaults") {
                        comfyPort = YourPC.defaultComfyPort
                        helperPort = YourPC.defaultHelperPort
                        relayPort = YourPC.defaultRelayPort
                    }
                }
            } header: { Text("Advanced") } footer: {
                Text("Only change these if you set up your PC differently from the guide in the app's repository.")
            }
        }
        .navigationTitle("Your PC")
        .onDisappear { host = YourPC.clean(host) }
    }

    private func port(_ label: String, _ value: Binding<Int>, _ usual: Int) -> some View {
        LabeledContent(label) {
            TextField(String(usual), value: value, format: .number.grouping(.never))
                .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
        }
    }

    /// Asks the PC helper what's running, then checks ComfyUI itself.
    private func test() {
        host = YourPC.clean(host)
        testing = true
        result = nil
        Task {
            defer { testing = false }
            var lines: [String] = []
            let status = await PCHelper.status()
            func word(_ w: String?) -> String { w == "running" ? "running" : "stopped (starts when needed)" }
            if let status {
                lines.append("PC helper: answering. Pictures: \(word(status["comfy"]?.stringValue)). Table relay: \(word(status["relay"]?.stringValue)).")
            } else {
                lines.append("PC helper: no answer on port \(YourPC.helperPort) (or the token doesn't match). Without it, start ComfyUI and the relay on the PC yourself.")
            }
            if let url = YourPC.comfyURL, status == nil || status?["comfy"]?.stringValue == "running" {
                do {
                    let about = try await ComfyClient(baseURL: url).systemStats()
                    lines.append("Pictures: connected to ComfyUI, \(about).")
                } catch {
                    lines.append("Pictures: ComfyUI didn't answer on port \(YourPC.comfyPort).")
                }
            }
            result = lines.joined(separator: "\n")
        }
    }
}
