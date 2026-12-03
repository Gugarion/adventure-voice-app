import SwiftUI

/// The first screen on a new install: start your own story, or join a friend's game.
struct WelcomeView: View {
    enum Choice { case ownStory, join }
    @EnvironmentObject var s: AppSettings
    var done: (Choice?) -> Void
    @State private var step: Choice?

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .ownStory: OwnStorySetup(done: { done(.ownStory) })
                case .join: JoinSetup(done: { done(.join) })
                case nil: choices
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Skip") { done(nil) } }
            }
        }
    }

    private var choices: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "theatermasks.fill").font(.system(size: 56)).foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Adventure Together").font(.largeTitle.bold())
            Text("Stories told aloud by an AI Dungeon Master. Speak or tap your choices.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Spacer()
            Button { step = .ownStory } label: {
                Label("Start my own story", systemImage: "sparkles").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            Button { step = .join } label: {
                Label("Join a friend's game", systemImage: "person.3").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)
            Text("Joining a friend needs no API key: their phone runs the story.")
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
    @State private var checking = false
    @State private var voice = 0            // 0: Apple now, 1: download Kokoro on Wi-Fi
    @State private var pictures = ImageBackendKind.off

    var body: some View {
        Form {
            Section {
                SecureField("Anthropic API key (sk-ant-...)", text: $s.apiKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    checking = true
                    let key = s.apiKey
                    Task { keyCheck = await ClaudeClient.checkKey(key); checking = false }
                } label: {
                    HStack { Text("Test the key"); if checking { Spacer(); ProgressView() } }
                }
                .disabled(s.apiKey.isEmpty || checking)
                if let keyCheck { Text(keyCheck).font(.caption).foregroundStyle(.secondary) }
            } header: { Text("1. Your API key") } footer: {
                Text("Create one at console.anthropic.com. It stays in your iPhone's Keychain and is only sent to Anthropic. Testing it costs nothing.")
            }
            Section {
                Picker("Narrator", selection: $voice) {
                    Text("Apple voice, ready now").tag(0)
                    Text("Kokoro, more natural (350 MB download)").tag(1)
                }
                .pickerStyle(.inline)
            } header: { Text("2. The storyteller's voice") } footer: {
                Text("Kokoro runs on your iPhone. It downloads the first time it's needed, so use Wi-Fi. Until it has downloaded, the story is shown but not read. Change it any time in Settings > Narrator voice.")
            }
            Section {
                Toggle("Hands-free", isOn: $s.handsFree)
            } header: { Text("3. Play without touching the phone") } footer: {
                Text("After each turn is read, a tone plays and the mic opens: say A, B or C, or anything you like. Say \"repeat\" to hear it again.")
            }
            Section {
                Picker("Pictures", selection: $pictures) {
                    Text("Off").tag(ImageBackendKind.off)
                    Text("On iPhone").tag(ImageBackendKind.phone)
                    Text("Free web").tag(ImageBackendKind.web)
                    Text("My PC").tag(ImageBackendKind.comfyUI)
                }
                .pickerStyle(.inline)
            } header: { Text("4. Pictures of scenes") } footer: {
                Text("On iPhone paints on this phone with a free model, which starts downloading once you start (\(PictureModel.downloadLabel), best on Wi-Fi). The free generator gets only the scene's description, never names or story text. My PC needs ComfyUI set up; add its address in Settings > Pictures > Pictures on my PC.")
            }
            Section {
                Button("Start a story") { apply(); done() }
                    .disabled(s.apiKey.isEmpty)
            } footer: {
                Text("A quick-start story begins right away; the DM asks a few questions as you go.")
            }
        }
        .navigationTitle("Your own story")
        .navigationBarTitleDisplayMode(.inline)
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
