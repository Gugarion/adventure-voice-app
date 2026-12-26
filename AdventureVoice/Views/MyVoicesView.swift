import SwiftUI
import UniformTypeIdentifiers

/// Voices made on this phone: designed from a description, or cloned from a recording.
/// Any of them can be picked for the narrator or a character.
struct MyVoicesView: View {
    @Environment(\.windows) private var windows
    @State private var voices = CustomVoices.all()
    @State private var renaming: CustomVoice?
    @State private var newName = ""
    @State private var pendingDelete: CustomVoice?
    @State private var player = NeuralAudioPlayer()
    @StateObject private var narrator = Narrator()
    @State private var note: String?
    @State private var rerolling: CustomVoice?

    var body: some View {
        Form {
            Section {
                NavigationLink { VoiceDesignerView(name: "", description: "") { _ in refresh() } } label: {
                    Label("Design a voice from a description", systemImage: "wand.and.stars")
                }
                NavigationLink { VoiceCloneView { refresh() } } label: {
                    Label("Clone a voice from a recording", systemImage: "mic.badge.plus")
                }
            } footer: {
                Text("Voices stay on this phone and go into your story backups. Clone only your own voice, or the voice of someone who has agreed to it. A recorded voice goes to players' phones only if you turn that on for it; they delete it when they leave.")
            }

            if !voices.isEmpty {
                Section("Saved voices") {
                    ForEach(voices) { v in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(v.name).font(.headline)
                                Spacer()
                                Text(v.madeFor != nil ? "Made for a story" : v.kind == .designed ? "Designed" : "Recorded").font(.caption).foregroundStyle(.secondary)
                                RowActionsButton(name: v.name, actions: actions(v))
                            }
                            if !v.description.isEmpty {
                                Text(v.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            if v.kind == .recorded {
                                Toggle("Players at my table can hear it", isOn: Binding(get: { v.shareWithTable == true }, set: { on in
                                    var changed = v
                                    changed.shareWithTable = on
                                    try? CustomVoices.save(changed)
                                    refresh()
                                }))
                                .font(.callout)
                            }
                            ButtonRow(spacing: 16) {
                                Button("Sample", systemImage: "play.circle") { playSample(v) }
                                Button("Read a line", systemImage: "text.bubble") {
                                    let profile = VoiceProfile(engine: .custom, voice: v.id.uuidString)
                                    if ThisPhone.holds(voice: profile) { return windows.explainHeld(.neuralVoices) }
                                    narrator.repos = AppSettings.savedRepos
                                    narrator.onNotice = { note = $0 }
                                    narrator.preview("The storm is closing in. Stay close to me and keep your head down.",
                                                     profile: profile)
                                }
                            }
                            .buttonStyle(.borderless).font(.callout).oneLine()
                        }
                        .rowActions(v.name, actions(v), button: false)
                    }
                    if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
            }

            let off = [TTSEngine.custom, .design].filter(TTSHost.isDisabled)
            if !off.isEmpty {
                Section {
                    ForEach(off) { e in
                        Button("Turn \(e.displayName) back on") { TTSHost.reenable(e); refresh() }
                    }
                } footer: { Text("Switched off after the app closed twice while loading it.") }
            }
        }
        .navigationTitle("Voice library")
        .navigationDestination(item: $rerolling) { v in VoiceDesignerView(existing: v) { _ in refresh() } }
        .onAppear(perform: refresh)
        .onDisappear { narrator.stop(); player.stop() }
        .alert("Rename voice", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") {
                if var v = renaming, !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    v.name = newName.trimmingCharacters(in: .whitespaces)
                    try? CustomVoices.save(v)
                }
                renaming = nil
                refresh()
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete \u{201C}\(pendingDelete?.name ?? "")\u{201D}?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete voice", role: .destructive) {
                if let v = pendingDelete { CustomVoices.delete(v.id) }
                pendingDelete = nil
                refresh()
            }
        } message: {
            Text("Lines of characters using it are shown but not read until you give them another voice.")
        }
    }

    private func refresh() { voices = CustomVoices.all() }

    /// A saved voice: Rename, Re-roll (designed voices) and Delete, which asks on the screen's root (pendingDelete).
    private func actions(_ v: CustomVoice) -> [RowAction] {
        var out = [RowAction(title: "Rename", systemImage: "pencil") { newName = v.name; renaming = v }]
        if v.kind == .designed { out.append(RowAction(title: "Re-roll", systemImage: "dice") { rerolling = v }) }
        if v.madeFor != nil {          // otherwise it goes with the last story that uses it
            out.append(RowAction(title: "Keep in my voices", systemImage: "tray.and.arrow.down") {
                try? CustomVoices.save(v.untied)
                refresh()
            })
        }
        out.append(.removeAsked("Delete") { pendingDelete = v })
        return out
    }

    private func playSample(_ v: CustomVoice) {
        guard let audio = CustomVoices.load(v.id) else { return }
        player.stop()
        Task { await player.play(audio, speed: 1, pitch: 1); player.idle() }
    }
}

/// Makes a voice from a description with the Qwen3 VoiceDesign model: hear a sample, re-roll, keep.
struct VoiceDesignerView: View {
    var existing: CustomVoice?
    var onKeep: (CustomVoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.windows) private var windows
    @ObservedObject private var maker = VoiceMakerDownload.shared
    @State private var name: String
    @State private var description: String
    @State private var line = "Here is how I sound. The road ahead is long, so stay close and keep your wits about you."
    @State private var audio: TTSHost.Audio?
    @State private var working = false
    @State private var error: String?
    @State private var player = NeuralAudioPlayer()

    init(name: String, description: String, onKeep: @escaping (CustomVoice) -> Void) {
        _name = State(initialValue: name)
        _description = State(initialValue: description)
        self.onKeep = onKeep
    }

    init(existing: CustomVoice, onKeep: @escaping (CustomVoice) -> Void) {
        self.existing = existing
        _name = State(initialValue: existing.name)
        _description = State(initialValue: existing.description)
        _line = State(initialValue: existing.transcript)
        self.onKeep = onKeep
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                TextField("Describe the voice: gender, age, accent, texture, mood", text: $description, axis: .vertical)
                    .lineLimit(2...5)
            } footer: {
                Text("For example: \u{201C}A woman in her 60s with a warm, husky Irish voice, slow and amused.\u{201D}")
            }
            Section("Sample line") {
                TextField("What the sample says", text: $line, axis: .vertical).lineLimit(2...4)
            }
            Section {
                Button(working ? "Designing..." : audio == nil ? "Make a sample" : "Re-roll",
                       systemImage: audio == nil ? "wand.and.stars" : "dice") { windows.withVoiceMaker { make() } }
                    .disabled(working || description.trimmingCharacters(in: .whitespaces).isEmpty || line.isEmpty)
                if working { ProgressView() }
                VoiceDownloadBars()
                if audio != nil {
                    Button("Play again", systemImage: "play.circle") { play() }
                    Button("Keep this voice", systemImage: "checkmark.circle.fill") { keep() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let error = error ?? maker.problem { Text(error).font(.caption).foregroundStyle(.theme(.alert)) }
            } footer: {
                Text("The designer is a large model (about 2.3 GB, downloaded once). Other voices are closed while it works, and it's freed when you leave this screen.")
            }
        }
        .navigationTitle(existing == nil ? "Design a voice" : "Re-roll \(existing!.name)")
        .onDisappear {
            player.stop()
            let repo = AppSettings.savedRepos[.design] ?? AppSettings.defaultDesignRepo
            Task { await TTSHost.shared.finishDesigning(repo: repo) }
        }
    }

    private func make() {
        working = true
        error = nil
        let desc = description, text = line
        let repo = AppSettings.savedRepos[.design] ?? AppSettings.defaultDesignRepo
        Task {
            do {
                audio = try await TTSHost.shared.design(description: desc, line: text, repo: repo)
                working = false
                play()
            } catch {
                self.error = error.localizedDescription
                working = false
            }
        }
    }

    private func play() {
        guard let audio else { return }
        player.stop()
        Task { await player.play(audio, speed: 1, pitch: 1); player.idle() }
    }

    private func keep() {
        guard let audio else { return }
        var v = existing ?? CustomVoice(name: name, kind: .designed, transcript: line)
        v.name = name.trimmingCharacters(in: .whitespaces)
        v.description = description
        v.transcript = line
        v.female = VoiceCasting.sex(voice: description, look: "").map { $0 == .female }
        do {
            try CustomVoices.save(v, samples: audio.samples, sampleRate: audio.sampleRate)
            onKeep(v)
            dismiss()
        } catch {
            self.error = "Couldn't save the voice: \(error.localizedDescription)"
        }
    }
}

/// Clones a voice from a short recording, with the speaker's consent.
struct VoiceCloneView: View {
    var onSaved: () -> Void

    static let script = "The lantern swung in the wind as we reached the old bridge. I counted the planks, took a breath, and stepped forward. Whatever waits on the other side, we face it together."

    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = VoiceRecorder()
    @State private var name = ""
    @State private var transcript = VoiceCloneView.script
    @State private var clip: TTSHost.Audio?
    @State private var source: TTSHost.Audio?        // an imported file longer than a clip: pick 15 seconds of it
    @State private var start: Double = 0
    @State private var writing = false               // transcribing the clip
    @State private var consent = false
    @State private var gender = 0          // 0 not set, 1 female, 2 male
    @State private var importing = false
    @State private var error: String?
    @State private var player = NeuralAudioPlayer()

    private var clipSeconds: Double { clip.map { Double($0.samples.count) / Double($0.sampleRate) } ?? 0 }

    var body: some View {
        Form {
            Section {
                TextField("Name (for example, My voice)", text: $name)
            }
            Section {
                Text(Self.script).font(.callout)
                if recorder.isRecording {
                    Button("Stop (\(Int(recorder.seconds)) s)", systemImage: "stop.circle.fill") { recorder.stop() }
                        .foregroundStyle(.theme(.alert))
                } else {
                    Button(clip == nil ? "Record" : "Record again", systemImage: "record.circle") { record() }
                }
                Button("Use an audio file instead", systemImage: "doc.badge.plus") { importing = true }
            } header: { Text("Read this aloud") } footer: {
                Text("Speak naturally in a quiet room for 5 to 15 seconds. Recording stops by itself at 15 seconds. Or pick a recording from Files (a voice memo, an audio clip): the app writes down what it says for you.")
            }
            if let source, sourceSeconds > 15 {
                Section {
                    VStack(alignment: .leading) {
                        Text("Use 15 seconds from \(Self.time(start)) to \(Self.time(min(start + 15, sourceSeconds)))")
                        Slider(value: $start, in: 0...max(0, sourceSeconds - 15), step: 0.5) { editing in
                            if !editing { cut(source) }
                        }
                    }
                } header: { Text("Which part") } footer: {
                    Text("Pick a stretch with only this one voice speaking clearly, without music or noise.")
                }
            }
            if clip != nil {
                Section {
                    LabeledContent("Clip", value: String(format: "%.1f s", clipSeconds))
                    Button("Play the clip", systemImage: "play.circle") { play() }
                    TextField("Exactly what the clip says", text: $transcript, axis: .vertical).lineLimit(2...6)
                    if writing {
                        HStack { ProgressView().controlSize(.small); Text("Writing down what it says...").font(.caption) }
                    } else {
                        Button("Write down what it says for me", systemImage: "text.badge.plus") { writeTranscript() }
                    }
                    Picker("Voice type", selection: $gender) {
                        Text("Not set").tag(0); Text("Female").tag(1); Text("Male").tag(2)
                    }
                } footer: {
                    Text("The words must match the clip closely, or the clone sounds off. Check what was written down and fix any mistakes.")
                }
            }
            Section {
                Toggle("This is my voice, or the person whose voice this is has agreed to have it cloned", isOn: $consent)
                Button("Save voice", systemImage: "checkmark.circle.fill") { save() }
                    .disabled(!canSave)
                if let error { Text(error).font(.caption).foregroundStyle(.theme(.alert)) }
            } footer: {
                Text("Only clone your own voice or someone who said yes. The voice stays on this phone and in your backups.")
            }
        }
        .navigationTitle("Clone a voice")
        .onChange(of: recorder.lastURL) { _, url in if let url { useFile(url, typed: false) } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            useFile(url, typed: true)
        }
        .onDisappear { recorder.stop(); player.stop() }
    }

    private var canSave: Bool {
        consent && clipSeconds >= 3 && !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func record() {
        error = nil
        Task {
            do { try await recorder.start() } catch { self.error = error.localizedDescription }
        }
    }

    private var sourceSeconds: Double { source.map { Double($0.samples.count) / Double($0.sampleRate) } ?? 0 }

    private static func time(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    private func useFile(_ url: URL, typed: Bool) {
        do {
            if typed {
                // A file from Files can be long: keep up to five minutes and use 15 seconds of it.
                let all = try CustomVoices.readMono(url, maxSeconds: 300)
                source = all
                start = 0
                cut(all)
            } else {
                source = nil
                clip = try CustomVoices.readMono(url, maxSeconds: 15)
                if clipSeconds < 3 { error = "That clip is under 3 seconds. Record a little more." } else { error = nil }
            }
        } catch {
            self.error = "Couldn't read that audio: \(error.localizedDescription)"
        }
    }

    /// Takes the chosen 15 seconds of an imported file, and writes down what they say.
    private func cut(_ all: TTSHost.Audio) {
        clip = CustomVoices.window(of: all, from: start, seconds: 15)
        transcript = ""
        if clipSeconds < 3 { error = "That clip is under 3 seconds. Pick a longer recording." } else { error = nil; writeTranscript() }
    }

    private func writeTranscript() {
        guard let clip, !writing else { return }
        writing = true
        Task {
            if let text = await CustomVoices.transcribe(clip) { transcript = text }
            else if transcript.isEmpty { error = "Couldn't make out the words. Type exactly what the clip says." }
            writing = false
        }
    }

    private func play() {
        guard let clip else { return }
        player.stop()
        Task { await player.play(clip, speed: 1, pitch: 1); player.idle() }
    }

    private func save() {
        guard let clip, canSave else { return }
        let v = CustomVoice(name: name.trimmingCharacters(in: .whitespaces), kind: .recorded,
                            transcript: transcript.trimmingCharacters(in: .whitespacesAndNewlines),
                            female: gender == 0 ? nil : gender == 1, consent: true)
        do {
            try CustomVoices.save(v, samples: clip.samples, sampleRate: clip.sampleRate)
            onSaved()
            dismiss()
        } catch {
            self.error = "Couldn't save the voice: \(error.localizedDescription)"
        }
    }
}
