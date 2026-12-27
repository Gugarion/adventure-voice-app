import SwiftUI

/// Engine, voice, speed, pitch and (for Qwen3) style for one speaker.
struct VoiceEditor: View {
    @Binding var profile: VoiceProfile
    /// A character's own voice: "Voice library" then picks nobody else's saved voice by itself.
    var forCharacter = false
    /// Bumped when the saved voices change, so the voice list is read again (it's read from disk, which
    /// SwiftUI can't watch).
    @State private var voicesChanged = 0

    var body: some View {
        let _ = voicesChanged
        let options = VoiceCatalog.options(for: profile.engine)
        Picker(selection: Binding(get: { profile.engine }, set: { pick(engine: $0) })) {
            ForEach(TTSEngine.speaking) { Text($0.label).tag($0) }
        } label: { Text("Engine") } currentValueLabel: { Text(profile.engine.displayName) }
        Picker("Voice", selection: Binding(get: { profile.voice }, set: { pick(voice: $0) })) {
            if !options.contains(where: { $0.id == profile.voice }) {
                Text(profile.isWaiting ? "Being made" : profile.voice.isEmpty ? "None yet" : "Missing voice").tag(profile.voice)
            }
            ForEach(options, id: \.id) { Text($0.label).tag($0.id) }
        }
        .pickerStyle(.navigationLink)
        .onReceive(NotificationCenter.default.publisher(for: CustomVoices.changedNotification).receive(on: RunLoop.main)) { _ in
            voicesChanged += 1
        }
        VStack(alignment: .leading) {
            Text("Speed: \(profile.speed, specifier: "%.2f")x")
            Slider(value: $profile.speed, in: 0.5...2.0, step: 0.05)
        }
        VStack(alignment: .leading) {
            Text("Pitch: \(pitchLabel)")
            Slider(value: $profile.pitch, in: 0.5...2.0, step: 0.02)
        }
        if profile.engine == .qwen3 {
            TextField("How it sounds, e.g. low, gravelly, weary", text: $profile.style, axis: .vertical)
                .lineLimit(1...3)
            if VoiceAnchors.enabled {
                Text("Steady voice: the first line makes a short sample of this speaker and description, and every line after copies it, so the voice stays the same. Moods don't change a steady voice.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Re-roll this voice", systemImage: "dice") { VoiceAnchors.remove(profile) }
                    .font(.callout)
            }
        }
        if profile.engine == .custom {
            if CustomVoices.all().isEmpty {
                Text("No voices yet. Design or record one in Settings > Narrator voice > Voice library.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("A designed or cloned voice keeps the delivery of its sample, so the DM's moods don't change it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if profile.engine.isNeural, !ThisPhone.mayRun(.neuralVoices) {
            Text("This phone doesn't make these voices itself right now, so their lines are shown but not read. See Settings > On this phone.")
                .font(.caption).foregroundStyle(.theme(.alert))
        }
        if TTSHost.isDisabled(profile.engine) {
            VStack(alignment: .leading, spacing: 6) {
                Text("This engine is switched off because the app ran out of memory loading it. Its lines are skipped (the text still shows).")
                    .font(.caption).foregroundStyle(.theme(.alert))
                Button("Turn it back on") { TTSHost.reenable(profile.engine); voicesChanged += 1 }
                    .pill()
            }
        }
    }

    private func pick(engine: TTSEngine) {
        guard engine != profile.engine else { return }
        var p = profile
        p.engine = engine
        p.voice = engine == .custom && forCharacter ? "" : VoiceCatalog.defaultVoice(for: engine)
        p.design = nil
        p.tries = nil
        profile = p
    }

    private func pick(voice: String) {
        guard voice != profile.voice else { return }
        var p = profile
        p.voice = voice
        p.design = nil
        p.tries = nil
        profile = p
    }

    private var pitchLabel: String {
        abs(profile.pitch - 1) < 0.01 ? "natural" : profile.pitch < 1 ? "lower (\(Int(profile.pitch * 100))%)" : "higher (\(Int(profile.pitch * 100))%)"
    }
}

/// Every speaking character in the story and their voice. Opened from the play screen's menu.
struct CastVoicesView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windows) private var windows
    @ObservedObject private var maker = VoiceMakerDownload.shared
    @ObservedObject private var downloads = VoiceDownloads.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        StoryNarratorEditor(session: session)
                    } label: {
                        VStack(alignment: .leading) {
                            Text("Narrator").font(.headline)
                            Text(session.story.narratorVoice == nil ? "Your default (\(session.narratorProfile.summary))"
                                                                    : session.narratorProfile.summary)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if session.party.isMultiplayer {
                    Section {
                        Toggle("Lock voices for joined phones", isOn: Binding(get: { session.party.voicesLocked },
                                                                              set: { session.setVoicesLocked($0) }))
                    } footer: {
                        Text(session.party.voicesLocked
                             ? "Joined phones read the story in these voices and your narrator, including voices from your Voice library (they get a copy of the clip while they're at the table)."
                             : "Players can pick their own voices on their phone. Any voice they don't change still follows yours.")
                    }
                }
                if session.speakers.isEmpty {
                    Text("Characters get a voice the first time they speak. They'll appear here so you can change how they sound.")
                        .foregroundStyle(.secondary)
                }
                ForEach(session.speakers) { sp in
                    NavigationLink {
                        CharacterVoiceEditor(session: session, speaker: sp)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(sp.name).font(.headline)
                            Text(session.waitingVoice(sp.key, ready: maker.isReady) ?? session.voices[sp.key]?.summary ?? "No voice yet")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    if let key = session.voiceBeingMade {
                        ProgressView()
                        Text("Making the voice of \(session.speakers.first { $0.key == key }?.name ?? "a character")...")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Stop") { session.stopDesigningVoices() }.pill()
                    } else if !maker.isReady, session.voices.values.contains(where: \.isWaiting) {
                        if downloads.progress.isEmpty {
                            Text("New characters are silent until the voice designer (\(VoiceMakerDownload.sizeLabel)) is on this iPhone.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Download it", systemImage: "arrow.down.circle") {
                                windows.withVoiceMaker { [weak session] in session?.platform.makeVoices() }
                            }
                            .pill(prominent: true)
                        }
                    } else if !session.voiceRequests.isEmpty {
                        Text("New voices are made when the story isn't being read.").font(.caption).foregroundStyle(.secondary)
                        Button("Stop") { session.stopDesigningVoices() }.pill()
                    } else if session.speakers.contains(where: needsDesign) {
                        Button("Design all voices", systemImage: "wand.and.stars") { designAll() }
                            .pill(prominent: true)
                        Text("Made from what the story says of each character. They keep their voice until the new one is ready.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let problem = maker.problem { Text(problem).font(.caption).foregroundStyle(.theme(.alert)) }
                    VoiceDownloadBars()
                }
                .padding().frame(maxWidth: .infinity).background(.bar)
            }
            .navigationTitle("Voices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// This story's narrator. Settings > Narrator voice keeps the default every story starts with.
private struct StoryNarratorEditor: View {
    @ObservedObject var session: GameSession
    @Environment(\.windows) private var windows
    @State private var profile: VoiceProfile
    @State private var own: Bool

    init(session: GameSession) {
        self.session = session
        _profile = State(initialValue: session.narratorProfile)
        _own = State(initialValue: session.story.narratorVoice != nil)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Use my default narrator", isOn: Binding(get: { !own }, set: { useDefault in
                    own = !useDefault
                    if useDefault { session.setStoryNarrator(nil); profile = session.narratorProfile }
                    else { session.setStoryNarrator(profile) }
                }))
            } footer: {
                Text("The default narrator is the one in App settings > Narrator voice. A narrator picked here is only for this story.")
            }
            if own {
                Section { VoiceEditor(profile: $profile) }
            }
            Section {
                Button("Hear it", systemImage: "play.circle") {
                    if ThisPhone.holds(voice: profile) { return windows.explainHeld(.neuralVoices) }
                    session.previewVoice(profile, name: "Narrator")
                }
            }
        }
        .navigationTitle("Narrator")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: profile) { _, p in if own { session.setStoryNarrator(p) } }
    }
}

struct CharacterVoiceEditor: View {
    @ObservedObject var session: GameSession
    let speaker: GameSession.Speaker
    @Environment(\.windows) private var windows
    @ObservedObject private var maker = VoiceMakerDownload.shared
    @State private var profile: VoiceProfile

    init(session: GameSession, speaker: GameSession.Speaker) {
        self.session = session
        self.speaker = speaker
        _profile = State(initialValue: session.voices[speaker.key]
            ?? VoiceCatalog.cast(key: speaker.key, look: session.visualGuide.entry(speaker.key)?.look ?? "", description: speaker.description ?? "", engine: .kokoro, avoid: []))
    }

    var body: some View {
        Form {
            if let d = speaker.description, !d.isEmpty {
                Section("How the DM describes their voice") { Text(d) }
            }
            if let status = session.waitingVoice(speaker.key, ready: maker.isReady) {
                Section {
                    Text(status)
                    if session.voiceBeingMade == speaker.key {
                        ProgressView()
                    } else if session.canDesignVoice(speaker.key) {
                        Button("Make it now", systemImage: "wand.and.stars") {
                            let asked = session.voices, key = speaker.key
                            windows.withVoiceMaker { [weak session] in session?.designVoices([key], asked: asked) }
                        }
                    }
                    if let problem = maker.problem { Text(problem).font(.caption).foregroundStyle(.theme(.alert)) }
                    VoiceDownloadBars()
                } footer: {
                    Text("Their lines are shown but not read until the voice is there. It's made once and stays theirs.")
                }
            }
            Section { VoiceEditor(profile: $profile, forCharacter: true) }
            Section {
                Button("Hear it", systemImage: "play.circle") {
                    if ThisPhone.holds(voice: profile) { return windows.explainHeld(.neuralVoices) }
                    session.previewVoice(profile, name: speaker.name)
                }
                .disabled(profile.isWaiting || profile.voice.isEmpty)
                NavigationLink {
                    VoiceDesignerView(name: speaker.name, description: designText) { v in
                        profile = VoiceProfile(engine: .custom, voice: v.id.uuidString)
                    }
                } label: { Label("Design a voice for \(speaker.name)", systemImage: "waveform.badge.plus") }
                Menu {
                    ForEach(TTSEngine.speaking) { e in
                        Button(e.label) {
                            guard e == .custom else { return recast(e) }
                            // They may pick another voice, or close the story, while the designer downloads.
                            let key = speaker.key, had = session.voices[key]
                            windows.withVoiceMaker { [weak session] in
                                guard let session, !session.closed, session.voices[key] == had else { return }
                                session.recast(key, engine: e)
                                session.platform.makeVoices()
                            }
                        }
                    }
                } label: {
                    // A menu centres its label; only a setting inside it changes that.
                    Label("Pick a new voice automatically", systemImage: "wand.and.stars")
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
            } footer: {
                Text("Changes are saved for this story right away and used from the next line.")
            }
        }
        .navigationTitle(speaker.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: profile) { _, p in if p != session.voices[speaker.key] { session.setVoice(p, for: speaker.key) } }
        // Their voice was made while this is open: an old copy here would send them back to waiting.
        .onChange(of: session.voices[speaker.key]) { _, p in if let p, p != profile { profile = p } }
    }

    /// What the designer would be told, unless the story still hides who this is.
    private var designText: String {
        guard let said = speaker.description else { return "" }
        return session.designText(speaker.key) ?? said
    }

    private func recast(_ e: TTSEngine) {
        session.recast(speaker.key, engine: e)
        if let p = session.voices[speaker.key] { profile = p }
    }
}

extension CastVoicesView {
    private func needsDesign(_ sp: GameSession.Speaker) -> Bool {
        session.voices[sp.key]?.engine != .custom && session.canDesignVoice(sp.key)
    }

    private func designAll() {
        let keys = session.speakers.filter(needsDesign).map(\.key), asked = session.voices
        windows.withVoiceMaker { [weak session] in session?.designVoices(keys, asked: asked) }
    }
}

/// A progress bar for each voice model that is downloading right now. Shows nothing otherwise.
struct VoiceDownloadBars: View {
    @ObservedObject private var downloads = VoiceDownloads.shared

    var body: some View {
        ForEach(TTSEngine.allCases.filter { downloads.progress[$0] != nil }, id: \.self) { e in
            let p = downloads.progress[e] ?? 0
            VStack(alignment: .leading, spacing: 2) {
                ProgressView(value: p)
                Text("Downloading the \(e.displayName) voice: \(Int(p * 100))%")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Downloads each neural engine and checks it fits in the memory iOS gives the app.
struct VoiceEngineTestView: View {
    @EnvironmentObject var s: AppSettings
    @State private var results: [TTSEngine: TTSHost.TestResult] = [:]
    @State private var running: TTSEngine?
    @State private var player = NeuralAudioPlayer()
    @State private var freeNow = TTSHost.availableMemoryMB()
    @State private var disabled: Set<TTSEngine> = Set(TTSEngine.allCases.filter(TTSHost.isDisabled))
    @ObservedObject private var log = NarrationLog.shared

    var body: some View {
        Form {
            Section {
                LabeledContent("Memory the app can still use", value: "\(freeNow) MB")
                if let crash = TTSHost.lastCrashStep {
                    LabeledContent("Last unexpected close", value: crash)
                        .foregroundStyle(.theme(.alert))
                        .textSelection(.enabled)
                }
                Button("Free the voice models from memory") {
                    Task { await TTSHost.shared.unloadAll(); freeNow = TTSHost.availableMemoryMB() }
                }
            } footer: {
                Text("Kokoro needs about \(TTSHost.memoryNeededMB[.kokoro] ?? 0) MB and Qwen3-TTS about \(TTSHost.memoryNeededMB[.qwen3] ?? 0) MB. Models download once from Hugging Face (Kokoro about 350 MB, Qwen3-TTS about 2 GB), so use Wi-Fi. Qwen3 fits best on its own: use it for both narrator and characters, or Kokoro for both.")
            }
            ForEach([TTSEngine.kokoro, .qwen3]) { e in
                Section(e == .kokoro ? "Kokoro" : "Qwen3-TTS") {
                    if disabled.contains(e) {
                        Text("Switched off after the app ran out of memory loading it.").foregroundStyle(.theme(.alert))
                        Button("Turn it back on") { TTSHost.reenable(e); disabled.remove(e) }
                    } else {
                        Button(running == e ? "Testing..." : "Download and test") { run(e) }
                            .disabled(running != nil)
                    }
                    if running == e { VoiceDownloadBars() }
                    if let r = results[e] {
                        LabeledContent("Free memory before", value: "\(r.freeBeforeMB) MB")
                        LabeledContent("Free memory after", value: "\(r.freeAfterMB) MB")
                        LabeledContent("Load time", value: String(format: "%.1f s", r.loadSeconds))
                        if r.audio != nil {
                            LabeledContent("Time to voice the line", value: String(format: "%.1f s", r.speakSeconds))
                            Text(verdict(r)).font(.callout)
                        }
                        if let err = r.error { Text(err).font(.caption).foregroundStyle(.theme(.alert)) }
                    }
                }
            }
            Section {
                if let wait = log.lastWait {
                    LabeledContent("Wait before the last turn started playing", value: String(format: "%.1f s", wait))
                }
                if log.entries.isEmpty {
                    Text("Nothing read yet since the app opened.").foregroundStyle(.secondary)
                }
                ForEach(log.entries.reversed()) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(e.voice) · \(e.characters) characters").font(.callout)
                        Text(String(format: "Made in %.1f s · plays %.1f s", e.synthSeconds, e.audioSeconds)
                             + (e.retries > 0 ? " · \(e.retries) retr\(e.retries == 1 ? "y" : "ies")" : "")
                             + (e.outcome == "ok" ? "" : " · \(e.outcome)"))
                            .font(.caption).foregroundStyle(e.outcome.contains("odd") ? .theme(.alert) : .theme(.quietText))
                    }
                }
                if !log.entries.isEmpty { Button("Clear") { log.clear() } }
            } header: { Text("Recent narration") } footer: {
                Text("How long each line took to voice in the last few turns, kept only until the app closes. A line made slower than it plays is what makes the wait before a turn longer.")
            }
        }
        .navigationTitle("Test voice engines")
    }

    private func run(_ e: TTSEngine) {
        guard let repo = s.ttsRepos[e] else { return }
        running = e
        let profile = VoiceProfile(engine: e, voice: VoiceCatalog.defaultVoice(for: e),
                                   style: e == .qwen3 ? "warm, calm storyteller" : "")
        Task {
            let r = await TTSHost.shared.test(profile, repo: repo,
                                              line: "The hull groans as the ship turns into the wind. What do you do?")
            results[e] = r
            running = nil
            freeNow = TTSHost.availableMemoryMB()
            if let audio = r.audio { await player.play(audio, speed: 1, pitch: 1); player.idle() }
        }
    }

    private func verdict(_ r: TTSHost.TestResult) -> String {
        guard let a = r.audio else { return "" }
        let seconds = Double(a.samples.count) / Double(a.sampleRate)
        let fast = r.speakSeconds < seconds
        return fast
            ? "Works, and faster than real time (\(String(format: "%.1f", seconds)) s of speech). Good for narration."
            : "Works, but slower than real time (\(String(format: "%.1f", seconds)) s of speech), so there may be pauses between lines."
    }
}

/// The voice models on this phone, with their sizes, and a way to delete them to free space.
struct DownloadedModelsSection: View {
    @State private var items: [ModelStorage.Item] = []
    @State private var clips: (anchors: Int64, mine: Int64) = (0, 0)
    @State private var problem: String?
    @State private var loaded = false
    @Environment(\.windows) private var windows

    var body: some View {
        Section {
            if !loaded {
                ProgressView()
            } else if items.isEmpty {
                Text("No voice models are downloaded.").foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.repo.components(separatedBy: "/").last ?? item.repo)
                        Text(ModelStorage.label(item.bytes)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Delete", role: .destructive) { askDelete(item) }.buttonStyle(.borderless).oneLine()
                }
            }
            if loaded && !items.isEmpty {
                LabeledContent("Total", value: ModelStorage.label(items.reduce(0) { $0 + $1.bytes }))
            }
            if clips.anchors > 0 { LabeledContent("Steady Qwen3 voices", value: ModelStorage.label(clips.anchors)) }
            if clips.mine > 0 { LabeledContent("Voice library clips", value: ModelStorage.label(clips.mine)) }
            if let problem { Text(problem).font(.caption).foregroundStyle(.theme(.alert)) }
        } header: {
            Text("Downloaded models")
        } footer: {
            Text("Delete a model to free space. It downloads again (on Wi-Fi, ideally) the next time a voice needs it. Steady voices and your Voice library are small and kept; delete library voices from Settings > Narrator voice > Voice library. Pictures don't use downloaded models on this phone.")
        }
        .task { await refresh() }
    }

    private func askDelete(_ item: ModelStorage.Item) {
        windows.ask(Question(title: "Delete \(item.repo.components(separatedBy: "/").last ?? "this model")?",
                             message: "Lines in voices that use it wait for it to download again the next time they're read.",
                             choices: [.init(title: "Delete \(ModelStorage.label(item.bytes))", role: .destructive) { delete(item) },
                                       .cancel()]))
    }

    private func refresh() async {
        let found = await Task.detached { (ModelStorage.items(), ModelStorage.voiceClips()) }.value
        items = found.0
        clips = found.1
        loaded = true
    }

    private func delete(_ item: ModelStorage.Item) {
        Task {
            await TTSHost.shared.unloadAll()           // nothing may be reading the files while they go
            do { try ModelStorage.delete(item); problem = nil }
            catch { problem = "Couldn't delete it: \(error.localizedDescription)" }
            await refresh()
        }
    }
}
