import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Runs one story: the conversation with Claude, narration, hands-free listening and illustrations.
@MainActor
final class GameSession: ObservableObject {
    enum Phase: Equatable { case idle, thinking, speaking, listening }

    struct Entry: Identifiable, Hashable {
        enum Role { case player, dm }
        var id: Int
        var role: Role
        var text: String
        var parsed: ParsedTurn?
        var dmTurn: Int?               // 0-based index of this DM turn in the chapter
        var vote = false               // a closed Party choice
        var result: ChoiceResult?      // its card, shown rather than the text; kept for the chapter being played
        var fate: FateOutcome?         // the fate check drawn for this move, shown with it
        var notes: [String] = []       // the DM's short out-of-turn answers to Apply now, shown under the turn
        var setup = false              // part of session zero (SessionZero), folded away once the story begins

        var hostNotes: [String] = []   // what Apply now's answers say to the host about the app; never sent to a joined phone

        /// What stands under the turn on the host's phone.
        var hostSees: [String] { notes + hostNotes + (parsed?.hostNotes ?? []) }
    }

    @Published var story: StoryMeta
    @Published var entries: [Entry] = []
    /// Where session zero stands in this chapter's conversation (SessionZero), found again with every rebuild.
    @Published private(set) var sessionZero: SessionZero.State = .none
    /// The chapter began with an empty bible, so it opens with session zero.
    private var bibleWasEmpty = false
    @Published var phase: Phase = .idle
    /// The DM's text while it streams. It lives in its own small object so each new word redraws only the
    /// streaming text, not the whole story; `streaming` tells everything else when a turn starts and ends.
    let live = LiveTurn()
    @Published private(set) var streaming = false
    var liveText: String {
        get { live.text }
        set {
            live.text = newValue
            if streaming == newValue.isEmpty { streaming = !newValue.isEmpty }
            table.storyChanged()                                  // phones nearby see it grow
        }
    }
    /// A problem to show. With hands-free on it's also said aloud, since the player may not be looking.
    @Published var error: String? {
        didSet {
            if error == nil { turnFailed = false; giveBackUnsent() }
            if let e = error, e != oldValue, handsFreeActive { narrator.sayBrief(e) }
        }
    }
    /// The error is a turn that didn't reach the DM: "Try again" sends it again (the player's words, back in the
    /// text box, or a closed vote, which stays closed with every vote in it).
    @Published var turnFailed = false
    /// What "Try again" does for the turn that failed.
    var retryFailed: (() -> Void)?
    /// The failed turn's words, when they can't wait in the text box everyone sees: a secret move, or a move from
    /// another phone. Without a "Try again" they go back to their player.
    var unsent: UnsentMove?
    /// The turn the DM is writing now, as it's saved until it's in.
    var onItsWay: TurnOnItsWay?
    var settling = false                         // several changes are being saved as one (`settle`)
    var outdated = false                         // the story was opened again since: this session saves no more words
    /// The DM hasn't opened the chapter yet, though it was asked: it's asked again when someone says so.
    var openingHeld = false { didSet { if openingHeld != oldValue { saveUnsent() } } }
    var justLanded = false                       // the app closed as a turn landed: what follows it starts with the story
    /// Secret moves being written on this phone, by player.
    @Published var secretDrafts: [UUID: String] = [:] { didSet { unsentChanged() } }
    /// Confessionals being written on this phone, by player.
    @Published var confessDrafts: [UUID?: String] = [:] { didSet { unsentChanged() } }
    /// The one of whoever would tell it now.
    var confessDraft: String {
        get { confessDrafts[retoucher?.id] ?? "" }
        set { confessDrafts[retoucher?.id] = newValue }
    }
    /// The turn failed while the app was away or on a lost connection: it's sent again by itself on return.
    var retryOnReturn = false
    /// A failed turn was already sent again by itself once; the next try is the player's.
    var autoRetried = false
    @Published var draft = "" { didSet { unsentChanged() } } // typed reply box
    /// The unsent words as last saved, and the save that waits for a pause in the typing.
    var savedUnsent = UnsentWords()
    var unsentSave: Task<Void, Never>?
    @Published var handsFreeActive: Bool {
        didSet {
            if settings.handsFree != handsFreeActive { settings.handsFree = handsFreeActive }
        }
    }
    @Published var visualGuide: VisualGuide
    @Published var illustrations: [Illustration]
    @Published var illustrating: Set<Int> = []  // DM turns being drawn
    @Published private(set) var voices: [String: VoiceProfile]  // each speaker's voice, by visual guide key
    @Published var voiceRequests: [VoiceRequest] = []           // voices the player asked for (Engine/VoiceDesignSession.swift)
    @Published var voiceBeingMade: String?                      // the character whose voice is made right now
    @Published var notice: String?                           // a short message in the status strip
    var noticeLink: LinkedNotice?                            // what it opens, when `tell` said one (NoticeLink.swift)
    var pendingVoiceUndo: UUID?                              // "undo that" said aloud: waits for a yes
    @Published var party: Party                 // the players on this phone (multiplayer from two)
    /// This round's moves so far (a clash's answers too). Saved with the story's unsent words. To drop them, use
    /// `returnMoves`: their players get the words back.
    @Published var declarations: [UUID: String] = [:] {
        didSet {
            guard declarations != oldValue else { return }
            roundOf = declarations.isEmpty ? [] : roundOf.union(party.present.map(\.id))
            saveUnsent()                             // now: a move that was sent isn't half-typed text
        }
    }
    var roundOf: Set<UUID> = []                 // who has been here while this round's moves came in
    /// Players who weren't here yet when the story opened: what they still owe is waited for (`isAwaited`).
    var awaited: Set<UUID> = []
    @Published var privateScreen: PrivateScreen?             // pass-the-phone screen for one player
    @Published var turnRunning = false          // a DM turn is on its way (it can be cancelled)
    var logVersion = 0                          // counts changes to the event log (TableEvents.swift)
    var lastHighlights: (from: HighlightsSource, lines: [String])?      // the last ones read (MomentSession.swift)
    @Published var pendingSend: String?         // a spoken reply waiting a moment before it goes
    @Published var pendingSecondsLeft = 0
    @Published var listenSoon = false            // automatic listening is about to start
    @Published var world: World                  // every person, place and thing of the story (WorldSession.swift)
    @Published var worldSpoilers: Set<String>    // world entries the host unlocked for themself (never sent to a table)
    @Published var hostNotes: [String]           // the host's changes, going to the DM with the next turn
    /// Those of them that a person wrote. An undo keeps them; the app's own notes are about the turns it takes back.
    var typedNotes: [String] = [] { didSet { if typedNotes != oldValue { saveUnsent() } } }
    /// The host changed the table rules since the DM last heard from the table (it plays by them from the next
    /// message either way; this is what Apply now offers to send at once).
    @Published var rulesWaiting = false
    @Published var lookTips: [String: DescriptionCheck.Checked] = [:]   // "Review everything": tips by visual guide key
    @Published var checkingLooks = false
    @Published var describingLooks = false             // "Describe the empty looks" is waiting for the DM
    @Published var lookReview: LookReview.Result?          // "Review everything": what Apply all would take
    @Published var reviewUndo: ReviewUndo?                 // what Apply all changed, for Undo
    /// Every entry that applies here (this story's, its universe's, every story's); the voices use `effective`.
    @Published private(set) var pronunciations: [Pronunciation] { didSet { restorePronunciations() } }
    /// The ones that came with the universe's file, for names the players' list doesn't have.
    @Published private(set) var universePronunciations: [Pronunciation] = [] { didSet { restorePronunciations() } }
    var answering: Set<UUID> = []                    // players whose question is being answered now
    var questionsWaiting: [UUID: [(question: String, term: String?)]] = [:]      // and what they asked meanwhile
    var voiceSetCache: (set: TableVoiceSet, key: Int)?       // the voices other phones get (TableVoices.swift)
    var pendingAction: (() -> Void)?
    var pendingDraft = ""
    var pendingTask: Task<Void, Never>?
    var autoListenTask: Task<Void, Never>?
    var skipTimer: Task<Void, Never>?
    var planTimer: Task<Void, Never>?
    @Published var interviewThinking: Set<UUID> = []     // private character interviews waiting on the DM
    /// Answers from other phones that came while the DM was writing.
    var interviewWaiting: [UUID: [String]] = [:] { didSet { if interviewWaiting != oldValue { saveUnsent() } } }
    var summarizing: Set<String> = []                   // long added options being summed up (option id + text)
    var choiceTimer: Task<Void, Never>?                  // a Party choice round's time limit, when the host set one
    @Published var planEnds: Date?                       // a live planning round resolves itself at this time
    @Published var rewindList: [RewindEntry] = []         // restore points for Undo, oldest first
    @Published var undoProposal: UndoProposal?            // the host is stepping back, waiting for players to agree
    var repeats = RepeatGuard()                          // the same move twice in a row is taken once
    var skipAfterTurn = false          // the table voted to skip while the DM was busy
    var carriesWaiting = false         // the turn on its way carries a round, a vote or the like (`settleWaiting`)
    /// Such a turn failed or was cancelled: what it carried goes again only when someone acts, never by itself (it
    /// would be sent over and over). Saved with the story's unsent words.
    var held = false { didSet { if held != oldValue { saveUnsent() } } }
    /// The same for what players on their own time sent: a vote at the table and their round don't wait for each other.
    var ownTimeHeld = false { didSet { if ownTimeHeld != oldValue { saveUnsent() } } }
    /// Its screen is gone: nothing goes to the DM by itself any more.
    var closed = false {
        didSet {
            guard closed else { return }
            stopPlanTimer()
            skipTimer?.cancel()
            skipTimer = nil
        }
    }
    private var contextWarned = false          // the host was told this chapter is getting long
    var autoListening = false          // the mic opened by itself after narration
    var relistened = false             // and already listened again once after hearing nothing

    /// A screen only one player should look at: their private messages, or a secret move.
    struct PrivateScreen: Identifiable, Hashable {
        var playerID: UUID
        var composing = false        // true: they're writing a secret move rather than reading messages
        var id: String { playerID.uuidString + (composing ? "-secret" : "") }
    }

    let narrator: any NarratorPort
    let listener: any ListenerPort
    let table: any TableHostPort                             // other phones in the room, when the host opens the table
    let presence = TablePresence()                           // joins and leaves, told on every phone
    let cloud: any CloudHostPort                             // players anywhere, live or on their own time
    let settings: any SettingsPort
    let platform: any PlatformPort                           // the rest of what the device does for the story
    let pictures: any PicturesPort                           // the picture engines and their queue
    let records: SessionRecords                              // usage, stats and once-only notices on this device
    let store: StoryStore
    var messages: [DMMessage] = []
    /// What this chapter's instructions are made of, frozen for the whole chapter: the bible (with the world),
    /// the universe's text if the story has one, and the player's framework notes.
    private var frozenTexts: (bible: String, universe: String?, frameworkNotes: String) = ("", nil, "")
    /// Builds what the DM reads each turn within budgets, and says how full the chapter is.
    let context = ContextBuilder()
    /// The chapter's world as frozen into its instructions (the entries it holds in full aren't recalled).
    private(set) var frozenWorld = ""
    /// The message the DM is answering now came from the host's phone (or a solo story): only then may it
    /// change the table rules (DMToolRunner).
    var turnFromHost = true
    var turnTask: Task<Void, Never>?
    private var listenerSink: AnyObject?
    private var tableSink: AnyObject?
    /// Whether the app is in front of the player; the platform's shell supplies the answer (PlatformPort.attach).
    var appPresence: @MainActor () -> AppPresence = { .active }
    var platformHooks: [Any] = []               // whatever the platform's shell needs kept alive with the session

    /// Each platform's shell passes in its own objects for the ports (on iPhone: SessionOnPhone.swift).
    init(story: StoryMeta, settings: any SettingsPort, narrator: any NarratorPort, listener: any ListenerPort,
         table: any TableHostPort, cloud: any CloudHostPort, platform: any PlatformPort, pictures: any PicturesPort,
         records: SessionRecords = SessionRecords(), store: StoryStore = .shared) {
        self.narrator = narrator
        self.records = records
        self.listener = listener
        self.table = table
        self.cloud = cloud
        self.platform = platform
        self.pictures = pictures
        self.store = store
        self.story = story
        self.settings = settings
        self.handsFreeActive = settings.handsFree
        self.visualGuide = store.visualGuide(for: story)
        self.illustrations = store.illustrations(for: story)
        self.voices = store.voices(for: story)
        self.party = store.party(for: story)
        self.world = store.world(for: story)          // moves an older story's lore over the first time
        self.worldSpoilers = store.worldSpoilers(for: story)
        self.hostNotes = store.hostNotes(for: story)
        let unsentWords = store.unsentWords(for: story)
        self.savedUnsent = unsentWords
        self.draft = unsentWords.draft
        self.secretDrafts = unsentWords.secretMoves
        self.confessDrafts = unsentWords.confessions
        _ = store.planting(for: story)                // a story started before plantings were kept gets one now
        store.moveOldPronunciations(for: story)
        self.pronunciations = store.pronunciations(for: story)
        loadChapter()

        restorePronunciations()
        narrator.onFinished = { [weak self] in self?.narrationFinished() }
        narrator.onNotice = { [weak self] text in self?.notice = text }
        narrator.onInterrupted = { [weak self] in
            guard let self else { return }
            if self.phase == .speaking { self.phase = .idle }
            self.cancelAutoListen()
            self.notice = "Narration stopped for a call or a change of headphones. Tap Repeat to hear it again."
            self.sendWaitingSkip()
        }
        narrator.resolveVoice = { [weak self] key in
            self?.voiceFor(key) ?? VoiceProfile(engine: .apple, voice: "")
        }
        listener.onFinal = { [weak self] heard in self?.handleHeard(heard) }
        listener.onGaveUp = { [weak self] in self?.heardNothing() }
        // Show the live transcript while listening.
        listenerSink = listener.observeChanges { [weak self] in self?.objectWillChange.send() }
        table.session = self
        cloud.session = self
        pictures.session = self
        tableSink = ChangeWatch.observe(self) { [weak self] in
            self?.table.storyChanged()
            self?.cloud.storyChanged()
            self?.platform.refreshTableActivity()
        }
        tidyScenePictures()                 // older stories kept every repaint (RepaintRules)
        platform.attach(self)
        settle {
            for move in unsentWords.moves { giveBack(move) }
            declarations = unsentWords.roundMoves.filter { party.player($0.key) != nil }
            roundOf = unsentWords.roundOf
            held = unsentWords.isHeld
            ownTimeHeld = unsentWords.ownTimeIsHeld
            openingHeld = unsentWords.openingIsHeld
            interviewWaiting = unsentWords.interviewAnswers
            typedNotes = unsentWords.notesTyped
            if let t = unsentWords.turn { pickUpTurn(t) }
        }
    }

    /// The player came back to the app: collect pictures the PC finished meanwhile, and catch up.
    func returnedToApp() {
        pictures.collectFinished()
        cloud.checkNow()                  // moves made while the app was away, at once
        clearStaleWriting()
        recoverOnReturn()
    }

    /// Who narrates this story: its own narrator if one was picked under Customize > Voices, else the default.
    var narratorProfile: VoiceProfile { story.narratorVoice ?? settings.narratorProfile }

    /// Gives this story its own narrator, or (nil) goes back to the default from Settings.
    func setStoryNarrator(_ profile: VoiceProfile?) {
        story.narratorVoice = profile
        store.save(story)
        narrator.narratorProfile = narratorProfile
        if let p = profile, p.engine.isNeural, let repo = settings.ttsRepos[p.engine] { narrator.prepareInBackground(p.engine, repo: repo) }
    }

    var latestDMTurn: Entry? { entries.last { $0.role == .dm } }
    var awaitingNextChapter: Bool { story.chapterComplete }

    // MARK: Pictures (ArtQueue.swift)

    /// A request for Apple's Image Playground sheet, which PlayView presents.
    struct AppleSheetRequest: Identifiable {
        let id = UUID()
        var chapter: Int
        var turn: Int
        var scene: SceneLine
        var concepts: [String]
        var referenceURL: URL?
    }

    @Published var appleSheet: AppleSheetRequest?
    @Published var artJobs: [PendingArt] = []     // requested and not in yet, in order
    var artTasks: [UUID: Task<Void, Never>] = [:]      // jobs being sent to the PC or waited on
    var artAddresses: [UUID: URL] = [:]                // the PC's address each of those started with
    var stalled: Set<UUID> = []                       // lost touch with the PC; tried again shortly, and on return
    var stalledRetry: Task<Void, Never>?
    var sheetsTried: Set<String> = []          // drawn automatically once per session at most
    var staleSheets: Set<String> = []          // sheets of a look that has since changed
    @Published var paintingSheets: Set<String> = []
    @Published var repaintOffers: [RepaintOffer] = []   // "Paint 3 reference sheets again?", one per people (KindSession.swift)
    @Published var redrawOffer: RedrawOffer?   // "N pictures show X. Redraw?" for the host (LookChanges.swift)
    @Published var sheetDrafts: [String: SheetDraft] = [:]   // new sheets the host compares before use (SheetFixes.swift)
    var repaintAfterFix: Set<String> = []      // the same for a fix still being worded; then its job keeps it (repaintAfter)
    @Published var fixingSheets: Set<String> = []             // fixes the asking model is reading the sheet for
    @Published var failedSheets: [FailedSheet] = []           // sheets that failed the picture check (FailedSheets.swift)
    #if canImport(CoreGraphics)
    var rejectedSheets: [UUID: CGImage] = [:]  // sheets set aside for their background, by the job that edits them; never stored
    #endif
    var reimagining: Set<String> = []          // looks a player asked to fix: the DM's next change brings the redraw card
    @Published var wakingPC = false           // the PC helper is starting ComfyUI
    @Published var sheetsBeingChecked: Set<UUID> = []       // jobs whose sheet the PC looks at: no new painting goes there meanwhile
    @Published var pcUnreachable = false      // the last try couldn't reach the PC: pictures wait for it (PCReachRules)
    /// Pictures already turned into JPEGs for other phones at the table, by picture id.
    var jpegCache: [String: Data] = [:] { didSet { if jpegCache.count > 40 { jpegCache = [:] } } }
    var writingHeard: [UUID: Date] = [:]                // when each player writing an option was last heard from
    let sessionOpened = Date()

    // MARK: Chapter lifecycle

    private func snapshotURL(_ name: String) -> URL {
        store.dir(story).appendingPathComponent("chapters/ch\(story.chapter)-\(name)-at-start.md")
    }

    /// Reads a frozen copy for this chapter, making it on first use, so the system prompt
    /// (and its cache) stays identical for the whole chapter.
    private func frozen(_ name: String, _ make: () -> String) -> String {
        let url = snapshotURL(name)
        if let snap = try? String(contentsOf: url, encoding: .utf8) { return snap }
        let text = make()
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return text
    }

    /// Makes a change to what the story has of its universe. If the DM's text of the universe is another one now, the
    /// chapter's copy is made anew when it's next loaded: without this the DM would play on with the old one.
    func changingUniverse(_ change: () -> Void) {
        let before = store.universeContext(for: story)
        change()
        if store.universeContext(for: story) != before { try? FileManager.default.removeItem(at: snapshotURL("universe")) }
    }

    func loadChapter() {
        universePronunciations = store.seedPronunciations(for: story)
        messages = store.messages(for: story, chapter: story.chapter)
        let bible = frozen("bible") { store.bible(for: story) }
        bibleWasEmpty = bible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let universe: String? = story.universeID == nil ? nil
            : frozen("universe") { store.universeContext(for: story) ?? "" }
        // The world as the DM sees it and the last chapter's last scene, planned within budget and frozen with the
        // bible (a chapter frozen by an older build keeps its copy).
        let worldText = frozen("world") {
            let before = story.chapter > 1
                ? lastScene(ofChapter: story.chapter - 1) : .init()
            return context.frozenWorld(world, party: partyEntries, place: before.place.flatMap(worldPlace),
                                       chapter: story.chapter, lastScene: before.texts)
        }
        frozenWorld = worldText
        // An empty bible means session zero, except after Chapter 1: a chapter that ended before the DM saved one
        // still hands over its last scene.
        let bibleOnly = worldText.isEmpty || (bibleWasEmpty && story.chapter == 1)
        frozenTexts = (bibleOnly ? bible : bible + "\n\n" + worldText, universe, store.frameworkNotes())
        rebuildEntries()
    }

    /// The instructions of a turn: the rules this story needs, then the chapter's frozen texts. `table` is decided
    /// once, as the turn begins, for its note, its rules and its tools: someone joining while the DM writes comes
    /// in with the next turn. Throws if a part of the rules is missing.
    func instructions(table: Bool) throws -> DMInstructions {
        let t = frozenTexts
        let now = DMRules.Situation(table: table, setup: t.bible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                    universe: t.universe != nil)
        let rules = try DMRules.text(for: now, frameworkNotes: t.frameworkNotes, load: store.rulesPart)
        return .story(rules: rules, universe: (t.universe ?? "").isEmpty ? nil : t.universe, bible: t.bible)
    }

    /// The end of an earlier chapter, without the setup talk at the start of Chapter 1.
    private func lastScene(ofChapter chapter: Int) -> ChapterHandover.Scene {
        let told = store.messages(for: story, chapter: chapter)
        let empty = store.bibleWasEmpty(atStartOf: chapter, in: story)
        return ChapterHandover.lastScene(of: told, setup: SessionZero.state(chapter: chapter, messages: told, bibleWasEmpty: empty))
    }

    /// Called when the play screen opens.
    func start() {
        narrator.voiceIdentifier = settings.voiceID.isEmpty ? nil : settings.voiceID
        narrator.rate = Float(settings.speechRate)
        narrator.narratorProfile = narratorProfile
        narrator.repos = settings.ttsRepos
        narrator.castUsesNeural = castUsesNeural
        narrator.optionsHeader = { [weak self] key in self?.optionsHeader(key) }
        if let n = settings.launchNotice { notice = n; settings.launchNotice = nil }
        showSentToAnthropicOnce()
        recordTableSettings()
        store.sweepRestorePoints(keeping: onItsWay?.id, for: story)
        refreshRewind()
        if justLanded {
            justLanded = false
            awaitThoseAway()
            startPartyChoice()
            startInterviewsIfAsked()
        }
        // Start fetching the neural voices now, so the first lines wait as little as possible.
        // A new character's voice from the library is made first; its models load then, and never download unasked.
        let speaks = settings.characterEngine != .custom || voices.values.contains { $0.engine == .custom && !$0.isWaiting }
        for engine in Set([narratorProfile.engine] + (speaks ? [settings.characterEngine] : [])) where engine.isNeural {
            if let repo = settings.ttsRepos[engine] { narrator.prepareInBackground(engine, repo: repo) }
        }
        listener.silenceTimeout = settings.silenceSeconds
        narrator.readOptions = settings.readOptions
        pictures.collectFinished()
        pictures.loadSheetDrafts()
        loadFailedSheets()
        pictures.makeMissingSheets()
        if party.skipVote != nil { updateParty { $0.skipVote = nil } }   // a vote left open when the story closed
        tidyOptionReactions()
        platform.resumeCloud()
        platform.configureAudio()
        resumeWaiting()
        platform.makeVoices()
        if story.lobby == true && messages.isEmpty {
            // Started with friends: the lobby waits for the host to start.
        } else if messages.isEmpty && !story.chapterComplete {
            let note = story.chapter == 1 ? (story.openingNote ?? "") : ""
            let opening = ("Begin Chapter \(story.chapter). " + note).trimmingCharacters(in: .whitespaces)
            if openingHeld {
                error = "The DM hasn't answered yet. Try again sends it once more."
                retryFailed = { [weak self] in self?.post(opening) }
                turnFailed = true
            } else {
                post(opening)
            }
        } else if !isBusy, let last = latestDMTurn {     // busy: what was waiting has just gone to the DM
            speak(last)
        }
    }

    /// The first time any story opens, the player is told once where the story text goes.
    private func showSentToAnthropicOnce() {
        let key = "notice.sentToAnthropic"
        guard notice == nil, !records.once.seen(key) else { return }
        notice = "Your story is sent to Anthropic, the maker of Claude, to be written. Settings > About has the details."
        records.once.markSeen(key)
    }

    /// Settings changed from inside the story: pick up the voices, listening and hands-free choices.
    func settingsChanged() {
        narrator.voiceIdentifier = settings.voiceID.isEmpty ? nil : settings.voiceID
        narrator.rate = Float(settings.speechRate)
        narrator.narratorProfile = narratorProfile
        narrator.repos = settings.ttsRepos
        narrator.castUsesNeural = castUsesNeural
        narrator.readOptions = settings.readOptions
        listener.silenceTimeout = settings.silenceSeconds
        if handsFreeActive != settings.handsFree { handsFreeActive = settings.handsFree }
        voiceSetCache = nil
        recordTableSettings()
        pictures.collectFinished()
    }

    func stopAll() {
        keepWaitingWords()
        cancelPendingSend()
        cancelAutoListen()
        turnTask?.cancel()
        platform.stopMakingVoices()
        narrator.stop()
        listener.stop()
        phase = .idle
        saveUnsent()
    }

    func beginNextChapter() {
        guard !turnRunning else { return }
        stopAll()
        story.chapter += 1
        story.chapterComplete = false
        story.contextTokens = nil
        store.save(story)
        loadChapter()                 // takes a fresh snapshot of the latest bible
        post("Begin Chapter \(story.chapter)")
    }

    // MARK: Player input

    func choose(_ option: TurnOption) { send("\(option.letter)) \(option.text)", typed: false) }

    /// Checked before anything a player made is cleared to go: without a key nothing is sent.
    func hasKey() -> Bool {
        if settings.apiKey.isEmpty { error = "Add your Anthropic API key in Settings first." }
        return !settings.apiKey.isEmpty
    }

    /// The error banner's "Try again": sends the words a failed turn gave back.
    func retryTurn() {
        if unsent != nil && (isBusy || settings.apiKey.isEmpty) {       // it waits for its moment
            notice = isBusy ? "The DM is still writing. Try again when the turn arrives." : "Add your Anthropic API key in Settings first."
            return
        }
        let retry = retryFailed ?? { [weak self] in self?.sendDraft() }
        retryFailed = nil
        unsent = nil                              // the retry carries the words
        retryOnReturn = false
        error = nil
        retry()
    }

    /// Back in the app: a turn the background cut off is sent again by itself (once; after that it's the
    /// "Try again" button), and a vote everyone finished meanwhile goes to the DM.
    func recoverOnReturn() {
        guard !isBusy else { return }
        if turnFailed && retryOnReturn {
            notice = "The connection dropped while the app was in the background. Sending it again."
            autoRetried = true
            retryTurn()
            return
        }
        settleWaiting()
    }

    func sendDraft() {
        guard !closed, !outdated else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        send(text)
    }

    /// Words that can't go right now wait in the text box, whole, with the reason. Nothing a player typed or said
    /// is ever dropped or cut.
    func hold(_ text: String, _ why: String) {
        draft = TypedText.adding(text, to: draft)
        notice = why
    }

    /// Something the player (or, in multiplayer, the player whose turn it is) says or does, typed or said.
    /// Anything that can't go yet stays in the text box; a tapped option (`typed` false) only shows why.
    func send(_ said: String, typed: Bool = true) {
        func refuse(_ why: String) { if typed { hold(said, why) } else { notice = why } }
        func postNow(_ text: String, speaker: PartyPlayer? = nil, actors: [UUID] = []) {
            if isBusy { refuse("The DM is still writing. Send it when the turn arrives."); return }
            if settings.apiKey.isEmpty && typed { hold(said, "Your words are in the text box.") }
            // Words that only look like one of the app's own messages are still the player's.
            post(text, speaker: speaker, actors: actors, words: Self.isHiddenMove(text) ? text : nil)   // without a key it only says so
        }
        if inLobby { refuse("Start the story from the lobby first."); return }
        if TypedText.isOverLimit(said) { refuse(TypedText.tooLong); return }
        let text = TypedText.clean(said)                                 // never one of the app's own [[notes]]
        // A player still making their character answers their interview from the same text box.
        if let p = party.active, party.interviews[p.id.uuidString]?.done == false, playsHere(p.id) {
            if !interviewAnswer(text, by: p.id) { refuse("The DM is still writing the next question. Send it when it arrives.") }
            return
        }
        if interviewsRunning { refuse("The story waits while everyone makes their character."); return }
        if let call = pendingCall {                                      // a check-in waits on its player's answer
            if party.isMultiplayer && !playsHere(call.player.id) {
                refuse("The story is waiting on \(call.player.name)'s call.")
            } else if isBusy || settings.apiKey.isEmpty {
                postNow(text)
            } else {
                answerCall(text, by: call.player.id)
            }
            return
        }
        if let rc = pendingReconcile {                                   // only the players in the clash answer
            if let p = party.active, rc.players.contains(where: { $0.id == p.id }), playsHere(p.id) { reconcileMove(text, by: p.id) }
            else { refuse("Waiting for " + rc.players.map(\.name).joined(separator: " and ") + " to settle the clash.") }
            return
        }
        if let s = snapPlayer, let p = party.player(s) {                 // a Snap: only its player answers
            if playsHere(s) { postNow(text, speaker: p, actors: [s]) } else { refuse("This moment is \(p.name)'s alone.") }
            return
        }
        guard party.isMultiplayer, let p = party.active else { postNow(text); return }
        if party.mode.collectsMoves && party.reaction == nil {
            if isBusy { refuse("The DM is still writing. Send it when the turn arrives."); return }
            declare(p.id, text)
            return
        }
        if party.choice != nil {                                        // a vote, an added option or a Meanwhile move
            guard let v = choiceVoter, act(as: v, text) else { refuse("That can't go to the table yet."); return }
            return
        }
        postNow(text, speaker: p, actors: [p.id])
    }

    /// Sends a message to the DM. In multiplayer it goes with a hidden note on who is at the table,
    /// and the speaker's name in front of their words.
    /// `words`: what the player wrote, when `text` says it in the app's own form. `away`: it came from another phone
    /// (worked out now, because that phone may be gone by the time the turn fails). `clears`: what the message takes
    /// out of the party. A turn that fails puts all of it back (`putBack`); `onFail` is for what comes after that.
    func post(_ text: String, speaker: PartyPlayer? = nil, actors: [UUID] = [], words typed: String? = nil,
              away: Bool? = nil, carriesWaiting: Bool = false, round: [UUID: String]? = nil,
              clears: ((inout Party) -> Void)? = nil, onFail: (() -> Void)? = nil) {
        guard !isBusy, !closed, !outdated else { return }
        let player = speaker?.id ?? actors.first
        let away = away ?? player.map { !playsHere($0) } ?? false
        keepWaitingWords()
        cancelPendingSend()
        cancelAutoListen()
        guard hasKey() else { return }
        if !autoRetried { skipAfterTurn = false }    // the moment it was for ends with this message
        listener.stop()
        narrator.stop()
        sendingAgain(typed ?? text, by: player)
        // The player's own words in this message, if it has any: chapter starts and table messages have none.
        let own: UnsentMove? = (typed ?? (Self.isHiddenMove(text) ? nil : text)).flatMap { words in
            text.hasPrefix("[[your call]]") && YourCallRules.isOK(words) ? nil
                : UnsentMove(player: player, words: words, secret: text.hasPrefix("[[secret from "), away: away)
        }
        error = nil
        // 1. Everything in memory. Nothing is saved until the turn's record is.
        var saved = makeRestorePoint(text: text, speaker: speaker, actors: actors, hostNotes: hostNotes, words: typed)
        saved.point.round = round
        saved.point.away = away ? true : nil
        let before = takeSnapshot()
        var t = TurnOnItsWay(id: saved.point.id, chapter: story.chapter, count: messages.count,
                             last: messages.last.map { RewindRules.digest($0) }, opening: "", story: story, party: party)
        t.listed = !(text.hasPrefix("Begin Chapter") && messages.isEmpty && story.chapter == 1)
        t.frameworkNotes = before.frameworkNotes
        t.hostNotes = hostNotes
        t.typedNotes = saved.point.typedNotes ?? []
        t.rulesWaiting = rulesWaiting
        t.move = own
        t.round = TurnOnItsWay.keyed(round ?? [:])
        t.roundPlayers = round == nil ? [] : roundOf.map(\.uuidString)
        if let c = party.choice { t.votes = TurnOnItsWay.keyed(self.words(in: c)) }
        t.votesSent = text.hasPrefix("[[party choice]]")
        t.carriesWaiting = carriesWaiting
        t.held = held

        settling = true
        for id in (round ?? [:]).keys { declarations[id] = nil }       // the others' moves wait for their round
        // Players on their own time don't send what the table held back; anything else here is someone at the table.
        held = text == Self.ownTimeRound && t.held && (!declarations.isEmpty || party.interviewsStart)
        ownTimeHeld = false                          // what they sent rides along with any turn
        openingHeld = false
        self.carriesWaiting = carriesWaiting
        clears?(&party)
        rulesWaiting = false                         // the rules go with every turn as its standing block
        t.fromClash = TurnOnItsWay.keyed(clashAnswers)
        // The host's out-of-game changes ride along, hidden, with whatever goes to the DM next.
        let hostBlocks: [DMPart] = hostNotes.isEmpty ? [] : [.text(
            "[[host note]] The host of this game, speaking out of game, asks for these changes. Work them into the story from here on where they fit, without mentioning this note: "
            + hostNotes.map { "- " + $0 }.joined(separator: "\n"))]
        // "That's not right" from the Story so far page.
        let corrections: [DMPart] = StorySoFar.dmNote(party.corrections).map { [.text($0)] } ?? []
        party.corrections = []
        // The table rules no longer ride here: they go with the turn as its standing block (runTurn).
        let noteBlocks = hostBlocks + corrections + contextNote() + soloNotes() + pictureNote() + worldNote(for: text)
            + fateNote(for: text, by: speaker)
        // A player's own words go marked as theirs; the app's own messages (chapter starts, rounds, votes, a
        // check-in's answer) go as they always did.
        let named = party.isMultiplayer ? speaker?.label : nil
        let words: DMPart = (speaker != nil || !party.isMultiplayer) && !Self.isHiddenMove(text)
            ? .said(text, by: named) : .text(named.map { "\($0): \(text)" } ?? text)
        let header: [DMPart] = party.isMultiplayer ? [.text(party.header(speaker: speaker))] : []
        let message = DMMessage(.table, header + noteBlocks + [words])
        t.opening = RewindRules.digest(message)

        let failed: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            if let onFail {
                onFail()
            } else if !away, !Self.isHiddenMove(text) {
                // The words go back in the box, over anything typed since. Left as they were, "Try again" sends
                // just them, from the same player, and what was typed since stays in the box.
                self.draft = TypedText.adding(self.draft, to: text)
                self.retryFailed = { [weak self] in
                    guard let self else { return }
                    guard !self.isBusy, !self.settings.apiKey.isEmpty,
                          let rest = TypedText.removing(text, from: self.draft) else { self.sendDraft(); return }
                    self.draft = rest
                    self.post(text, speaker: speaker, actors: actors)
                }
            } else {
                // A chapter start, a table message, or a move from another phone, which never lands in this phone's
                // text box: sent again just as it was. If it isn't, the player's own words go back to them.
                if let own { self.unsent = own }
                self.retryFailed = { [weak self] in
                    self?.unsent = nil
                    self?.post(text, speaker: speaker, actors: actors, words: typed, away: away, carriesWaiting: carriesWaiting,
                               round: round, clears: clears)
                }
            }
        }

        // 2. The record. From here on the turn can be put back, also after the app was closed.
        guard begin(t, saved) else {
            retryFailed = nil                         // an earlier turn's "Try again" isn't this one's
            settle { putBack(t); failed() }
            error = Self.notSaved
            turnFailed = retryFailed != nil
            phase = .idle
            return
        }

        // 3. What it takes along is cleared.
        if !hostNotes.isEmpty { hostNotes = []; store.saveHostNotes([], for: story) }
        logMove(text, by: speaker?.id)               // before the message, so it reads the options it answers
        turnFromHost = !party.isMultiplayer || ([speaker?.id].compactMap { $0 } + actors).allSatisfy { playsHere($0) }
        messages.append(message)
        if party.isMultiplayer {
            for id in actors { party.update(id) { $0.turns += 1 } }
            party.notes = []
            party.reaction = nil
            party.ownTimeMoves = [:]
            party.ownTimeSecrets = [:]
            party.ownTimeSkips = []
            party.choice = nil                       // a round closes with whatever goes to the DM next
            party.mood = [:]                         // the table's mood went with this message
            choiceTimer?.cancel()
            choiceTimer = nil
        } else {
            if party.choice != nil || party.reaction != nil {      // left from when others played
                party.choice = nil
                party.reaction = nil
                choiceTimer?.cancel()
                choiceTimer = nil
            }
            party.notes.removeAll(where: Party.isGoodbye)          // told once (soloNotes)
        }
        saveParty()
        rebuildEntries()
        // The DM may answer a secret move with private beats only; every other turn needs narration.
        let secret = text.hasPrefix("[[secret from ")
        let table = party.isMultiplayer
        turnRunning = true                           // now, so nothing else can go out before the task starts
        turnTask = Task { await runTurn(t, table: table, requireNarration: !secret, onFail: failed) }
    }

    static let notSaved = "This iPhone couldn't save your move, so it wasn't sent. Free up some space and try again."

    private func runTurn(_ t: TurnOnItsWay, table: Bool, requireNarration: Bool, onFail: @escaping @MainActor () -> Void) async {
        // A quick switch to another app shouldn't cut the DM off mid-turn: ask iOS for time to finish.
        let endBackground = platform.beginBackgroundTime("DM turn")
        defer { endBackground() }
        phase = .thinking
        liveText = ""
        pauseMakingVoices()
        narrator.beginTurn()
        let engine = TurnEngine(provider: settings.dm)
        let started = Date()
        var firstWords: Date?
        // A tool call splits the turn: what comes after it starts on a line of its own, as in the finished turn.
        var before = "", part = "", split = false
        do {
            messages = try await engine.run(
                instructions: instructions(table: table), messages: messages,
                tools: DMTools.tools(multiplayer: table), requireNarration: requireNarration,
                standing: standingBlock(),
                onText: { [weak self] delta in
                    guard let self else { return }
                    if firstWords == nil { firstWords = Date() }
                    if split {
                        (before, part, split) = (self.liveText, "", false)
                        if !before.isEmpty { self.narrator.feed("\n") }
                    }
                    part += delta
                    if before.isEmpty {
                        self.liveText += delta
                    } else {
                        self.liveText = self.sessionZero.isRunning ? before + "\n" + part : ChoiceList.joined(before, part)
                    }
                    self.narrator.feed(delta)
                    if self.phase == .thinking { self.phase = .speaking }
                },
                onReply: { reply in if let used = reply.conversationSize { story.contextTokens = used } },
                runTool: { call, invalid, truncated in runTool(call, invalid: invalid, truncated: truncated, for: t) },
                onMessages: { messages = $0 },
                onToolRound: {
                    split = true
                    saveToolRound(of: t)
                },
                // Session zero, a chapter's end, a question to the table and a round where everyone writes their own
                // move have no choices to offer; private beats needn't have any.
                lacksChoices: { turn, told in
                    requireNarration && !story.chapterComplete && party.reaction == nil
                        && !(party.isMultiplayer && party.mode.collectsMoves)
                        && !SessionZero.state(chapter: story.chapter, messages: turn, bibleWasEmpty: bibleWasEmpty).isRunning
                        && MissingChoices.due(told)
                },
                onAskingAgain: {
                    saveToolRound(of: t)                  // the turn is safe, whatever happens to the app now
                    narrator.awaitChoices()
                })
            guard isStillWaiting(for: t) else { cameTooLate(); return }
            checkContextSize()
            records.usage.count(.turn)
            recordTurn(started: started, firstWords: firstWords, outcome: .ok)
            autoRetried = false
            retryOnReturn = false
            store.saveMessages(messages, for: story, chapter: story.chapter)
            turnRunning = false                       // the reply is whole: the table may answer it
            // The story was left while only the choices were to come: the turn lands when it's opened again.
            if closed { return }
            settle { land(onItsWay ?? t) }
            awaited = []                              // before the round opens: it doesn't go to someone still away
            startPartyChoice()
            startInterviewsIfAsked()
            if phase == .thinking { phase = .speaking }
            narrator.finishTurn()
            // A turn that holds only a question tells the table nothing.
            if party.isMultiplayer, let told = latestDMTurn?.parsed?.body.split(separator: "\n").first {
                platform.alert(story.title, String(told), id: "host-turn")
            }
            if let turn = latestDMTurn, settings.autoIllustrate, settings.backendKind.isAutomatic, turn.parsed?.scene != nil,
               !illustrations.contains(where: { $0.chapter == story.chapter && $0.turn == turn.dmTurn }) {
                pictures.illustrate(turn)
            }
            settleWaiting()
        } catch {
            guard isStillWaiting(for: t) else { cameTooLate(); return }
            recordTurn(started: started, firstWords: firstWords, outcome: StatsOutcome.of(error))
            liveText = ""
            narrator.stop()
            phase = .idle
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !cancelled { self.error = error.localizedDescription }
            retryFailed = nil
            turnRunning = false                       // before a retry, which may start at once
            // The half-finished turn goes, with anything the DM's tools saved during it, and the words go back.
            settle {
                putBack(onItsWay ?? t)
                onFail()
                if cancelled || closed { giveBackUnsent() }   // stopped on purpose, or the story was left: there's no "Try again"
            }
            store.sweepRestorePoints(keeping: nil, for: story)
            turnFailed = !cancelled && retryFailed != nil
            let away = appPresence() != .active
            retryOnReturn = turnFailed && !closed && !autoRetried && (away || TurnRecovery.isConnectionLoss(error))
            if retryOnReturn && !away {                       // dropped while on screen: sent again once, now
                autoRetried = true
                retryTurn()
            }
            if !isBusy && !retryOnReturn { dropSkip() }
        }
    }

    /// The reading ended before its time, and a skip was waiting for that.
    func sendWaitingSkip() {
        if skipAfterTurn && !isBusy && !closed { skipNow() }
    }

    /// The moment a skip was waiting for never came.
    func dropSkip() {
        guard skipAfterTurn else { return }
        skipAfterTurn = false
        notice = "That turn didn't go through, so nothing was skipped. Ask again if you still want to."
    }

    // MARK: Changes from the DM's tools (DMToolRunner.swift); each one is saved

    func updateStory(_ change: (inout StoryMeta) -> Void) {
        change(&story)
        store.save(story)
    }

    func updatePronunciations(_ list: [Pronunciation]) {
        pronunciations = list
        store.savePronunciations(pronunciations, for: story)
    }

    /// A new visual guide from the DM or a review. Sheets of looks that changed are drawn again; for a people whose
    /// shared look changed, the host is asked first.
    func replaceVisualGuide(_ guide: VisualGuide, changedSheets: [String]) {
        let before = visualGuide
        let asked = membersToAsk(changedSheets, from: before, to: guide), waiting = Set(asked.values.joined())
        for key in changedSheets where !waiting.contains(key) { sheetsTried.remove(key); staleSheets.insert(key) }
        visualGuide = guide
        store.saveVisualGuide(guide, for: story)
        syncWorldDesigns()
        pictures.dropOrphanDrafts()
        pictures.makeMissingSheets()
        offerRepaints(since: before)
        offerRepaints(ofMembers: asked)
    }

    func clearDeclarations() { returnMoves("The round ended before this move went. Send it again if it still fits:") }

    // MARK: Character voices

    /// The voice for a speaker tag. A new character is cast automatically from the DM's voice description
    /// and saved, so they sound the same from then on. The player can change it in Character voices.
    func voiceFor(_ key: String) -> VoiceProfile {
        if let v = voices[key] { return v }
        let entry = visualGuide.entry(key)
        let description = entry?.voice ?? ""
        var used = Set(voices.values.map(\.voice))
        used.insert(narratorProfile.voice)
        let profile = narrator.cast(key: key, look: entry?.look ?? "", description: description,
                                        engine: settings.characterEngine, avoid: used)
        voices[key] = profile
        store.saveVoices(voices, for: story)
        return profile
    }

    func setVoice(_ profile: VoiceProfile, for key: String) {
        voices[key] = profile
        store.saveVoices(voices, for: story)
        narrator.castUsesNeural = castUsesNeural
    }

    /// Every voice at once: Update from universe and its Undo (Engine/StoryPlanting.swift).
    func replaceVoices(_ all: [String: VoiceProfile]) {
        guard all != voices else { return }
        voices = all
        store.saveVoices(all, for: story)
        narrator.castUsesNeural = castUsesNeural
    }

    /// Some character speaks (or a new one would speak) with a neural voice, so turns are voiced before they play.
    var castUsesNeural: Bool { settings.characterEngine.isNeural || voices.values.contains { $0.engine.isNeural } }

    /// Recasts a character from their description (after they were edited or the engine changed).
    func recast(_ key: String, engine: TTSEngine) {
        voices[key] = nil
        let entry = visualGuide.entry(key)
        let used = Set(voices.values.map(\.voice)).union([narratorProfile.voice])
        setVoice(narrator.cast(key: key, look: entry?.look ?? "", description: entry?.voice ?? "", engine: engine, avoid: used), for: key)
    }

    var toldCache: (raw: [String], told: [String])?      // toldTexts()

    struct Speaker: Identifiable {
        static let unnamed = "Someone not named yet"
        var key: String; var name: String; var description: String?; var id: String { key }
    }

    /// Everyone who has a voice or could speak, as far as the host may know: voiced speakers first, then other
    /// characters in the guide. One the world record still keeps from them goes under the name the story
    /// has used, or without a name.
    var speakers: [Speaker] {
        let seen = hostWorldView, withheld = withheldNames(shown: seen.flatMap { [$0.name] + $0.aliases })
        let shown = Set(seen.map(\.id)), looks = self.looks(shown: shown, withheld: withheld)
        let hidden = Set(world.entries.filter { $0.kind != .design && !$0.isLookUp && !shown.contains($0.id) }.map(\.id))
        let told = toldTexts()
        var out: [Speaker] = voices.keys.sorted().map { k in
            if let e = looks.first(where: { $0.key == k }) { return Speaker(key: k, name: e.name, description: e.voice) }
            let name = visualGuide.entry(k)?.name ?? k.replacingOccurrences(of: "-", with: " ").capitalized
            if visualGuide.entry(k) == nil, !hidden.contains(k), !withheld.contains(WorldRules.fold(name)) {
                return Speaker(key: k, name: name, description: nil)
            }
            let named = told.contains { WorldRules.says(StoryText.stripTags($0), name) }
            return Speaker(key: k, name: named ? name : Speaker.unnamed, description: nil)
        }
        for e in looks where e.kind == "character" && voices[e.key] == nil {
            out.append(Speaker(key: e.key, name: e.name, description: e.voice))
        }
        return out
    }

    func previewVoice(_ profile: VoiceProfile, name: String) {
        keepWaitingWords()
        cancelPendingSend()
        listener.stop()
        pauseMakingVoices()
        if phase == .speaking { phase = .idle }    // a preview shouldn't start hands-free listening afterwards
        narrator.repos = settings.ttsRepos
        narrator.preview("This is how \(name) sounds. Are you ready to go?", profile: profile)
        sendWaitingSkip()
    }

    // MARK: Display

    /// The turns that make up the story, without session zero's once the story has begun after it. While the
    /// setup is still going its turns are all there is, so they're shown.
    static func storyEntries(_ entries: [Entry]) -> [Entry] {
        entries.contains { !$0.setup } ? entries.filter { !$0.setup } : entries
    }

    /// Session zero's turns, once the story has begun after it (the play screen folds them away under their own
    /// heading). Empty while the setup is still going, and in a chapter without one.
    static func setupEntries(_ entries: [Entry]) -> [Entry] {
        entries.contains { !$0.setup } && entries.contains { $0.setup && $0.role == .dm } ? entries.filter(\.setup) : []
    }

    func rebuildEntries() {
        let zero = SessionZero.state(chapter: story.chapter, messages: messages, bibleWasEmpty: bibleWasEmpty)
        if zero != sessionZero { sessionZero = zero }
        if (story.inSessionZero == true) != zero.isRunning {        // Home's line
            story.inSessionZero = zero.isRunning ? true : nil
            store.save(story)
        }
        entries = Self.entries(of: messages, chapter: story.chapter, zero: zero, results: party.choiceResults)
    }

    /// A chapter's conversation as the story shows it, without the notes players never see. Home reads a story that
    /// isn't open by the same rules (Engine/HomeShelf.swift).
    nonisolated static func entries(of messages: [DMMessage], chapter: Int, zero: SessionZero.State,
                                    results: [String: ChoiceResult]) -> [Entry] {
        var out: [Entry] = []
        var dmTurn = 0
        // An Apply now exchange changes the turn it answers instead of making one (Core/ApplyNow.swift): `applying`
        // holds that turn (nil when there's none), its text and notes before the exchange, and the answer so far.
        var applying: (target: Int?, text: String, notes: [String], reply: String)?
        // A secret move leaves no line of its own, but the DM's answer is still a new turn.
        var afterSecretMove = false
        for (index, m) in messages.enumerated() {
            if ApplyNow.isRequest(m) {
                let target = out.lastIndex { $0.role == .dm }
                applying = (target, target.map { out[$0].text } ?? "", target.map { out[$0].notes } ?? [], "")
                continue
            }
            if m.role == .table && !m.texts.isEmpty { applying = nil }      // a tool round's results carry on
            // The message as the setup's part and Chapter 1's part: only the one where session zero ends has both.
            var pieces: [(m: DMMessage, setup: Bool)] = []
            for (j, part) in m.parts.enumerated() {
                let setup = SessionZero.isSetup(message: index, part: j, in: zero)
                if pieces.last?.setup == setup { pieces[pieces.count - 1].m.parts.append(part) }
                else { pieces.append((DMMessage(m.role, [part]), setup)) }
            }
            for piece in pieces { addEntry(piece.m, index: index, setup: piece.setup) }
        }
        return out

        func addEntry(_ m: DMMessage, index: Int, setup: Bool) {
            let said = m.texts
                .filter { !$0.hasPrefix("[[party]]") && !$0.hasPrefix("[[host note]]") && !$0.hasPrefix("[[app]]") && !TableRules.isNote($0)
                          && !$0.hasPrefix("[[player correction]]")
                          && !FateCheck.isNote($0) && !$0.hasPrefix(ContextBuilder.recallTag) }   // hidden notes
            // Session zero may describe ideas at length and then sum them up, so nothing goes there.
            var text = m.role == .dm && !setup ? said.dropFirst().reduce(said.first ?? "") { ChoiceList.joined($0, $1) }
                                               : said.joined(separator: "\n")
            if m.role == .dm, var a = applying {
                if !text.isEmpty {
                    a.reply += (a.reply.isEmpty ? "" : "\n") + text
                    applying = a
                    if let t = a.target {
                        out[t].text = ApplyNow.turnText(a.text, answeredBy: a.reply)
                        out[t].parsed = TurnParser.parse(out[t].text)
                        let answer = ApplyNow.reply(a.reply), note = answer.note
                        out[t].hostNotes += answer.hostNotes.filter { !out[t].hostNotes.contains($0) }
                        out[t].notes = a.notes + (note.isEmpty ? [] : [note])
                    }
                }
                return
            }
            if m.role == .table {
                let vote = text.hasPrefix("[[party choice]]")
                let result = vote ? results[Party.resultKey(chapter: chapter, message: index)] : nil
                let fate = m.texts.lazy.compactMap(FateCheck.outcome(inNote:)).first
                if text.hasPrefix("[[secret from ") { afterSecretMove = true }
                text = publicView(of: text)
                if !text.isEmpty { out.append(Entry(id: out.count, role: .player, text: text, vote: vote, result: result, fate: fate, setup: setup)) }
            } else if !text.isEmpty {
                let newTurn = afterSecretMove
                afterSecretMove = false
                if !newTurn, let last = out.last, last.role == .dm, last.setup == setup {       // same DM turn, split by a tool call
                    let merged = setup ? last.text + "\n" + text : ChoiceList.joined(last.text, text)
                    out[out.count - 1].text = merged
                    out[out.count - 1].parsed = TurnParser.parse(merged)
                } else if !newTurn, let last = out.last, last.role == .dm, last.setup {
                    // The DM's reply that ends session zero and opens the story: the setup's words become a turn
                    // of their own, and the story's first scene keeps the turn number the whole reply had (its
                    // pictures are filed under it).
                    out.append(Entry(id: out.count, role: .dm, text: text, parsed: TurnParser.parse(text), dmTurn: last.dmTurn))
                    out[out.count - 2].dmTurn = nil
                } else {
                    out.append(Entry(id: out.count, role: .dm, text: text, parsed: TurnParser.parse(text), dmTurn: dmTurn, setup: setup))
                    dmTurn += 1
                }
            }
        }
    }
}


// MARK: Pronunciation guide

extension GameSession {
    func savePronunciation(_ p: Pronunciation) {
        if let i = pronunciations.firstIndex(where: { $0.id == p.id }) { pronunciations[i] = p } else { pronunciations.append(p) }
        store.savePronunciations(pronunciations, for: story)
    }

    func removePronunciation(_ id: UUID) {
        pronunciations.removeAll { $0.id == id }
        store.savePronunciations(pronunciations, for: story)
    }

    /// Says the term in the narrator's voice the way this entry (as it's being edited) says it.
    func hearPronunciation(_ p: Pronunciation) {
        keepWaitingWords()
        cancelPendingSend()
        listener.stop()
        if phase == .speaking { phase = .idle }
        narrator.repos = settings.ttsRepos
        narrator.pronunciations = [p] + Pronunciation.effective(pronunciations, ours: universePronunciations).filter { $0.id != p.id && $0.term != p.term }
        narrator.preview(p.term + ".", profile: narratorProfile)
        sendWaitingSkip()
    }

    /// Back to the saved guide after hearing an edit.
    func restorePronunciations() { narrator.pronunciations = Pronunciation.effective(pronunciations, ours: universePronunciations) }
}

// MARK: A turn that fails changes nothing

extension GameSession {
    /// Everything the DM's tools can change during a turn.
    struct TurnSnapshot {
        var story: StoryMeta
        var bible: String
        var universeBible: String?
        var guide: VisualGuide
        var world: World
        var pronunciations: [Pronunciation]
        var frameworkNotes: String?
        var tableRules: TableRules?
        var tableTheme: TableTheme?
        var offers: [RepaintOffer] = []
    }

    func takeSnapshot() -> TurnSnapshot {
        let u = store.universe(story.universeID)
        return TurnSnapshot(story: story, bible: store.bible(for: story), universeBible: u.map { store.universeBible($0) },
                            guide: visualGuide, world: world, pronunciations: pronunciations,
                            frameworkNotes: try? String(contentsOf: store.frameworkNotesURL, encoding: .utf8),
                            tableRules: store.tableRules(for: story), tableTheme: store.tableTheme(for: story), offers: repaintOffers)
    }

    /// Puts back whatever a failed turn's tools saved. (The party is put back by the turn's own failure handler.)
    func restore(_ s: TurnSnapshot) {
        if store.bible(for: s.story) != s.bible { store.saveBible(s.bible, for: s.story) }
        if let u = store.universe(s.story.universeID), let text = s.universeBible, store.universeBible(u) != text {
            store.saveUniverseBible(text, for: u)
        }
        if visualGuide != s.guide {
            takeBackOffers(from: visualGuide, to: s.guide, offers: s.offers)
            visualGuide = s.guide
            store.saveVisualGuide(s.guide, for: s.story)
        }
        if world != s.world { world = s.world; store.saveWorld(s.world, for: s.story) }
        if pronunciations != s.pronunciations { pronunciations = s.pronunciations; store.savePronunciations(s.pronunciations, for: s.story) }
        let notes = try? String(contentsOf: store.frameworkNotesURL, encoding: .utf8)
        if notes != s.frameworkNotes {
            if let old = s.frameworkNotes { try? old.write(to: store.frameworkNotesURL, atomically: true, encoding: .utf8) }
            else { try? FileManager.default.removeItem(at: store.frameworkNotesURL) }
        }
        putBackTableRules(s.tableRules, for: s.story)
        if store.tableTheme(for: s.story) != s.tableTheme { saveTableTheme(s.tableTheme) }   // what a failed turn's suggest_theme saved
        if story != s.story { story = s.story; store.save(story) }
    }
}

// MARK: How full the chapter's conversation is, and what the DM reads with each turn

extension GameSession {
    /// A hidden note for the DM when the chapter is getting long (ContextBuilder.chapterState: wrap up from 140k
    /// tokens, end it from 170k). The whole chapter goes with every turn, so past these it gets slow and costly.
    func contextNote() -> [DMPart] {
        guard let used = story.contextTokens, !story.chapterComplete else { return [] }
        switch context.chapterState(conversationTokens: used) {
        case .ok: return []
        case .wrapUp:
            return [.text("[[app]] This chapter's conversation is getting long. Steer toward a natural end of the chapter within the next two or three turns, then call save_bible with every section that changed and chapter_complete true.")]
        case .mustEnd, .full:
            return [.text("[[app]] This chapter's conversation is full. End the chapter with this turn: bring the scene to a resting point, then call save_bible with every section that changed and chapter_complete true.")]
        }
    }

    /// A hidden note when the DM's last scene line named a group of people without describing them, which
    /// fills the picture with strangers (DescriptionCheck.sceneNote).
    func pictureNote() -> [DMPart] {
        guard let scene = entries.last(where: { $0.role == .dm })?.parsed?.scene?.scene,
              let note = DescriptionCheck.sceneNote(scene) else { return [] }
        return [.text(note)]
    }

    /// After a turn: tell the host when the chapter is nearly full, and close it at the hard stop (300k tokens).
    /// The turn that crossed it is already shown, saved and narrated, and it went with the "end the chapter
    /// with this turn" note, as every turn past 170k does; if the DM still didn't end the chapter, the app
    /// ends it here and says so. The next chapter starts from the story notes as they are.
    func checkContextSize() {
        guard let used = story.contextTokens, !story.chapterComplete else { return }
        switch context.chapterState(conversationTokens: used) {
        case .full:
            story.chapterComplete = true
            notice = "This chapter's conversation is full, so it ends here. The next chapter carries on from the latest story notes."
        case .wrapUp, .mustEnd:
            if !contextWarned {
                contextWarned = true
                notice = "This chapter is getting long, so the DM will bring it to a close in the next few turns."
            }
        case .ok:
            break
        }
    }

    /// The player characters' visual guide keys.
    var partyKeys: [String] { party.players.map(\.characterKey).filter { !$0.isEmpty } }

    /// The player characters' world entries, which the frozen world always holds in full.
    var partyEntries: [String] {
        party.players.compactMap { WorldWire.characterID(key: $0.characterKey, name: $0.character) }
    }

    /// The world entry a scene line's place means: by its visual guide key, else by the look's name or the word itself.
    private func worldPlace(_ place: String) -> String? {
        if let same = world.entry(place) { return same.id }
        return (visualGuide.entry(place).flatMap { NamePages.entry(for: $0, in: world) } ?? world.find(place))?.id
    }

    /// Full entries for what this move and the latest narration name and the DM doesn't have in full yet
    /// (ContextBuilder.recall, at most 2k tokens). The note is kept with the move, so it's sent once.
    func worldNote(for text: String) -> [DMPart] {
        guard !world.entries.isEmpty else { return [] }
        let recent = messages.filter { $0.role == .dm }.suffix(2).map(\.text)
        let already = ContextBuilder.fullEntries(in: frozenWorld, world: world).union(ContextBuilder.recalled(in: messages))
        guard let note = context.recall([text] + recent.reversed(), world: world, already: already).note else { return [] }
        return [.text(note)]
    }

    /// What goes with every request of a turn and is never kept in the chapter, as one block: the table rules, the
    /// looks now (LookUpkeep.standing) and, when the DM is about to tell a turn, what the last ones had in common.
    func standingBlock(telling: Bool = true) -> [DMPart] {
        let rules = tableRulesNote().compactMap { part -> String? in if case .text(let t) = part { return t }; return nil }
        let scenes = entries.filter { $0.role == .dm }.suffix(2).compactMap { $0.parsed?.scene }
        let focus = scenes.reversed().flatMap { $0.cast + [$0.place].compactMap { $0 } } + partyKeys
        let looks = LookUpkeep.standing(guide: visualGuide, now: storyNow, focus: focus)
        return ContextBuilder.standing(rules + [looks, telling ? directorNote() : nil].compactMap { $0 }).map { [.text($0)] } ?? []
    }

    private func directorNote() -> String? {
        let told = entries.filter { $0.role == .dm && !$0.setup }
        // Someone busy elsewhere in story time is out of the scene on purpose.
        let here = party.present.filter { !$0.character.isEmpty && $0.activity.isEmpty }
        return DirectorNote.note(turns: told.compactMap { entry in entry.parsed.flatMap { DirectorNote.Turn(entry.text, $0) } },
                                 said: entries.filter { $0.role == .player }.suffix(8).map(\.text),
                                 threads: DirectorNote.threads(in: store.bible(for: story)),
                                 players: here.map { DirectorNote.Player(name: $0.character, key: $0.characterKey) },
                                 names: world.entries.flatMap(\.names) + visualGuide.entries.map(\.name))
    }
}

/// The DM's turn as it streams in.
@MainActor
final class LiveTurn: ObservableObject {
    @Published fileprivate(set) var text = ""
}
