import SwiftUI

/// The first screen on a new install: start your own story, or join a friend's game.
struct WelcomeView: View {
    enum Choice { case ownStory, join, tutorial }
    @EnvironmentObject var s: AppSettings
    var done: (Choice?) -> Void
    @State private var step: Choice?

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .ownStory: OwnStorySetup(done: { done(.ownStory) })
                case .join: JoinSetup(done: { done(.join) })
                case .tutorial, nil: choices      // the tutorial opens from Home, not in here
                }
            }
            .toolbar {
                // The first screen can be skipped; the setup forms go back to it instead.
                ToolbarItem(placement: .cancellationAction) {
                    if step == nil {
                        Button("Look around first") { done(nil) }
                    } else {
                        Button("Back", systemImage: "chevron.left") { step = nil }
                    }
                }
            }
        }
    }

    /// The choices fill the screen; at the largest text sizes they scroll instead of being squeezed.
    private var choices: some View {
        ViewThatFits(in: .vertical) {
            choiceStack
            ScrollView { choiceStack }
        }
    }

    private var choiceStack: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "theatermasks.fill").font(.system(size: 56)).foregroundStyle(.theme(.accent))
                .accessibilityHidden(true)
            Text("Adventure Together").font(.largeTitle.bold())
            Text("Stories told aloud by an AI Dungeon Master. Speak or tap your choices.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Spacer()
            Button { step = .ownStory } label: {
                Label("Start my own story", systemImage: "sparkles").frame(maxWidth: .infinity)
            }
            .pill(prominent: true).controlSize(.large)
            Button { step = .join } label: {
                Label("Join a friend's game", systemImage: "person.3").frame(maxWidth: .infinity)
            }
            .pill().controlSize(.large)
            Text("Joining a friend needs no API key: their phone runs the story.")
                .font(.caption).foregroundStyle(.secondary)
            Button { done(.tutorial) } label: {
                Label("Try the tutorial first", systemImage: "graduationcap").frame(maxWidth: .infinity)
            }
            .pill().controlSize(.large)
            Text("A short made-up story that shows how to play. No API key needed.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
    }
}

/// Key, voice, hands-free and pictures, each with a sensible choice already made.
private struct OwnStorySetup: View {
    @EnvironmentObject var s: AppSettings
    var done: () -> Void
    @State private var keyCheck: String?
    @State private var keyOK = false
    @State private var checking = false
    @State private var voice = 0            // 0: Apple now, 1: download Kokoro on Wi-Fi
    @State private var pictures = ImageBackendKind.off
    @State private var micNote: String?
    @FocusState private var keyFocused: Bool

    var body: some View {
        Form {
            Section {
                HStack {
                    SecureField("Anthropic API key (sk-ant-...)", text: $s.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($keyFocused)
                    Button("Paste") {
                        if let text = UIPasteboard.general.string { s.apiKey = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                        testKey()
                    }
                    .pill()
                }
                if checking {
                    HStack { ProgressView(); Text("Checking the key...").foregroundStyle(.secondary) }
                } else if let keyCheck {
                    Label(keyCheck, systemImage: keyOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(keyOK ? .theme(.success) : .theme(.alert))
                }
            } header: { Text("1. Your API key") } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Link("Get a key at platform.claude.com", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                    Text("Anthropic bills you for what the story uses. The key stays in your iPhone's Keychain and is only sent to Anthropic; checking it costs nothing.")
                }
            }
            .onChange(of: keyFocused) { _, focused in if !focused { testKey() } }
            .onChange(of: s.apiKey) { _, _ in keyOK = false; keyCheck = nil }
            Section {
                Picker("Narrator", selection: $voice) {
                    Text("Apple voice, ready now").tag(0)
                    Text("Kokoro, more natural (350 MB download)").tag(1)
                }
                .pickerStyle(.inline)
            } header: { Text("2. The narrator's voice") } footer: {
                Text("Kokoro runs on your iPhone and downloads once, so use Wi-Fi. Until a voice has downloaded, its lines are shown but not read.")
            }
            Section {
                Toggle("Hands-free", isOn: $s.handsFree)
                    .onChange(of: s.handsFree) { _, on in if on { askForMic() } }
                if let micNote { Text(micNote).font(.caption).foregroundStyle(.theme(.alert)) }
            } header: { Text("3. Play without touching the phone") } footer: {
                Text("After each turn is read, a tone plays and the mic opens: say A, B or C, or anything you like. Say \"repeat\" to hear it again. Your iPhone asks once for the microphone and speech recognition.")
            }
            Section {
                Picker("Pictures", selection: $pictures) {
                    Text("Off").tag(ImageBackendKind.off)
                    Text("On this iPhone (\(PictureModel.downloadLabel) download)").tag(ImageBackendKind.phone)
                }
                .pickerStyle(.inline)
            } header: { Text("4. Pictures of scenes") } footer: {
                Text("On this iPhone paints with a free model, with no internet needed once it's downloaded (best on Wi-Fi). More choices in Settings > Pictures.")
            }
            Section {
                Button("Start a story") { apply(); done() }
                    .disabled(!keyOK)
            } footer: {
                Text(keyOK ? "A quick-start story begins right away; the DM asks a few questions as you go."
                           : "Start a story once the key has been checked.")
            }
        }
        .navigationTitle("Your own story")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !s.apiKey.isEmpty { testKey() } }
    }

    /// Checks the key when it's pasted or the field is left, so a typo shows here rather than mid-story.
    private func testKey() {
        let key = s.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !checking else { return }
        checking = true
        Task {
            let result = await ClaudeClient.checkKey(key)
            keyCheck = result
            keyOK = result == ClaudeClient.keyWorks
            checking = false
        }
    }

    /// Asks for the microphone and speech recognition now, while the reason is on screen.
    private func askForMic() {
        Task {
            let ok = await Listener.requestPermissions()
            micNote = ok ? nil : "The microphone or speech recognition is off for this app. Turn them on in iPhone Settings > Adventure Together to talk to the story."
        }
    }

    private func apply() {
        s.narratorProfile = voice == 1
            ? VoiceProfile(engine: .kokoro, voice: VoiceCatalog.defaultVoice(for: .kokoro))
            : VoiceProfile(engine: .apple, voice: s.voiceID)
        s.characterEngine = voice == 1 ? .kokoro : .apple
        s.imageBackend = pictures.rawValue
        if pictures == .phone { PictureModel.shared.download() }
    }
}

/// A name once, then the game finder.
private struct JoinSetup: View {
    var done: () -> Void
    @State private var name = TableGuest.savedName

    var body: some View {
        Form {
            Section {
                TextField("Your name", text: $name)
            } footer: {
                Text("Friends at the table see this name. Next, find the game: nearby phones show up by themselves, or open the iCloud invite link your host sent you.")
            }
            Section {
                Button("Find a game") {
                    TableGuest.savedName = name.trimmingCharacters(in: .whitespaces)
                    done()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle("Join a friend")
        .navigationBarTitleDisplayMode(.inline)
    }
}
