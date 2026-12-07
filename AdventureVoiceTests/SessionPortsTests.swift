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
    func queueSheet(_ key: String) {}
    func add(_ job: PendingArt) {}
    func cancel(_ job: PendingArt) {}
    func fixUsers(of designKey: String, was: String) {}
    func receivePhoto(_ data: Data, from id: UUID) {}
}

/// Answers each DM request with the next canned text, and keeps what was asked.
private final class CannedClient: ClaudeStreaming {
    var replies: [String]
    private(set) var asked: [[JSON]] = []
    init(_ replies: [String]) { self.replies = replies }

    func streamTurn(system: JSON, messages: [JSON], tools: JSON, toolsAllowed: Bool,
                    onText: @escaping @MainActor (String) -> Void) async throws -> TurnReply {
        asked.append(messages)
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
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeSession() -> GameSession {
        let story = store.createStory(title: "The Lantern Road", bible: "# The Lantern Road\n\nKit walks the lantern road at dusk.")
        return GameSession(story: story, settings: settings, narrator: narrator, listener: listener, table: table,
                           cloud: cloud, platform: platform, pictures: pictures, store: store)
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

    func testAPlayerLinePlaysAWholeTurn() async throws {
        let reply = "The lantern flares, and the road ahead glows.\n\nA) Follow the glow\nB) Wait for Mira\nC) Turn back"
        let client = CannedClient([reply])
        settings.turnClient = client
        settings.apiKey = "test-key"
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

        // When the narration ends, the session readies the voices and waits for the player.
        narrator.onFinished?()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertEqual(platform.lockedVoices, 1)
        XCTAssertFalse(listener.isListening)
    }
}

// MARK: The world record in a session

extension SessionPortsTests {
    func testTheDMsWorldToolSavesAndEachPlayerSeesTheirOwnPart() throws {
        let session = makeSession()
        var party = Party()
        party.players = [PartyPlayer(name: "Host", character: "Kit", characterKey: "kit"),
                         PartyPlayer(name: "Sam", character: "Mira Fen", characterKey: "mira")]
        session.party = party
        let sam = party.players[1].id
        let call: JSON = ["id": "t1", "name": "update_world", "input": ["entries": [
            ["id": "ferry", "kind": "vehicle", "name": "The Ferry", "known": "An old ferry.", "secret": "Its hull is cracked.",
             "revealed": true],
            ["id": "vow", "kind": "event", "name": "The vow", "known": "A promise at the ford.",
             "knownBy": [["character": "Mira", "version": "Mira swore to return."]]],
            ["id": "nowhere", "addLinks": [["rel": "part of", "to": "ferry"]]],
        ]]]
        let result = session.runTool(call, invalid: [], truncated: false)
        XCTAssertEqual(result["is_error"]?.boolValue, false)
        XCTAssertTrue(result["content"]?.stringValue?.contains("No entry nowhere") ?? false)
        XCTAssertEqual(store.world(for: session.story).entries.map(\.id), ["ferry", "vow"])
        // "Mira" in the known-by list reached Sam's character.
        XCTAssertEqual(session.world.entry("vow")?.knownBy.first?.character, "mira")
        XCTAssertEqual(session.worldCards(for: sam).first { $0.id == "vow" }?.text, "Mira swore to return.")
        XCTAssertNil(session.hostWorldCards.first { $0.id == "vow" })            // the host's Kit doesn't know it
        XCTAssertEqual(session.hiddenFromHost.map(\.id), ["vow"])
        XCTAssertFalse("\(session.worldCards(for: sam))".contains("cracked"))
        // The host may choose to see it, secrets and all, on this phone only.
        session.revealToHost("vow")
        XCTAssertEqual(session.hostWorldView.first { $0.id == "vow" }?.text, "A promise at the ford.")
        XCTAssertEqual(store.worldSpoilers(for: session.story), ["vow"])
        XCTAssertNil(session.worldCards(for: nil).first { $0.id == "vow" })      // never to the table
        // Open world, a table setting: everyone gets the known text, still no secret.
        session.setOpenWorld(true)
        XCTAssertEqual(session.worldCards(for: nil).first { $0.id == "vow" }?.text, "A promise at the ford.")
        XCTAssertTrue(store.tableRules(for: session.story)?.isOpenWorld ?? false)
        // Story so far on the host's phone reads the host's own view.
        XCTAssertEqual(session.storySoFar.others.flatMap(\.names).map(\.name).sorted(), ["The Ferry", "The vow"])
    }

    func testAFailedTurnPutsTheWorldBack() {
        let session = makeSession()
        let before = session.takeSnapshot()
        session.updateWorld([WorldRules.Patch(id: "ferry", kind: .vehicle, name: "The Ferry")], by: .dm)
        XCTAssertEqual(store.world(for: session.story).entries.count, 1)
        session.restore(before)
        XCTAssertTrue(session.world.entries.isEmpty)
        XCTAssertTrue(store.world(for: session.story).entries.isEmpty)
    }

    func testTheDMReadsTheWorldWithTheBibleAndAnEmptyWorldAddsNothing() throws {
        let plain = makeSession()
        XCTAssertFalse("\(plain.system)".contains("# World"))
        let story = store.createStory(title: "The Salt Gate", bible: "# The Salt Gate\n\nA sea wall.")
        var w = World()
        w.entries = [WorldEntry(id: "gate", kind: .place, name: "The Salt Gate", known: "A sea wall.", secret: "The chain is cut.")]
        store.saveWorld(w, for: story)
        let session = GameSession(story: story, settings: settings, narrator: narrator, listener: listener, table: table,
                                  cloud: cloud, platform: platform, pictures: pictures, store: store)
        XCTAssertTrue("\(session.system)".contains("The chain is cut."))
    }

    func testCorrectionsWaitForTheirSenderToSee() {
        let session = makeSession()
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Sam")]
        session.party = party
        let sam = party.players[1].id
        XCTAssertTrue(session.perform(TableMoveRules.action(for: .correct("Kit has the lantern"), player: sam, live: true, party: party)))
        XCTAssertEqual(session.waitingCorrections(by: sam), ["Kit has the lantern"])
        XCTAssertEqual(session.waitingCorrections(by: party.players[0].id), [])
    }
}
