import SwiftUI

/// The two models a character's own voice needs: the designer that makes it, and the one that speaks in it.
/// They're big, so they're only downloaded after the player said yes.
@MainActor
final class VoiceMakerDownload: ObservableObject {
    static let shared = VoiceMakerDownload()
    private static let askedKey = "voiceMaker.asked"
    private static let gigabytes: [TTSEngine: Double] = [.design: 2.3, .custom: 2.0]

    @Published private(set) var isReady = VoiceMakerDownload.missing.isEmpty
    @Published private(set) var problem: String?
    private var task: Task<Void, Never>?
    private var whenReady: [() -> Void] = []

    /// What isn't on this iPhone yet.
    static var missing: [TTSEngine] {
        let repos = AppSettings.savedRepos
        return [.design, .custom].filter { e in repos[e].map { !TTSHost.wasDownloaded($0) } ?? true }
    }

    static var sizeLabel: String { String(format: "%.1f GB", missing.compactMap { gigabytes[$0] }.reduce(0, +)) }

    /// Whether to bring it up when a story opens. Only ever once.
    static var mayAskOnce: Bool { !missing.isEmpty && shared.task == nil && !UserDefaults.standard.bool(forKey: askedKey) }
    static func asked() { UserDefaults.standard.set(true, forKey: askedKey) }

    var isDownloading: Bool { task != nil }

    func refresh() {
        let ready = Self.missing.isEmpty
        if ready != isReady { isReady = ready }
    }

    /// Downloads what's missing, then does `then`. The story carries on meanwhile.
    func download(then: @escaping () -> Void) {
        whenReady.append(then)
        guard task == nil else { return }
        problem = nil
        task = Task {
            do {
                for e in Self.missing {
                    guard let repo = AppSettings.savedRepos[e] else { continue }
                    try await TTSHost.fetch(e, repo: repo)
                }
            } catch {
                problem = "The download stopped: \(error.localizedDescription) Try again to carry on."
            }
            task = nil
            refresh()
            let waiting = whenReady
            whenReady = []
            if isReady { waiting.forEach { $0() } }
        }
    }
}

extension Windows {
    /// Does `action` when the voice designer is on this iPhone; otherwise asks to download it first.
    @MainActor func withVoiceMaker(_ action: @escaping () -> Void) {
        let maker = VoiceMakerDownload.shared
        maker.refresh()
        guard !maker.isReady else { return action() }
        guard !maker.isDownloading else { return maker.download(then: action) }     // they said yes already
        VoiceMakerDownload.asked()
        let mobile = DataSaver.mayDownloadBig ? "" : " This iPhone isn't on Wi-Fi, so it may use a lot of your data plan."
        ask(Question(title: "Download the voice designer (\(VoiceMakerDownload.sizeLabel))?",
                     message: "With Voice library, each new character gets a voice of their own, made on this iPhone from what the story says of them. It's free and downloaded once. Until then new characters are silent." + mobile,
                     choices: [.init(title: "Download now") { maker.download(then: action) },
                               .cancel("Not now")]))
    }
}

/// Settings: whether the designer is here, and the button to download it.
struct VoiceMakerStatus: View {
    @Environment(\.windows) private var windows
    @ObservedObject private var maker = VoiceMakerDownload.shared
    @ObservedObject private var downloads = VoiceDownloads.shared

    var body: some View {
        Group {
            if maker.isReady {
                Text("Each new character gets a voice of their own, made between turns.").font(.caption).foregroundStyle(.secondary)
            } else if downloads.progress.isEmpty {
                Text("New characters are silent until the voice designer is on this iPhone.").font(.caption).foregroundStyle(.secondary)
                Button("Download the voice designer (\(VoiceMakerDownload.sizeLabel))", systemImage: "arrow.down.circle") { windows.withVoiceMaker {} }
            }
            if let problem = maker.problem { Text(problem).font(.caption).foregroundStyle(.theme(.alert)) }
        }
        .onAppear { maker.refresh() }
    }
}
