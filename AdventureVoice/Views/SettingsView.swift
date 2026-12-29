import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

/// App settings, everyday choices first: The DM, Narrator voice, Reading aloud, Hands-free, Pictures, Playing
/// with friends, Stories and backups, then On this phone, Storage, Privacy, About and, in test copies only
/// (TestBuild), a closed Developer section. Each control lives in exactly one place. Reachable from Home and, as "App settings", from
/// inside a story.
struct SettingsView: View {
    var inStory = false
    var joined = false                  // opened from a friend's table
    var story: StoryMeta? = nil         // the story it was opened from, for "Send this story to my PC"
    @EnvironmentObject var s: AppSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windows) private var windows
    @StateObject private var previewNarrator = Narrator()
    @State private var previewNote: String?
    @State private var stayActive = StayActive.enabled
    @State private var joinName = TableGuest.savedName
    @State private var keyCheck: String?
    @State private var checkingKey = false
    @State private var showDeveloper = false
    @AppStorage(DebugMirrorRules.key) private var mirrorPictures = false
    @State private var sendingStory = false
    @State private var storySent: String?
    @AppStorage("highlightReading") private var highlightReading = true
    @AppStorage("preciseWords") private var preciseWords = true
    @AppStorage(NarrationStart.key) private var narrationStart = NarrationStart.smart.rawValue
    @AppStorage("table.readAloud") private var readAloudJoined = true
    @AppStorage(TableCue.chimeKey) private var chimeWhenWaited = true
    @AppStorage(StorySync.enabledKey) private var syncStories = true
    @AppStorage(Narrator.voiceOverReadsKey) private var voiceOverReads = false

    var body: some View {
        NavigationStack {
            Form {
                if inStory {
                    Section {
                        Text("These apply to every story. This story's own voices, looks and rules are in its menu.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                theDM
                narratorVoice
                readingAloud
                handsFree
                pictures
                friends
                stories
                Section {
                    NavigationLink("Guided tours") { GuidedToursSettingsView(canPlayTutorial: !inStory) }
                    NavigationLink("App theme") { ThemeSettingsView() }
                    NavigationLink("On this phone") { ThisPhoneView() }
                    NavigationLink("Storage") { StorageView() }
                    NavigationLink("Privacy") { PrivacySettingsView(model: PhoneStats.model) }
                    NavigationLink("About") { AboutView() }
                }
                if TestBuild.isOn {
                    Section {
                        DisclosureGroup("Developer", isExpanded: $showDeveloper) {
                            NavigationLink("Voice model names") { ModelNamesView() }
                            NavigationLink("Test voice engines") { VoiceEngineTestView() }
                            if !joined { debugMirror }
                            if !inStory { ConvertLooksButton() }
                        }
                    } footer: {
                        Text("For testing. The defaults are the tested ones.")
                    }
                }
            }
            .navigationTitle(inStory ? "App settings" : "Settings")
            .onDisappear { previewNarrator.stop() }
            .toolbar { Button("Done") { dismiss() } }
        }
        .appThemed()                    // settings are always in the player's own theme, even opened from a story
    }

    // MARK: Developer: the debug mirror (DebugMirrorRules)

    @ViewBuilder private var debugMirror: some View {
        Toggle("Send pictures to my PC (for debugging)", isOn: $mirrorPictures)
        if mirrorPictures {
            Text("Each picture this phone paints, with its prompt and reference pictures, goes to the helper on Your PC.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if let story {
            Button {
                sendingStory = true
                storySent = nil
                Task {
                    let ok = await DebugMirror.sendStory(story, near: s.comfyBaseURL)
                    storySent = ok ? "Sent." : "The app couldn't send it to your PC. Check that the PC is on and that this device is connected to it, then try again."
                    sendingStory = false
                }
            } label: {
                HStack {
                    Text("Send this story to my PC").oneLine()
                    Spacer()
                    if sendingStory { ProgressView() }
                }
            }
            .disabled(sendingStory)
            if let storySent { Text(storySent).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    // MARK: The DM

    private var theDM: some View {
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
            Picker(selection: Binding(get: { QualityPreset.current(s) }, set: { $0.apply(to: s) })) {
                ForEach(QualityPreset.allCases) { q in
                    VStack(alignment: .leading) {
                        Text(q.label)
                        Text(q.note).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(q)
                }
            } label: { Text("Story quality") } currentValueLabel: { Text(QualityPreset.current(s).label) }
            .pickerStyle(.navigationLink)
            NavigationLink("More storyteller options") { StorytellerAdvanced() }
        } header: { Text("The DM") } footer: {
            Text("Your key stays in this iPhone's Keychain and is only sent to Anthropic. Joining a friend's game doesn't need one.")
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

    // MARK: Narrator voice

    private var narratorVoice: some View {
        Section {
            VoiceEditor(profile: $s.narratorProfile)
            Button("Hear the narrator") {
                preview("The hull groans as the ship turns into the wind. What do you do?", s.narratorProfile)
            }
            VoiceDownloadBars()
            if let note = previewNote { Text(note).font(.caption).foregroundStyle(.secondary) }
            Picker(selection: $s.characterEngine) {
                ForEach(TTSEngine.speaking) { Text($0.label).tag($0) }
            } label: { Text("New characters use") } currentValueLabel: { Text(s.characterEngine.displayName) }
            .onChange(of: s.characterEngine) { _, e in if e == .custom { windows.withVoiceMaker {} } }
            if s.characterEngine == .custom { VoiceMakerStatus() }
            NavigationLink("Voice library: design or clone") { MyVoicesView() }
            NavigationLink("More voice options") { VoicesAdvanced() }
        } header: { Text("Narrator voice") } footer: {
            Text("The default narrator for every story. Until a voice has downloaded, its lines are shown but not read.")
        }
    }

    // MARK: Reading aloud

    private var readingAloud: some View {
        Section {
            NavigationLink { NarrationStartPicker(choice: $narrationStart) } label: {
                LabeledContent("Start reading when", value: (NarrationStart(rawValue: narrationStart) ?? .smart).label)
            }
            Toggle("Read the A/B/C options aloud", isOn: $s.readOptions)
            Toggle("Highlight words as they're read", isOn: $highlightReading)
            if highlightReading {
                Toggle("Precise word highlighting for AI voices", isOn: $preciseWords)
            }
            Toggle("Let VoiceOver read the story", isOn: $voiceOverReads)
        } header: { Text("Reading aloud") } footer: {
            Text("Precise highlighting listens to each line on the phone to find the words. With VoiceOver on, highlighting stops, and Let VoiceOver read the story keeps the narrator quiet so VoiceOver reads each new turn instead.")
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
            // Its choices are too long to sit beside the title, and a menu that wraps below it is indented.
            Picker("After I stop talking", selection: $s.sendMode) {
                ForEach(HeardSendMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.navigationLink)
            if s.sendMode == .hold {
                VStack(alignment: .leading) {
                    Text("Wait before sending: \(Int(s.sendHoldSeconds)) s")
                    Slider(value: $s.sendHoldSeconds, in: 2...8, step: 1)
                }
            }
            NavigationLink("Voice commands") { VoiceCommandsView(showHost: !joined) }
        } header: { Text("Hands-free") } footer: {
            Text("Hands-free listens after each turn is read: a short tone plays just before the mic opens, and if it hears nothing it listens once more, then waits for a tap. Problems are read out too. These apply when you join a friend's game as well.")
        }
    }

    // MARK: Pictures

    private var pictures: some View {
        Section {
            Picker("Painted by", selection: Binding(get: { s.backendKind }, set: { s.imageBackend = $0.rawValue })) {
                ForEach(ImageBackendKind.allCases) { Text($0.label).tag($0) }
            }
            if s.backendKind == .phone {
                PictureModelRow()
                if !ThisPhone.mayRun(.pictures) {
                    Text("This phone doesn't paint pictures itself right now. See On this phone, below.")
                        .font(.caption).foregroundStyle(.theme(.alert))
                }
            }
            if s.backendKind.isAutomatic {
                Toggle("Paint every turn", isOn: $s.autoIllustrate)
            }
            // The PC, its address and its checks appear only once it's the chosen painter.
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
            Toggle("Read aloud when I join a friend's game", isOn: $readAloudJoined)
            Toggle("Chime when the table is waiting on me", isOn: $chimeWhenWaited)
        } header: { Text("Playing with friends") } footer: {
            Text("While you host or join, switching to another app keeps you at the table; lines not yet voiced are skipped until you're back. The chime plays once when it's your turn or a vote waits on you, with a tap you can feel.")
        }
    }

    // MARK: Stories and backups

    private var stories: some View {
        Section {
            Toggle("Sync stories with iCloud", systemImage: "icloud", isOn: $syncStories)
                .onChange(of: syncStories) { _, on in if on { Task { await StorySync.shared.sync() } } }
            BackupControls()
            StoryFileImport()
        } header: { Text("Stories and backups") } footer: {
            Text("Sync keeps your stories the same on your devices, in a private part of your iCloud only this app reads. A backup is one file with your stories, pictures, looks and voices.")
        }
    }

    private var illustrationFooter: String {
        switch s.backendKind {
        case .phone:
            return "Paints on your iPhone with FLUX.2 klein, a free open model, with no PC or internet needed once it's downloaded. Each character is painted once on a reference sheet (from their photo if they have one), and every scene is painted from those sheets, so faces and outfits stay the same. A picture takes about a minute and paints only while nothing is being read."
        case .apple:
            return "Apple's generator runs on your iPhone and needs Apple Intelligence. Since iOS 27, Apple only allows it through its own Image Playground screen, so tap Paint and then confirm the picture there."
        case .web:
            return "Free and automatic, with no account. The scene description (never names or story text) is sent to pollinations.ai, a third-party service. It can't use reference pictures."
        case .comfyUI:
            return s.comfyPreset == .qwenEdit
                ? "Best consistency. Your PC paints each character once on a reference sheet, then every scene from those sheets. Each picture takes a minute or two, so they paint in the background while the story goes on."
                : "Run ComfyUI on your PC and paste a workflow (Export API) with \"%PROMPT%\", \"%SEED%\" and optionally %REF_IMAGE% placeholders."
        case .off:
            return "No pictures."
        }
    }

    private func preview(_ text: String, _ profile: VoiceProfile) {
        if ThisPhone.holds(voice: profile) { return windows.explainHeld(.neuralVoices) }
        previewNarrator.repos = s.ttsRepos
        previewNarrator.voiceIdentifier = s.voiceID
        previewNarrator.rate = Float(s.speechRate)
        previewNarrator.narratorProfile = profile
        previewNarrator.onNotice = { note in previewNote = note }
        previewNote = nil
        previewNarrator.preview(text, profile: profile)
    }
}

/// "Start reading when", with what each choice means.
private struct NarrationStartPicker: View {
    @Binding var choice: String

    var body: some View {
        Form {
            Section {
                Picker("Start reading when", selection: $choice) {
                    ForEach(NarrationStart.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("AI voices are made just ahead of the reading. Smart learns how fast each voice is on this phone and starts as soon as the reading won't catch up with it. Waiting for the whole turn is the safest, right away the quickest. The text shows as it arrives either way.")
            }
        }
        .navigationTitle("Start reading when")
    }
}

/// "Import a story from a file": a text or Markdown file of story notes, never shown once imported.
struct StoryFileImport: View {
    @State private var message: String?
    @Environment(\.windows) private var windows

    var body: some View {
        Button("Import a story from a file", systemImage: "square.and.arrow.down") {
            windows.importFile([.plainText, UTType(filenameExtension: "md") ?? .plainText]) { url in
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                    message = "Couldn't read that file."
                    return
                }
                let story = StoryStore.shared.importStory(text, fileName: url.deletingPathExtension().lastPathComponent)
                message = "Added \u{201C}\(story.title)\u{201D} to your stories."
                NotificationCenter.default.post(name: StorySync.changed, object: nil)
            }
        }
        if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
    }
}

/// Everything that takes space, with its size and a way to clean it up.
struct StorageView: View {
    @AppStorage(DataSaver.allowKey) private var mobileData = false
    @AppStorage(LibraryOnPhone.looksKey) private var looks = true
    @State private var storage: String?
    @State private var cleaning = false
    @State private var cleanResult: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Stories and pictures", value: storage ?? "...")
                Button {
                    cleaning = true
                    Task {
                        let freed = await Task.detached { StoryStore.shared.cleanUp() }.value
                        cleanResult = freed > 0 ? "Freed \(ModelStorage.label(freed))." : "Nothing to clear."
                        cleaning = false
                        await measure()
                    }
                } label: {
                    HStack {
                        Text("Free up space")
                        Spacer()
                        if cleaning { ProgressView() } else if let cleanResult { Text(cleanResult).foregroundStyle(.secondary) }
                    }
                }
                .disabled(cleaning)
            } header: { Text("Stories") } footer: {
                Text("Free up space keeps the newest \(StoryStore.keptBibleVersions) versions of each story's notes, removes picture files nothing uses, and drops pictures from tables you haven't joined for a month. Your stories, chosen pictures and looks stay.")
            }
            DownloadedModelsSection()
            Section("Picture model") {
                PictureModelStorageRow()
            }
            Section {
                Toggle("Download big files on mobile data", isOn: $mobileData)
            } footer: {
                Text("Off: voice and picture models (hundreds of megabytes or more) wait for Wi-Fi, and the story carries on meanwhile.")
            }
            if LibraryOnPhone.shared.isOnline {
                Section {
                    Toggle("Look for universe updates", isOn: $looks)
                } footer: {
                    Text("Once a day, when you have an official universe, the app asks our website what's new. Nothing downloads until you choose it.")
                }
            }
        }
        .navigationTitle("Storage")
        .task { await measure() }
    }

    private func measure() async {
        let root = StoryStore.shared.root.deletingLastPathComponent()
        let bytes = await Task.detached {
            ModelStorage.size(of: root.appendingPathComponent("Stories")) + ModelStorage.size(of: root.appendingPathComponent("Universes"))
                + ModelStorage.size(of: root.appendingPathComponent("TablePictures"))
        }.value
        storage = ModelStorage.label(bytes)
    }
}

/// The version, the policies and support (when this build has their addresses), and credits.
struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    /// A web address from this build's settings (set when the app is built, never written into the code).
    private func link(_ key: String) -> URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: key) as? String, !s.isEmpty, s.hasPrefix("https://") else { return nil }
        return URL(string: s)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: version)
                if let url = link("PrivacyPolicyURL") { Link("Privacy policy", destination: url) }
                if let url = link("SupportURL") { Link("Support", destination: url) }
                if let url = SupportMail.url { Link("Email support", destination: url) }
            }
            Section {
                Text("Stories are told by Claude, from Anthropic, with your own API key.")
                Text("Voices: Kokoro and Qwen3-TTS, run on this iPhone with mlx-audio-swift and MLX.")
                Text("Pictures on this iPhone: FLUX.2 klein 4B by Black Forest Labs (Apache 2.0), adapted from mlx-swift-image (MIT).")
            } header: { Text("Credits") } footer: {
                Text("Models are downloaded from Hugging Face when you choose them; none are bundled. Full licence texts are in the app's third-party notices.")
            }
            Section {
                Group {
                    Text("Your API key stays in this iPhone's Keychain and is sent only to Anthropic.")
                    Text("Anthropic gets the story and everyone's moves, to tell it. It also gets a character's photo, once, to describe it; a picture you choose to design something from; and painted pictures when you ask for a review of the looks or a fix. A picture painted from a photo shows that person's likeness.")
                    Text("If you paint on your own PC, it gets the descriptions and reference pictures, character photos included. If you choose the free web painter, it gets only the scene description.")
                    Text("At a shared table, the players' phones exchange the story, moves, pictures and the voices it's read in. A character's photo goes only to the host, and a cloned voice is shared only if its owner turns on Players at my table can hear it.")
                    Text("Apple's speech recognition turns what you say into text, on this iPhone where it can and on Apple's servers otherwise. Stories sync through your own iCloud unless you turn that off.")
                    if LibraryOnPhone.shared.isOnline {
                        Text("Browse universes gets its list, covers and downloads from our website. Like any website, it sees your IP address. Nothing about you or your stories is sent.")
                    }
                }
                .font(.callout)
            } header: { Text("Your data") }
        }
        .navigationTitle("About")
    }
}

/// The Hugging Face model names for the voices: for testing only, with a reset.
struct ModelNamesView: View {
    @EnvironmentObject var s: AppSettings

    var body: some View {
        Form {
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
            } footer: {
                Text("Hugging Face model names. The defaults are the tested ones; a wrong name stops that voice from downloading.")
            }
        }
        .navigationTitle("Voice model names")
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
        case .custom: "Custom (see More storyteller options)"
        }
    }

    /// How it differs, in speed and cost.
    var note: String {
        switch self {
        case .best: "The richest writing. Slower, and costs the most per turn."
        case .balanced: "Strong writing at a lower cost. A good default."
        case .cheapest: "The fastest and lowest cost, with simpler writing."
        case .custom: "Your own model and effort."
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
                Text("Answers Ask the DM and lore look-ups, and gives tips when you save a look, the art style or a change to the story. None of it changes the story. Haiku costs the least.")
            }
        }
        .navigationTitle("More storyteller options")
    }
}

/// The Apple fallback voice and steady Qwen3 voices.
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
                Text("Used for the narrator or characters set to Apple, and for short spoken notices. For the best ones, download a Premium voice in iPhone Settings > Accessibility > Read & Speak > Voices > English, then tap Refresh.")
            }
            Section {
                Toggle("Steady Qwen3 voices", isOn: $lockQwen)
            } footer: {
                Text("Steady voices record each Qwen3 voice once and speak every line from that recording, so a character sounds the same all story.")
            }
        }
        .navigationTitle("More voice options")
    }
}

/// Pictures on the player's PC: picture preset, workflow, sheets, fallback and a check of the models.
/// The PC's address is in Your PC.
struct MyPCSettings: View {
    @EnvironmentObject var s: AppSettings
    @State private var pcCheck: String?
    @State private var checkingPC = false
    @State private var checker: String?         // what the PC helper says of the check for mistakes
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
                    Toggle("Paint character reference sheets automatically", isOn: $s.autoSheets)
                    Toggle("Check sheet backgrounds", isOn: $s.checkSheets)
                    Toggle("Check sheets for mistakes", isOn: $s.checkFaults)
                    if s.checkFaults, let note = SheetCheckRules.missing(checker) {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                    }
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
            } footer: {
                if s.comfyPreset != .custom {
                    Text("A character sheet from your PC that doesn't have a plain background is painted again, twice at most. Checking for mistakes, such as an extra figure or the wrong tusks, has a vision model on your PC look at each new character sheet. It misses some, and it adds about a minute to each. Pictures painted on this phone aren't checked.")
                }
            }
        }
        .navigationTitle("Pictures on my PC")
        .task(id: s.checkFaults) {
            guard s.checkFaults else { return }
            let status = await PCHelper.status()
            checker = status == nil ? nil : status?["checker"]?.stringValue ?? "old"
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

}

/// Everything the app does when you say it, instead of sending it to the story.
struct VoiceCommandsView: View {
    var showHost = true             // left out on a joined phone, where they do nothing

    var body: some View {
        List {
            Section {
                ForEach(VoiceCommand.helpLines, id: \.said) { row($0) }
            } footer: {
                Text("Say one on its own when the mic is open. Anything else goes to the story as your move.")
            }
            if showHost {
                Section("On your own stories") {
                    ForEach(VoiceCommand.hostHelp, id: \.said) { row($0) }
                }
            }
        }
        .navigationTitle("Voice commands")
    }

    private func row(_ c: (said: String, does: String)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(c.said).font(.callout.bold())
            Text(c.does).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The player's computer: one address for pictures and the PC helper, the helper's token,
/// a connection test, and the ports for anyone who set things up differently.
struct YourPCSettings: View {
    @AppStorage(YourPC.hostKey) private var host = ""
    @AppStorage("pcHelperToken") private var token = ""
    @AppStorage(YourPC.comfyPortKey) private var comfyPort = YourPC.defaultComfyPort
    @AppStorage(YourPC.helperPortKey) private var helperPort = YourPC.defaultHelperPort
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
                Text("Your PC's name on your tailnet (or its address at home). Pictures from ComfyUI and the PC helper both use it. Type the token if you started the PC helper with one.")
            }
            Section {
                DisclosureGroup("Ports") {
                    port("Pictures (ComfyUI)", $comfyPort, YourPC.defaultComfyPort)
                    port("PC helper", $helperPort, YourPC.defaultHelperPort)
                    Button("Reset to defaults") {
                        comfyPort = YourPC.defaultComfyPort
                        helperPort = YourPC.defaultHelperPort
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
                lines.append("PC helper: answering. Pictures: \(word(status["comfy"]?.stringValue)).")
            } else {
                lines.append("PC helper: no answer on port \(YourPC.helperPort) (or the token doesn't match). Without it, start ComfyUI on the PC yourself.")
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
