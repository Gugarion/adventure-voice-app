import Foundation

/// The tutorial story on an iPhone: the normal play screen and session, with the scripted DM
/// (Engine/TutorialDM.swift) and the phone's own voices and mic, kept apart from the player's stories. The story
/// lives in a folder of its own in the app's temporary files, made fresh each time and deleted when the tutorial
/// closes, so it never shows in the Library, never syncs and leaves nothing behind.
@MainActor
enum TutorialOnPhone {
    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Tutorial", isDirectory: true) }

    static let noFriends = "Friends can't join the tutorial. Start a story of your own to play together."

    static func makeSession(settings: AppSettings) -> GameSession {
        cleanUp()
        let store = StoryStore(root: folder.appendingPathComponent("Stories", isDirectory: true))
        let story = store.createStory(title: TutorialStory.title, bible: TutorialStory.bible)
        return GameSession(story: story, settings: TutorialSettings(settings), narrator: Narrator(), listener: Listener(),
                           table: TableHost(), cloud: CloudHost(), platform: PhonePlatform(), pictures: NoPictures(),
                           records: SessionRecords(usage: UsageStore(url: folder.appendingPathComponent("usage.json")),
                                                   telemetry: OffTelemetry(), once: AlwaysSeen()),
                           store: store)
    }

    static func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// The player's own settings (voices, reading aloud, hands-free), with the scripted DM in place of theirs and
/// pictures off: the tutorial draws none rather than draw them at lower quality or spend the player's PC time.
@MainActor
private final class TutorialSettings: SettingsPort {
    private let s: AppSettings
    init(_ s: AppSettings) { self.s = s }

    var apiKey: String { TutorialDM.key }
    var dm: DMProvider { TutorialDM() }
    var asker: DMProvider { TutorialDM(job: .questions) }
    var handsFree: Bool {
        get { s.handsFree }
        set { s.handsFree = newValue }
    }
    var voiceID: String { s.voiceID }
    var speechRate: Double { s.speechRate }
    var narratorProfile: VoiceProfile { s.narratorProfile }
    var characterEngine: TTSEngine { s.characterEngine }
    var ttsRepos: [TTSEngine: String] { s.ttsRepos }
    var readOptions: Bool { s.readOptions }
    var silenceSeconds: Double { s.silenceSeconds }
    var sendMode: HeardSendMode { s.sendMode }
    var sendHoldSeconds: Double { s.sendHoldSeconds }
    var launchNotice: String?                    // the player's own waiting notice stays for their next real story
    var backendKind: ImageBackendKind { .off }
    var hasBackend: Bool { false }
    var autoIllustrate: Bool { false }
    var statsSettings: StatsRecord.TableSettings { s.statsSettings }
}

/// No pictures in the tutorial.
@MainActor
private final class NoPictures: PicturesPort {
    weak var session: GameSession?
    func illustrate(_ entry: GameSession.Entry) {}
    func collectFinished() {}
    func makeMissingSheets() {}
    func loadSheetDrafts() {}
    func dropOrphanDrafts() {}
    var canMakeSheets: Bool { false }
    var heldHere: Bool { false }
    func queueSheet(_ key: String) {}
    func add(_ job: PendingArt) {}
    func cancel(_ job: PendingArt) {}
    func fixUsers(of designKey: String, was: String) {}
    func receivePhoto(_ data: Data, from id: UUID) {}
}

/// The tutorial shows none of the once-only notices (such as where story text is sent: here it goes nowhere) and
/// uses none of them up.
private final class AlwaysSeen: OnceFlags {
    func seen(_ key: String) -> Bool { true }
    func markSeen(_ key: String) {}
}
