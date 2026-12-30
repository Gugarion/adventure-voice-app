import Foundation

// What the game session needs from the device it runs on. The session (GameSession and its extensions) is
// shared code; each platform's shell hands it objects that do these jobs: on iPhone the Narrator, the Listener,
// the nearby table, the iCloud table and the settings screen's values. A test hands it small fakes.
// Each port lists only what the shared session uses, so a new platform knows exactly what to supply.

/// Reads the story aloud, a voice for every character.
@MainActor
protocol NarratorPort: AnyObject {
    var isSpeaking: Bool { get }
    var narratorProfile: VoiceProfile { get set }
    var voiceIdentifier: String? { get set }
    var rate: Float { get set }
    var repos: [TTSEngine: String] { get set }
    var castUsesNeural: Bool { get set }
    var readOptions: Bool { get set }
    var pronunciations: [Pronunciation] { get set }

    /// The narration ran to its end.
    var onFinished: (() -> Void)? { get set }
    /// Something outside the app (a call, headphones) cut the narration off.
    var onInterrupted: (() -> Void)? { get set }
    /// A short message about the voices for the player.
    var onNotice: ((String) -> Void)? { get set }
    /// The voice for a speaker tag.
    var resolveVoice: ((String) -> VoiceProfile)? { get set }
    /// The line read before a player's options ("Ana's options"), by speaker key.
    var optionsHeader: ((String) -> String?)? { get set }

    /// A DM turn streams in: `beginTurn`, then `feed` for each piece of text, then `finishTurn`.
    func beginTurn()
    func feed(_ delta: String)
    func finishTurn()
    /// The turn is told and only its choices may still come: what's there is read to its end, and the choices after
    /// it, also when the scene line has come by. `finishTurn` still follows.
    func awaitChoices()
    /// Reads a whole passage (a turn again, an answer, the help).
    func speakAll(_ text: String)
    /// A short spoken message in the system voice ("Sending.").
    func sayBrief(_ text: String)
    /// How a voice sounds, for the voice pickers.
    func preview(_ text: String, profile: VoiceProfile)
    /// Starts fetching a voice model so the first lines wait less.
    func prepareInBackground(_ engine: TTSEngine, repo: String)
    func stop()
    /// Picks a voice for a new character from the DM's description of how they sound.
    func cast(key: String, look: String, description: String, engine: TTSEngine, avoid: Set<String>) -> VoiceProfile
}

/// Hears the player's spoken replies.
@MainActor
protocol ListenerPort: AnyObject {
    var isListening: Bool { get }
    /// What it has heard so far.
    var transcript: String { get }
    /// Seconds of quiet that end a reply.
    var silenceTimeout: TimeInterval { get set }
    /// What was heard when the player stopped talking.
    var onFinal: ((String) -> Void)? { get set }
    /// Nothing was heard.
    var onGaveUp: (() -> Void)? { get set }
    /// Asks for the microphone and speech recognition; true when both are allowed.
    func requestPermissions() async -> Bool
    func start() throws
    func stop()
    /// Calls `handler` whenever what it shows changes (the live transcript). Keep what it returns.
    func observeChanges(_ handler: @escaping () -> Void) -> AnyObject
}

/// Other phones in the same room.
@MainActor
protocol TableHostPort: AnyObject {
    var session: GameSession? { get set }
    var isOpen: Bool { get }
    func hasPhone(_ playerID: UUID) -> Bool
    /// The players whose phones have had a seat at this story's table, by their join token.
    func savedTokens(_ story: UUID) -> [String: UUID]
    func remove(_ id: UUID)
    /// The story changed: the phones get the new state.
    func storyChanged()
}

/// Players anywhere, live or on their own time.
@MainActor
protocol CloudHostPort: AnyObject {
    var session: GameSession? { get set }
    var isConnected: Bool { get }
    /// Looks for moves now (the app came back).
    func checkNow()
    func storyChanged()
}

/// The player's settings.
@MainActor
protocol SettingsPort: AnyObject {
    var apiKey: String { get }
    /// The DM, and the cheaper model for questions and checks: whichever provider the player set up (Claude
    /// on a phone today), or a scripted one in a test.
    var dm: DMProvider { get }
    var asker: DMProvider { get }
    /// The stronger model for "Review everything" (one pass over the whole visual guide, with pictures).
    var reviewer: DMProvider { get }
    var handsFree: Bool { get set }
    var voiceID: String { get }
    var speechRate: Double { get }
    var narratorProfile: VoiceProfile { get }
    var characterEngine: TTSEngine { get }
    var ttsRepos: [TTSEngine: String] { get }
    var readOptions: Bool { get }
    var silenceSeconds: Double { get }
    /// What happens to a spoken reply once the mic stops, and how long a held one waits.
    var sendMode: HeardSendMode { get }
    var sendHoldSeconds: Double { get }
    /// A message to show once when the next story opens.
    var launchNotice: String? { get set }
    var backendKind: ImageBackendKind { get }
    /// An automatic picture engine is ready (Settings picked one and it can run).
    var hasBackend: Bool { get }
    var autoIllustrate: Bool { get }
    /// The settings' own values for the weekly anonymous stats; the session fills in the table's (players, play
    /// style, vote limit, hosting).
    var statsSettings: StatsRecord.TableSettings { get }
}

/// A tap the player can feel.
enum HapticCue {
    case micOpens, needsYou, accepted
}

/// The rest of what the device does around a story.
@MainActor
protocol PlatformPort: AnyObject {
    /// Called once the session is made: the shell tells it whether the app is in front (`appPresence`) and
    /// when the player comes back to it (`returnedToApp`).
    func attach(_ session: GameSession)
    /// Gets the audio ready for narration and listening.
    func configureAudio()
    /// Asks for a little time to finish a DM turn if the player leaves the app; call what it returns when done.
    func beginBackgroundTime(_ name: String) -> @MainActor () -> Void
    /// A notification when the app isn't in front (the DM's turn arrived).
    func alert(_ title: String, _ body: String, id: String)
    func haptic(_ cue: HapticCue)
    /// The tone that says the mic is about to open.
    func playListenTone()
    /// The table's status outside the app (whose move it is).
    func refreshTableActivity()
    /// Reconnects the story's table over the internet, if it had one.
    func resumeCloud()
    /// Makes the voices this story's characters still need, one after another, whenever the story is quiet
    /// (`GameSession.isQuiet`). Does nothing when it's already at it.
    func makeVoices()
    /// The voices' memory is needed for something else now: a turn, listening, a preview, or the story closed.
    func stopMakingVoices()
}

/// The picture engines and the queue of pictures being painted.
@MainActor
protocol PicturesPort: AnyObject {
    var session: GameSession? { get set }
    /// Paints the scene of a DM turn.
    func illustrate(_ entry: GameSession.Entry)
    /// Picks up pictures that finished while the story was closed or the app was away, and tries the waiting ones
    /// again: also after Settings, where the PC's address or the painter may have changed.
    func collectFinished()
    /// Draws the reference sheets the visual guide still needs.
    func makeMissingSheets()
    /// Sheet drafts waiting for the host's choice.
    func loadSheetDrafts()
    func dropOrphanDrafts()
    /// The engine draws from reference sheets, so looks get one.
    var canMakeSheets: Bool { get }
    /// Pictures are set to paint on this device and it doesn't make them right now (Settings > On this phone):
    /// a player who asks for one is told so instead of nothing happening.
    var heldHere: Bool { get }
    /// Draws the reference sheet of a visual guide entry.
    func queueSheet(_ key: String)
    /// Paints an entry's sheet anew. One in use stays until the host keeps the new one, which waits as a draft; a
    /// people's line-up is replaced. False: a fix the host hasn't compared yet comes first, and it's painted after that.
    func repaintSheet(_ key: String) -> Bool
    /// The painter makes line-ups and other plates (only the PC does).
    var paintsPlates: Bool { get }
    func add(_ job: PendingArt)
    func cancel(_ job: PendingArt)
    /// A shared design's look changed: the sheets that show it are fixed, each a draft for the host to compare.
    func fixUsers(of designKey: String, was: String)
    /// A photo a player sent from their own phone for their character.
    func receivePhoto(_ data: Data, from id: UUID)
}

/// Notices shown once on this device, such as where the story text goes.
protocol OnceFlags: AnyObject {
    func seen(_ key: String) -> Bool
    func markSeen(_ key: String)
}

extension UserDefaults: OnceFlags {
    func seen(_ key: String) -> Bool { bool(forKey: key) }
    func markSeen(_ key: String) { set(true, forKey: key) }
}

/// What the session writes about the device rather than the story: the monthly usage meter, the anonymous stats
/// and the notices shown once. On a phone these are the device's own; a test passes ones in its own folder, so
/// playing a turn there never touches the real files.
struct SessionRecords {
    var usage: UsageStore = .shared
    var telemetry: TelemetryPort = OffTelemetry()
    var once: OnceFlags = UserDefaults.standard
}

extension SettingsPort {
    var reviewer: DMProvider { asker }
}
