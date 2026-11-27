import SwiftUI

/// Engine, voice, speed, pitch and (for Qwen3) style for one speaker.
struct VoiceEditor: View {
    @Binding var profile: VoiceProfile

    var body: some View {
        Picker("Engine", selection: $profile.engine) {
            ForEach(TTSEngine.allCases) { Text($0.label).tag($0) }
        }
        .onChange(of: profile.engine) { _, engine in
            if !VoiceCatalog.options(for: engine).contains(where: { $0.id == profile.voice }) {
                profile.voice = VoiceCatalog.defaultVoice(for: engine)
            }
        }
        Picker("Voice", selection: $profile.voice) {
            ForEach(VoiceCatalog.options(for: profile.engine), id: \.id) { Text($0.label).tag($0.id) }
        }
        .pickerStyle(.navigationLink)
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
        }
        if TTSHost.isDisabled(profile.engine) {
            Text("This engine is switched off because the app ran out of memory loading it. Apple voices read instead. Turn it back on in Settings > Test voice engines.")
                .font(.caption).foregroundStyle(.orange)
        }
    }

    private var pitchLabel: String {
        abs(profile.pitch - 1) < 0.01 ? "natural" : profile.pitch < 1 ? "lower (\(Int(profile.pitch * 100))%)" : "higher (\(Int(profile.pitch * 100))%)"
    }
}

/// Every speaking character in the story and their voice. Opened from the play screen's menu.
struct CastVoicesView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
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
                            Text(session.voices[sp.key]?.summary ?? "No voice yet")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Character voices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct CharacterVoiceEditor: View {
    @ObservedObject var session: GameSession
    let speaker: GameSession.Speaker
    @State private var profile: VoiceProfile

    init(session: GameSession, speaker: GameSession.Speaker) {
        self.session = session
        self.speaker = speaker
        _profile = State(initialValue: session.voices[speaker.key]
            ?? VoiceCatalog.cast(key: speaker.key, description: speaker.description ?? "", engine: .kokoro, avoid: []))
    }

    var body: some View {
        Form {
            if let d = speaker.description, !d.isEmpty {
                Section("How the DM describes their voice") { Text(d) }
            }
            Section { VoiceEditor(profile: $profile) }
            Section {
                Button("Hear it", systemImage: "play.circle") { session.previewVoice(profile, name: speaker.name) }
                Menu("Pick a new voice automatically", systemImage: "wand.and.stars") {
                    ForEach(TTSEngine.allCases) { e in
                        Button(e.label) {
                            session.recast(speaker.key, engine: e)
                            if let p = session.voices[speaker.key] { profile = p }
                        }
                    }
                }
            } footer: {
                Text("Changes are saved for this story right away and used from the next line.")
            }
        }
        .navigationTitle(speaker.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: profile) { _, p in session.setVoice(p, for: speaker.key) }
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
                Text("Downloading the \(e == .qwen3 ? "Qwen3-TTS" : "Kokoro") voice: \(Int(p * 100))%")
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

    var body: some View {
        Form {
            Section {
                LabeledContent("Memory the app can still use", value: "\(freeNow) MB")
                if let crash = TTSHost.lastCrashStep {
                    LabeledContent("Last unexpected close", value: crash)
                        .foregroundStyle(.orange)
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
                        Text("Switched off after the app ran out of memory loading it.").foregroundStyle(.orange)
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
                        if let err = r.error { Text(err).font(.caption).foregroundStyle(.red) }
                    }
                }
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
