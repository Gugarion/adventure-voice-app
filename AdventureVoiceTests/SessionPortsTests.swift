import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

// The game session is shared code: it runs on whatever hands it these ports. Here it gets small fakes and a
// story in a temporary folder, and plays a turn with a canned reply instead of calling Claude.

@MainActor
private final class FakeNarrator: NarratorPort {
    var isSpeaking = false
    var narratorProfile = VoiceProfile(engine: .apple, voice: "")
    var voiceIdentifier: String?
    var rate: Float = 0.5
    var repos: [TTSEngine: String] = [:]
    var castUsesNeural = false
    var readOptions = true
    var pronunciations: [Pronunciation] = []
    var onFinished: (() -> Void)?
    var onInterrupted: (() -> Void)?
    var onNotice: ((String) -> Void)?
    var resolveVoice: ((String) -> VoiceProfile)?
    var optionsHeader: ((String) -> String?)?

    var fed = ""
    var turns = 0, finished = 0, stops = 0
    var brief: [String] = []
    func beginTurn() { turns += 1; fed = "" }
    func feed(_ delta: String) { fed += delta }
    func finishTurn() { finished += 1 }
    func speakAll(_ text: String) {}
    func sayBrief(_ text: String) { brief.append(text) }
    func preview(_ text: String, profile: VoiceProfile) {}
    func prepareInBackground(_ engine: TTSEngine, repo: String) {}
    func stop() { stops += 1 }
    func cast(key: String, description: String, engine: TTSEngine, avoid: Set<String>) -> VoiceProfile {
        VoiceProfile(engine: engine, voice: "voice-" + key)
    }
}

@MainActor
private final class FakeListener: ListenerPort {
    var isListening = false
    var silenceTimeout: TimeInterval = 1.8
    var onFinal: ((String) -> Void)?
    var onGaveUp: (() -> Void)?
    func requestPermissions() async -> Bool { true }
    func start() throws { isListening = true }
    func stop() { isListening = false }
    func observeChanges(_ handler: @escaping () -> Void) -> AnyObject { NSObject() }
}

@MainActor
private final class FakeTable: TableHostPort, CloudHostPort {
    weak var session: GameSession?
    var isOpen = false
    var isConnected = false
    var changes = 0
    func hasPhone(_ playerID: UUID) -> Bool { false }
    func savedTokens(_ story: UUID) -> [String: UUID] { [:] }
    func remove(_ id: UUID) {}
    func checkNow() {}
    func storyChanged() { changes += 1 }
}

@MainActor
private final class FakeSettings: SettingsPort {
    var apiKey = ""
    var client: ClaudeClient { ClaudeClient(apiKey: apiKey, model: "test", effort: "low", fastMode: false) }
    var askClient: ClaudeClient { client }
    var turnClient: ClaudeStreaming = CannedClient([])
    var handsFree = false
    var voiceID = ""
    var speechRate = 0.5
    var narratorProfile = VoiceProfile(engine: .apple, voice: "")
    var characterEngine = TTSEngine.apple
    var ttsRepos: [TTSEngine: String] = [:]
    var readOptions = true
    var silenceSeconds = 1.8
    var sendMode = HeardSendMode.now
    var sendHoldSeconds = 2.0
    var launchNotice: String?
    var backendKind = ImageBackendKind.off
    var hasBackend = false
    var autoIllustrate = false
    var statsSettings = StatsRecord.TableSettings(dmModel: "claude-opus-5-5")
}

@MainActor
private final class FakePlatform: PlatformPort {
    var attached = false, backgroundEnded = 0, lockedVoices = 0
    var alerts: [String] = []
    func attach(_ session: GameSession) { attached = true }
    func configureAudio() {}
    func beginBackgroundTime(_ name: String) -> @MainActor () -> Void { { self.backgroundEnded += 1 } }
    func alert(_ title: String, _ body: String, id: String) { alerts.append(body) }
    func haptic(_ cue: HapticCue) {}
    func playListenTone() {}
    func refreshTableActivity() {}
    func resumeCloud() {}
    func prepareLockedVoices() { lockedVoices += 1 }
}

@MainActor
private final class FakePictures: PicturesPort {
    weak var session: GameSession?
    var illustrated: [Int] = []
    func illustrate(_ entry: GameSession.Entry) { illustrated.append(entry.id) }
    func collectFinished() {}
    func makeMissingSheets() {}
    func loadSheetDrafts() {}
    func dropOrphanDrafts() {}
    var canMakeSheets = false
    var heldHere = false
    var added: [PendingArt] = []
    func queueSheet(_ key: String) {}
    func add(_ job: PendingArt) { added.append(job) }
    func cancel(_ job: PendingArt) {}
    func fixUsers(of designKey: String, was: String) {}
    func receivePhoto(_ data: Data, from id: UUID) {}
}

/// Notices shown once, kept in a file in the test's own folder instead of the device's settings.
private final class FolderFlags: OnceFlags {
    let file: RecordFile<Set<String>>
    init(_ url: URL) { file = RecordFile(url: url, empty: []) }
    func seen(_ key: String) -> Bool { file.read().contains(key) }
    func markSeen(_ key: String) { file.change { $0.insert(key) } }
}

/// Answers each DM request with the next canned text, and keeps what was asked.
private final class CannedClient: ClaudeStreaming {
    var replies: [String]
    private(set) var asked: [[JSON]] = []
    init(_ replies: [String]) { self.replies = replies }

    func streamTurn(system: JSON, messages: [JSON], tools: JSON, toolsAllowed: Bool,
                    onText: @escaping @MainActor (String) -> Void) async throws -> TurnReply {
        asked.append(messages)
        guard !replies.isEmpty else { throw DMError(message: "No reply.") }
        let text = replies.removeFirst()
        await onText(text)
        return TurnReply(content: [["type": "text", "text": .string(text)]], stopReason: "end_turn")
    }
}

@MainActor
final class SessionPortsTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!
    private var narrator: FakeNarrator!
    private var listener: FakeListener!
    private var table: FakeTable!
    private var cloud: FakeTable!
    private var settings: FakeSettings!
    private var platform: FakePlatform!
    private var pictures: FakePictures!
    private var usage: UsageStore!
    private var stats: LocalTelemetry!
    private var flags: FolderFlags!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("session-\(UUID().uuidString)")
        store = StoryStore(root: folder)
        narrator = FakeNarrator()
        listener = FakeListener()
        table = FakeTable()
        cloud = FakeTable()
        settings = FakeSettings()
        platform = FakePlatform()
        pictures = FakePictures()
        // Everything the session writes about the device goes in the test's folder too.
        usage = UsageStore(url: folder.appendingPathComponent("Device/usage.json"))
        stats = LocalTelemetry(url: folder.appendingPathComponent("Device/stats.json"), header: {
            StatsHeader(app: "2.0", build: "1", platform: "ios", osVersion: "27.0", tier: .runsWell)
        })
        flags = FolderFlags(folder.appendingPathComponent("Device/flags.json"))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeSession() -> GameSession {
        let story = store.createStory(title: "The Lantern Road", bible: "# The Lantern Road\n\nKit walks the lantern road at dusk.")
        return GameSession(story: story, settings: settings, narrator: narrator, listener: listener, table: table,
                           cloud: cloud, platform: platform, pictures: pictures,
                           records: SessionRecords(usage: usage, telemetry: stats, once: flags), store: store)
    }

    func testASessionIsMadeFromItsPorts() {
        let session = makeSession()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertTrue(session.entries.isEmpty)
        XCTAssertTrue(platform.attached)
        XCTAssertTrue(table.session === session)
        XCTAssertTrue(cloud.session === session)
        XCTAssertTrue(pictures.session === session)
        XCTAssertNotNil(narrator.onFinished)
        XCTAssertNotNil(listener.onFinal)
        // A new character gets a voice from the narrator's casting, and keeps it.
        XCTAssertEqual(narrator.resolveVoice?("mira").voice, "voice-mira")
        XCTAssertEqual(session.voiceFor("mira").voice, "voice-mira")
    }

    func testANoticeFromTheNarratorShows() {
        let session = makeSession()
        narrator.onNotice?("The Kokoro voice is ready.")
        XCTAssertEqual(session.notice, "The Kokoro voice is ready.")
        narrator.onInterrupted?()
        XCTAssertEqual(session.notice, "Narration stopped for a call or a change of headphones. Tap Repeat to hear it again.")
    }

    func testWithoutAKeyNothingGoesToTheDM() {
        let client = CannedClient([])
        settings.turnClient = client
        let session = makeSession()
        session.send("I light the lantern.")
        XCTAssertEqual(session.error, "Add your Anthropic API key in Settings first.")
        XCTAssertNil(session.turnTask)
        XCTAssertTrue(client.asked.isEmpty)
    }

    /// The device's own usage file and settings, as they were before a test played anything.
    private func deviceRecords() -> (usage: Data?, sentNotice: Bool) {
        (try? Data(contentsOf: RecordFile<UsageRecord>.appFile("usage.json")), UserDefaults.standard.bool(forKey: "notice.sentToAnthropic"))
    }

    func testAPlayerLinePlaysAWholeTurn() async throws {
        let reply = "The lantern flares, and the road ahead glows.\n\nA) Follow the glow\nB) Wait for Mira\nC) Turn back"
        let client = CannedClient([reply])
        settings.turnClient = client
        settings.apiKey = "test-key"
        stats.setConsent(.sharing)
        let deviceBefore = deviceRecords()
        let session = makeSession()

        session.send("I light the lantern.")
        XCTAssertNotNil(session.turnTask)                   // on its way; nothing has gone out yet
        XCTAssertEqual(session.entries.map(\.role), [.player])
        await session.turnTask?.value

        // The DM got the player's words, and the reply streamed to the narrator.
        let lastAsked = try XCTUnwrap(client.asked.first?.last)
        XCTAssertEqual(lastAsked["role"]?.stringValue, "user")
        XCTAssertTrue("\(lastAsked)".contains("I light the lantern."))
        XCTAssertEqual(narrator.turns, 1)
        XCTAssertEqual(narrator.fed, reply)
        XCTAssertEqual(narrator.finished, 1)
        XCTAssertEqual(platform.backgroundEnded, 1)
        XCTAssertNil(session.error)

        // The turn is on screen and saved with the story.
        XCTAssertEqual(session.entries.map(\.role), [.player, .dm])
        XCTAssertEqual(session.latestDMTurn?.parsed?.options.count, 3)
        XCTAssertEqual(store.messages(for: session.story, chapter: 1).count, 2)
        XCTAssertEqual(session.phase, .speaking)
        XCTAssertTrue(pictures.illustrated.isEmpty)         // pictures are off

        // The turn was counted in the test's own folder, never in the device's files.
        XCTAssertEqual(usage.usage().turns, 1)
        XCTAssertEqual(stats.breakdown(.dmTurn, "outcome").map(\.value), ["ok"])
        XCTAssertEqual(stats.breakdown(.dmTurn, "model").map(\.value), ["opus"])
        XCTAssertEqual(deviceRecords().usage, deviceBefore.usage, "the device's usage file is untouched")

        // When the narration ends, the session readies the voices and waits for the player.
        narrator.onFinished?()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertEqual(platform.lockedVoices, 1)
        XCTAssertFalse(listener.isListening)
    }

    func testOpeningAStoryWritesOnlyInTheTestsFolder() async throws {
        settings.turnClient = CannedClient(["Kit stands where the lantern road begins.\n\nA) Walk on\nB) Wait for dawn"])
        settings.apiKey = "test-key"
        stats.setConsent(.sharing)
        let deviceBefore = deviceRecords()
        let session = makeSession()
        session.start()                                     // the notice about Anthropic, once, and the opening turn
        await session.turnTask?.value
        XCTAssertEqual(session.entries.map(\.role), [.player, .dm])

        XCTAssertTrue(flags.seen("notice.sentToAnthropic"))
        XCTAssertEqual(usage.usage().turns, 1)
        XCTAssertEqual(stats.breakdown(.tableSettings, "players").map(\.value), ["1"])
        XCTAssertEqual(stats.breakdown(.dmTurn, "outcome").map(\.value), ["ok"])
        let deviceAfter = deviceRecords()
        XCTAssertEqual(deviceAfter.usage, deviceBefore.usage, "the device's usage file is untouched")
        XCTAssertEqual(deviceAfter.sentNotice, deviceBefore.sentNotice, "the device's settings are untouched")
        let written = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .map(\.lastPathComponent)
        XCTAssertTrue(written.contains("usage.json") && written.contains("flags.json") && written.contains("stats.json"))
    }

    func testAFailedTurnIsCountedAndNothingBeforeAYes() async throws {
        let client = CannedClient([])                      // no reply: the turn fails
        settings.turnClient = client
        settings.apiKey = "test-key"
        let session = makeSession()
        session.send("I light the lantern.")
        await session.turnTask?.value
        XCTAssertNotNil(session.error)
        XCTAssertTrue(stats.breakdown(.dmTurn, "outcome").isEmpty, "the player hasn't said yes")
        stats.setConsent(.sharing)
        session.retryTurn()
        await session.turnTask?.value
        XCTAssertEqual(stats.breakdown(.dmTurn, "outcome").map(\.value), ["failed"])
        XCTAssertEqual(usage.usage().turns, 0)
    }

    func testAskingForPicturesThisDeviceDoesntPaintSaysWhy() {
        settings.backendKind = .phone
        settings.hasBackend = true
        pictures.heldHere = true
        let session = makeSession()
        session.redraw(RedrawOffer(key: nil, title: "The new art style", all: 3, from: 1, fromCount: 3), from: nil)
        XCTAssertEqual(session.notice, OnDeviceFeature.pictures.heldNotice)
        XCTAssertTrue(pictures.added.isEmpty)
        XCTAssertNil(session.error)
    }
}
