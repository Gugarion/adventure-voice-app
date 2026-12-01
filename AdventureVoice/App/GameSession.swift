import Foundation
import SwiftUI
import Combine
import AudioToolbox
import UIKit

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
    }

    @Published private(set) var story: StoryMeta
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var phase: Phase = .idle
    /// The DM's text while it streams. It lives in its own small object so each new word redraws only the
    /// streaming text, not the whole story; `streaming` tells everything else when a turn starts and ends.
    let live = LiveTurn()
    @Published private(set) var streaming = false
    private(set) var liveText: String {
        get { live.text }
        set {
            live.text = newValue
            if streaming == newValue.isEmpty { streaming = !newValue.isEmpty }
            table.storyChanged(); folder.storyChanged(); relay.storyChanged()     // joined phones see it grow
        }
    }
    /// A problem to show. With hands-free on it's also said aloud, since the player may not be looking.
    @Published var error: String? { didSet { if let e = error, e != oldValue, handsFreeActive { narrator.sayBrief(e) } } }
    @Published var draft = ""                                // typed reply box
    @Published var handsFreeActive: Bool { didSet { if settings.handsFree != handsFreeActive { settings.handsFree = handsFreeActive } } }
    @Published private(set) var visualGuide: VisualGuide
    @Published private(set) var illustrations: [Illustration]
    @Published private(set) var illustrating: Set<Int> = []  // DM turns being drawn
    @Published private(set) var voices: [String: VoiceProfile]  // each speaker's voice, by visual guide key
    @Published var notice: String?                           // short voice-engine messages
    @Published private(set) var party: Party                 // the players on this phone (multiplayer from two)
    @Published private(set) var declarations: [UUID: String] = [:]   // encounter mode: this round's moves so far
    @Published var privateScreen: PrivateScreen?             // pass-the-phone screen for one player
    @Published private(set) var turnRunning = false          // a DM turn is on its way (it can be cancelled)
    @Published private(set) var pendingSend: String?         // a spoken reply waiting a moment before it goes
    @Published private(set) var pendingSecondsLeft = 0
    @Published private(set) var listenSoon = false            // automatic listening is about to start
    @Published private(set) var lore: [LoreEntry]             // the glossary of names and terms the player has met
    @Published private(set) var hostNotes: [String]           // the host's changes, going to the DM with the next turn
    /// Every entry that applies here (this story's, its universe's, every story's); the voices use `effective`.
    @Published private(set) var pronunciations: [Pronunciation] { didSet { narrator.pronunciations = Pronunciation.effective(pronunciations) } }
    private var answering: Set<UUID> = []                    // players whose question is being answered now
    private var voiceSetCache: (set: TableVoiceSet, key: Int)?
    private var pendingAction: (() -> Void)?
    private var pendingDraft = ""
    private var pendingTask: Task<Void, Never>?
    private var autoListenTask: Task<Void, Never>?
    private var skipTimer: Task<Void, Never>?
    private var skipAfterTurn = false          // the table voted to skip while the DM was busy
    private var contextWarned = false          // the host was told this chapter is getting long
    private var autoListening = false          // the mic opened by itself after narration
    private var relistened = false             // and already listened again once after hearing nothing

    /// A screen only one player should look at: their private messages, or a secret move.
    struct PrivateScreen: Identifiable, Hashable {
        var playerID: UUID
        var composing = false        // true: they're writing a secret move rather than reading messages
        var id: String { playerID.uuidString + (composing ? "-secret" : "") }
    }

    let narrator = Narrator()
    let listener = Listener()
    let table = TableHost()                                  // other phones in the room, when the host opens the table
    let folder = DropHost(kind: .folder)                     // players on their own time, through a shared folder
    let relay = DropHost(kind: .relay)                       // players live from anywhere, through the host's computer
    private let settings: AppSettings
    private let store = StoryStore.shared
    private var messages: [JSON] = []
    private var system: JSON = .null
    private var turnTask: Task<Void, Never>?
    private var listenerSink: AnyCancellable?
    private var tableSink: AnyCancellable?
    private var foregroundSink: AnyCancellable?

    init(story: StoryMeta, settings: AppSettings) {
        self.story = story
        self.settings = settings
        self.handsFreeActive = settings.handsFree
        self.visualGuide = StoryStore.shared.visualGuide(for: story)
        self.illustrations = StoryStore.shared.illustrations(for: story)
        self.voices = StoryStore.shared.voices(for: story)
        self.party = StoryStore.shared.party(for: story)
        self.lore = StoryStore.shared.lore(for: story)
        self.hostNotes = StoryStore.shared.hostNotes(for: story)
        self.pronunciations = StoryStore.shared.pronunciations(for: story)
        // Names saved with a story before pronunciations had a scope move to its universe, once.
        let moved = "pronunciations.toUniverse.\(story.id.uuidString)"
        if story.universeID != nil, !UserDefaults.standard.bool(forKey: moved) {
            UserDefaults.standard.set(true, forKey: moved)
            if pronunciations.contains(where: { $0.where_ == .story }) {
                pronunciations = pronunciations.map { var p = $0; if p.where_ == .story { p.scope = .universe }; return p }
                StoryStore.shared.savePronunciations(pronunciations, for: story)
            }
        }
        loadChapter()

        narrator.pronunciations = Pronunciation.effective(pronunciations)
        narrator.onFinished = { [weak self] in self?.narrationFinished() }
        narrator.onNotice = { [weak self] text in self?.notice = text }
        narrator.onInterrupted = { [weak self] in
            guard let self else { return }
            if self.phase == .speaking { self.phase = .idle }
            self.cancelAutoListen()
            self.notice = "Narration stopped for a call or a change of headphones. Tap Repeat to hear it again."
        }
        narrator.resolveVoice = { [weak self] key in
            self?.voiceFor(key) ?? VoiceProfile(engine: .apple, voice: "")
        }
        listener.onFinal = { [weak self] heard in self?.handleHeard(heard) }
        listener.onGaveUp = { [weak self] in self?.heardNothing() }
        // Show the live transcript while listening.
        listenerSink = listener.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        table.session = self
        folder.session = self
        relay.session = self
        tableSink = objectWillChange.sink { [weak self] _ in
            self?.table.storyChanged()
            self?.folder.storyChanged()
            self?.relay.storyChanged()
        }
        // Coming back to the app: collect pictures the PC finished meanwhile.
        foregroundSink = NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.collectFinishedPictures() }
    }

    var latestDMTurn: Entry? { entries.last { $0.role == .dm } }
    var awaitingNextChapter: Bool { story.chapterComplete }

    // MARK: Chapter lifecycle

    private var bibleSnapshotURL: URL {
        store.dir(story).appendingPathComponent("chapters/ch\(story.chapter)-bible-at-start.md")
    }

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

    private func loadChapter() {
        messages = store.messages(for: story, chapter: story.chapter)
        let bible = frozen("bible") { store.bible(for: story) }
        let universe: String? = story.universeID == nil ? nil
            : frozen("universe") { store.universeContext(for: story) ?? "" }
        let rules = StoryStore.resource("app-instructions", "md") ?? ""
        system = ClaudeClient.systemBlocks(appRules: rules, framework: store.framework(),
                                           universe: (universe?.isEmpty ?? true) ? nil : universe, bible: bible)
        rebuildEntries()
    }

    /// Called when the play screen opens.
    func start() {
        narrator.voiceIdentifier = settings.voiceID.isEmpty ? nil : settings.voiceID
        narrator.rate = Float(settings.speechRate)
        narrator.narratorProfile = settings.narratorProfile
        narrator.repos = settings.ttsRepos
        if let n = settings.launchNotice { notice = n; settings.launchNotice = nil }
        // Start fetching the neural voices now, so they're ready by the first lines (Apple reads until then).
        for engine in Set([settings.narratorProfile.engine, settings.characterEngine]) where engine.isNeural {
            if let repo = settings.ttsRepos[engine] { narrator.prepareInBackground(engine, repo: repo) }
        }
        listener.silenceTimeout = settings.silenceSeconds
        narrator.readOptions = settings.readOptions
        collectFinishedPictures()
        makeMissingSheets()
        if party.skipVote != nil { updateParty { $0.skipVote = nil } }   // a vote left open when the story closed
        resumeDrops()
        AudioSessionSetup.configure()
        if messages.isEmpty && !story.chapterComplete {
            let note = story.chapter == 1 ? (story.openingNote ?? "") : ""
            post(("Begin Chapter \(story.chapter). " + note).trimmingCharacters(in: .whitespaces))
        } else if let last = latestDMTurn {
            speak(last)
        }
    }

    /// Settings changed from inside the story: pick up the voices, listening and hands-free choices.
    func settingsChanged() {
        narrator.voiceIdentifier = settings.voiceID.isEmpty ? nil : settings.voiceID
        narrator.rate = Float(settings.speechRate)
        narrator.narratorProfile = settings.narratorProfile
        narrator.repos = settings.ttsRepos
        narrator.readOptions = settings.readOptions
        listener.silenceTimeout = settings.silenceSeconds
        if handsFreeActive != settings.handsFree { handsFreeActive = settings.handsFree }
        voiceSetCache = nil
    }

    func stopAll() {
        cancelPendingSend()
        cancelAutoListen()
        turnTask?.cancel()
        narrator.stop()
        listener.stop()
        phase = .idle
    }

    func beginNextChapter() {
        stopAll()
        story.chapter += 1
        story.chapterComplete = false
        story.contextTokens = nil
        store.save(story)
        loadChapter()                 // takes a fresh snapshot of the latest bible
        post("Begin Chapter \(story.chapter)")
    }

    // MARK: Player input

    func choose(_ option: TurnOption) { send("\(option.letter)) \(option.text)") }

    func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        send(text)
    }

    /// Something the player (or, in multiplayer, the player whose turn it is) says or does.
    func send(_ text: String) {
        guard party.isMultiplayer, let p = party.active else { post(text); return }
        if party.mode == .encounter && party.reaction == nil { declare(p.id, text); return }
        post(text, speaker: p, actors: [p.id])
    }

    /// Sends a message to the DM. In multiplayer it goes with a hidden note on who is at the table,
    /// and the speaker's name in front of their words.
    private func post(_ text: String, speaker: PartyPlayer? = nil, actors: [UUID] = [], onFail: (() -> Void)? = nil) {
        guard phase != .thinking else { return }
        cancelPendingSend()
        cancelAutoListen()
        guard !settings.apiKey.isEmpty else { error = "Add your Anthropic API key in Settings first."; return }
        listener.stop()
        narrator.stop()
        error = nil
        let rollbackPoint = messages.count
        let partyBefore = party
        let notesBefore = hostNotes
        // The host's out-of-game changes ride along, hidden, with whatever goes to the DM next.
        let hostBlocks: [JSON] = hostNotes.isEmpty ? [] : [["type": "text", "text": .string(
            "[[host note]] The host of this game, speaking out of game, asks for these changes. Work them into the story from here on where they fit, without mentioning this note: "
            + hostNotes.map { "- " + $0 }.joined(separator: "\n"))]]
        if !hostNotes.isEmpty { hostNotes = []; store.saveHostNotes([], for: story) }
        let noteBlocks = hostBlocks + contextNote()
        if party.isMultiplayer {
            let said = speaker.map { "\($0.label): \(text)" } ?? text
            var blocks: [JSON] = [["type": "text", "text": .string(party.header(speaker: speaker))]]
            blocks += noteBlocks
            blocks.append(["type": "text", "text": .string(said)])
            messages.append(["role": "user", "content": .array(blocks)])
            for id in actors { party.update(id) { $0.turns += 1 } }
            party.notes = []
            party.reaction = nil
            party.ownTimeMoves = [:]
            party.ownTimeSecrets = [:]
            party.ownTimeSkips = []
            saveParty()
        } else if !noteBlocks.isEmpty {
            let blocks: [JSON] = noteBlocks + [["type": "text", "text": .string(text)]]
            messages.append(["role": "user", "content": .array(blocks)])
        } else {
            messages.append(["role": "user", "content": .string(text)])
        }
        rebuildEntries()
        let failed: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.party = partyBefore
            self.saveParty()
            if !notesBefore.isEmpty {
                self.hostNotes = notesBefore + self.hostNotes
                self.store.saveHostNotes(self.hostNotes, for: self.story)
            }
            if let onFail { onFail() } else if !text.hasPrefix("Begin Chapter") && !text.hasPrefix("[[") { self.draft = text }
        }
        turnTask = Task { await runTurn(rollbackTo: rollbackPoint, onFail: failed) }
    }

    private func runTurn(rollbackTo rollback: Int, onFail: @escaping @MainActor () -> Void) async {
        turnRunning = true
        defer { turnRunning = false }
        phase = .thinking
        liveText = ""
        narrator.beginTurn()
        let client = settings.client
        // What the DM's tools may change, so a turn that fails leaves the story exactly as it was.
        let before = takeSnapshot()
        do {
            var rounds = 0
            while true {
                rounds += 1
                let tools = DMTools.tools(multiplayer: party.isMultiplayer)
                let reply = try await client.stream(system: system, messages: messages, tools: tools) { [weak self] delta in
                    guard let self else { return }
                    self.liveText += delta
                    self.narrator.feed(delta)
                    if self.phase == .thinking { self.phase = .speaking }
                }
                try Task.checkCancellation()
                if reply.stopReason == "refusal" {
                    throw DMError(message: "[The story engine declined that turn. Try putting it another way.]")
                }
                if let used = reply.inputTokens { story.contextTokens = used }
                let content = ClaudeClient.blocksToEcho(reply.content)
                messages.append(["role": "assistant", "content": .array(content)])

                let calls = ClaudeClient.toolCalls(in: content)
                if calls.isEmpty { break }
                let truncated = reply.stopReason == "max_tokens"
                let results = calls.map { runTool($0, invalid: reply.invalidToolInputs, truncated: truncated) }
                messages.append(["role": "user", "content": .array(results)])
                store.saveMessages(messages, for: story, chapter: story.chapter)
                if rounds >= 4 { break }
            }
            checkContextSize()
            store.saveMessages(messages, for: story, chapter: story.chapter)
            store.save(story)
            if party.isMultiplayer { party.roundStarted = Date(); saveParty() }
            liveText = ""
            rebuildEntries()
            if phase == .thinking { phase = .speaking }
            narrator.finishTurn()
            if party.isMultiplayer, let body = latestDMTurn?.parsed?.body {
                StayActive.alert(story.title, body.split(separator: "\n").first.map(String.init) ?? body, id: "host-turn")
            }
            if let turn = latestDMTurn, settings.autoIllustrate, settings.backendKind.isAutomatic, turn.parsed?.scene != nil,
               !illustrations.contains(where: { $0.chapter == story.chapter && $0.turn == turn.dmTurn }) {
                illustrate(turn)
            }
        } catch {
            // Undo the half-finished turn so the conversation stays valid, and give the words back.
            // Anything the DM's tools saved during it is put back too.
            restore(before)
            messages = Array(messages.prefix(rollback))
            store.saveMessages(messages, for: story, chapter: story.chapter)
            rebuildEntries()
            liveText = ""
            narrator.stop()
            phase = .idle
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !cancelled { self.error = error.localizedDescription }
            onFail()
        }
    }

    // MARK: Hands-free

    private func narrationFinished() {
        guard phase == .speaking else { return }
        phase = .idle
        prepareLockedVoices()
        if skipAfterTurn { skipNow(); return }
        if offerPrivateScreen() { return }
        if handsFreeActive && !story.chapterComplete { listenAutomatically() }
    }

    /// Opens the mic after a short pause and a tone, so it's clear when it starts hearing the room.
    func listenAutomatically(retry: Bool = false) {
        cancelAutoListen()
        if !retry { relistened = false }
        // Never open the mic by itself while the player is in another app.
        guard UIApplication.shared.applicationState == .active else { return }
        listenSoon = true
        autoListenTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, !Task.isCancelled, self.listenSoon else { return }
            self.listenSoon = false
            guard self.phase == .idle, self.pendingSend == nil, self.privateScreen == nil else { return }
            AudioServicesPlaySystemSound(1113)     // the system's "begin recording" tone
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, self.phase == .idle else { return }
            self.listen(auto: true)
        }
    }

    /// The mic heard nothing: when it opened by itself, listen once more with the tone; then wait for a tap.
    private func heardNothing() {
        if phase == .listening { phase = .idle }
        if autoListening && !relistened && handsFreeActive && phase == .idle {
            relistened = true
            listenAutomatically(retry: true)
        } else {
            relistened = false
        }
    }

    func cancelAutoListen() {
        autoListenTask?.cancel()
        autoListenTask = nil
        listenSoon = false
    }

    func listen(auto: Bool = false) {
        cancelAutoListen()
        autoListening = auto
        if !auto { relistened = false }
        cancelPendingSend()
        narrator.stop()
        Task {
            guard await Listener.requestPermissions() else {
                error = "Allow the microphone and speech recognition in Settings to talk to the story."
                return
            }
            do { try listener.start(); phase = .listening }
            catch { self.error = error.localizedDescription; phase = .idle }
        }
    }

    func stopListening() { cancelAutoListen(); listener.stop(); if phase != .thinking { phase = .idle } }

    /// Throws away what the mic has heard so far. Nothing is sent.
    func cancelListening() { stopListening() }

    /// Cancels the DM's turn that's on its way. The conversation goes back to before it, and the
    /// player's words go back into the text box.
    func cancelTurn() {
        guard turnRunning else { return }
        turnTask?.cancel()
    }

    // MARK: Spoken replies waiting to go

    /// What to do with a reply the mic heard, by the "After I stop talking" setting.
    /// `typed` is what goes in the text box if it's held back.
    private func deliverHeard(_ shown: String, typed: String, _ send: @escaping () -> Void) {
        // Hands-free, the player hears that it went.
        let action = { [weak self] in
            if self?.handsFreeActive == true { self?.narrator.sayBrief("Sending.") }
            send()
        }
        switch settings.sendMode {
        case .now:
            action()
        case .review:
            draft = typed
        case .hold:
            cancelPendingSend()
            pendingSend = shown
            pendingDraft = typed
            pendingAction = action
            let seconds = max(1, Int(settings.sendHoldSeconds.rounded()))
            pendingSecondsLeft = seconds
            pendingTask = Task { [weak self] in
                for left in stride(from: seconds, to: 0, by: -1) {
                    guard let self, !Task.isCancelled else { return }
                    self.pendingSecondsLeft = left
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                guard let self, !Task.isCancelled else { return }
                self.sendPendingNow()
            }
        }
    }

    func sendPendingNow() {
        guard let action = pendingAction else { return }
        clearPending()
        action()
    }

    /// Drops the held reply. Nothing is sent.
    func cancelPendingSend() { clearPending() }

    /// Moves the held reply into the text box to change it.
    func editPendingSend() {
        guard pendingAction != nil else { return }
        draft = pendingDraft
        clearPending()
    }

    private func clearPending() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingAction = nil
        pendingSend = nil
        pendingDraft = ""
        pendingSecondsLeft = 0
    }

    /// Skip the rest of the narration and start listening right away.
    func interrupt() {
        cancelAutoListen()
        narrator.stop()
        phase = .idle
        listen()
    }

    func repeatLast() {
        guard let last = latestDMTurn else { return }
        speak(last)
    }

    private func speak(_ entry: Entry) {
        guard entry.parsed != nil else { return }
        phase = .speaking
        narrator.speakAll(entry.text)          // the raw text keeps the speaker tags; the scene line is skipped
    }

    private func handleHeard(_ heard: String, named: Bool = false) {
        phase = .idle
        relistened = false
        let options = latestDMTurn?.parsed?.options ?? []
        switch VoiceCommand.parse(heard, options: options.map(\.letter), inVote: party.skipVote != nil) {
        case .repeatLast: repeatLast(); return
        case .handsFreeOff: handsFreeActive = false; return
        case .stopReading: narrator.stop(); return
        case .skip: requestSkip(by: party.active?.id); return
        case .vote(let yes):
            if party.skipVote != nil, let id = party.active?.id ?? party.hostID { voteSkip(id, yes) }
            return
        case .nextChapter where awaitingNextChapter:
            beginNextChapter(); return
        case .resolve where party.isMultiplayer && party.mode == .encounter:
            resolveEncounter(); return
        case .ask(let question):
            askAloud(question); return
        case .option(let letter):
            if let o = options.first(where: { $0.letter == letter }) {
                deliverHeard("\(o.letter)) \(o.text)", typed: "\(o.letter)) \(o.text)") { [weak self] in self?.choose(o) }
                return
            }
        default:
            break
        }
        if party.isMultiplayer && !named {
            // "Ana: I open the door", "Ana, B", "this is Ana, ..." switches to that player first.
            if let named = speakerPrefix(heard) {
                setActive(named.0.id)
                handleHeard(named.1, named: true)
                return
            }
        }
        deliverHeard(heard, typed: heard) { [weak self] in self?.send(heard) }
    }

    /// "Ask the DM ..." said aloud: the answer is read out, and nothing changes in the story.
    private func askAloud(_ question: String) {
        let asker = party.isMultiplayer && party.active?.id != party.hostID ? party.active?.id : nil
        narrator.sayBrief("Asking the DM.")
        Task { [weak self] in
            guard let self else { return }
            do {
                let answer = try await self.askDM(question, asker: asker)
                guard self.phase == .idle else { return }
                self.phase = .speaking
                self.narrator.speakAll(answer)          // listens again afterwards when hands-free is on
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: Tools the DM calls

    private func runTool(_ call: JSON, invalid: Set<String>, truncated: Bool) -> JSON {
        let id = call["id"]?.stringValue ?? ""
        let input = call["input"] ?? [:]
        func result(_ text: String, error: Bool = false) -> JSON {
            ["type": "tool_result", "tool_use_id": .string(id), "content": .string(text), "is_error": .bool(error)]
        }
        if truncated || invalid.contains(id) {
            return result("The input was cut off or wasn't valid JSON, so nothing was saved. Send it again in full.", error: true)
        }
        switch call["name"]?.stringValue {
        case "save_bible":
            guard let bible = input["bible_markdown"]?.stringValue, !bible.isEmpty else {
                return result("bible_markdown is missing. Nothing was saved.", error: true)
            }
            let old = store.bible(for: story)
            if old.count > 2000 && bible.count < old.count * 2 / 5 {
                return result("This bible is much shorter than the saved one (\(bible.count) vs \(old.count) characters), so it looks partial. Nothing was saved. Send the complete bible, every section.", error: true)
            }
            store.saveBible(bible, for: story)
            if input["chapter_complete"]?.boolValue == true { story.chapterComplete = true }
            if let summary = input["universe_summary"]?.stringValue, !summary.isEmpty { story.universeSummary = summary }
            if let title = input["title"]?.stringValue?.trimmingCharacters(in: .whitespaces), !title.isEmpty, story.title == "New adventure" { story.title = title }
            store.save(story)
            return result("Saved (\(bible.count) characters).")

        case "save_visual_guide":
            guard let style = input["style"]?.stringValue, let raw = input["entries"]?.arrayValue else {
                return result("style and entries are required. Nothing was saved.", error: true)
            }
            var guide = VisualGuide(style: style)
            for e in raw {
                guard let key = e["key"]?.stringValue?.lowercased(), let look = e["look"]?.stringValue else { continue }
                let voice = e["voice"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? visualGuide.entry(key)?.voice
                let old = visualGuide.entry(key)
                guide.entries.append(VisualEntry(
                    key: key, kind: e["kind"]?.stringValue ?? "object", name: e["name"]?.stringValue ?? key, look: look,
                    referenceImage: old?.referenceImage, voice: voice, sheet: old?.sheet))
                // A drawn sheet of an old look would pull scenes back to it, so draw a new one.
                if old?.sheet == true, old?.look != look { sheetsTried.remove(key); staleSheets.insert(key) }
            }
            visualGuide = guide
            store.saveVisualGuide(guide, for: story)
            makeMissingSheets()
            return result("Saved \(guide.entries.count) entries.")

        case "save_universe_bible":
            guard let u = store.universe(story.universeID) else {
                return result("This story isn't part of a universe, so there's no universe bible to save.", error: true)
            }
            guard let text = input["universe_markdown"]?.stringValue, !text.isEmpty else {
                return result("universe_markdown is missing. Nothing was saved.", error: true)
            }
            let old = store.universeBible(u)
            if old.count > 2000 && text.count < old.count * 2 / 5 {
                return result("This universe bible is much shorter than the saved one, so it looks partial. Nothing was saved. Send the complete document.", error: true)
            }
            store.saveUniverseBible(text, for: u)
            return result("Saved (\(text.count) characters).")

        case "update_party":
            return result(updateParty(input), error: false)

        case "private_beat":
            guard party.isMultiplayer else { return result("This story has one player, so there's nobody to keep it private from. Put it in the narration.", error: true) }
            guard let name = input["player"]?.stringValue, let p = party.find(name) else {
                return result("No player by that name. The players are: \(party.players.map(\.name).joined(separator: ", ")).", error: true)
            }
            guard let text = input["text"]?.stringValue, !text.isEmpty else { return result("text is missing.", error: true) }
            let options = (input["options"]?.arrayValue ?? []).compactMap(\.stringValue).prefix(3)
            party.update(p.id) { $0.inbox.append(PrivateBeat(text: text, options: Array(options))) }
            saveParty()
            return result(p.present
                ? "Delivered privately to \(p.name), on their own phone or a pass-the-phone screen after this turn is read out."
                : "\(p.name) is away, so it waits until they're back.")

        case "save_lore":
            guard let raw = input["entries"]?.arrayValue else { return result("entries is missing. Nothing was saved.", error: true) }
            var saved = 0
            for e in raw {
                guard let term = e["term"]?.stringValue?.trimmingCharacters(in: .whitespaces), !term.isEmpty,
                      let text = e["description"]?.stringValue, !text.isEmpty else { continue }
                let aliases = (e["aliases"]?.arrayValue ?? []).compactMap(\.stringValue).filter { !$0.isEmpty }
                let key = e["key"]?.stringValue?.lowercased()
                keepLore(term: term, description: text, aliases: aliases.isEmpty ? nil : aliases,
                         key: key.flatMap { visualGuide.entry($0) != nil ? $0 : nil })
                saved += 1
            }
            return result("Saved \(saved) lore entries.")

        case "save_pronunciations":
            guard let raw = input["entries"]?.arrayValue else { return result("entries is missing. Nothing was saved.", error: true) }
            var saved = 0
            for e in raw {
                guard let term = e["term"]?.stringValue?.trimmingCharacters(in: .whitespaces), !term.isEmpty,
                      let sounds = e["sounds_like"]?.stringValue?.trimmingCharacters(in: .whitespaces), !sounds.isEmpty else { continue }
                let ipa = e["ipa"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
                // Invented names belong to the universe when there is one; ordinary words can go everywhere.
                var scope = Pronunciation.Scope(rawValue: e["scope"]?.stringValue ?? "") ?? (story.universeID != nil ? .universe : .story)
                if scope == .universe && story.universeID == nil { scope = .story }
                if let i = pronunciations.firstIndex(where: { $0.term == term && $0.where_ == scope }) {
                    pronunciations[i].sounds = sounds
                    if ipa != nil { pronunciations[i].ipa = ipa }
                } else {
                    pronunciations.append(Pronunciation(term: term, sounds: sounds, ipa: ipa, scope: scope))
                }
                saved += 1
            }
            store.savePronunciations(pronunciations, for: story)
            return result("Saved \(saved) pronunciations.")

        case "save_framework_note":
            guard let note = input["note"]?.stringValue, !note.isEmpty else { return result("note is missing.", error: true) }
            store.addFrameworkNote(note)
            return result("Recorded. It applies from the next chapter, and you should follow it from now on.")

        default:
            return result("Unknown tool.", error: true)
        }
    }

    // MARK: Character voices

    /// The voice for a speaker tag. A new character is cast automatically from the DM's voice description
    /// and saved, so they sound the same from then on. The player can change it in Character voices.
    func voiceFor(_ key: String) -> VoiceProfile {
        if let v = voices[key] { return v }
        let entry = visualGuide.entry(key)
        let description = entry?.voice ?? ""
        var used = Set(voices.values.map(\.voice))
        used.insert(settings.narratorProfile.voice)
        let profile = VoiceCatalog.cast(key: key, description: description,
                                        engine: settings.characterEngine, avoid: used)
        voices[key] = profile
        store.saveVoices(voices, for: story)
        return profile
    }

    /// Between turns, locks the Qwen3 voices this story uses that aren't locked yet (see VoiceAnchors),
    /// so their next lines already sound like they always will.
    func prepareLockedVoices() {
        guard UIApplication.shared.applicationState != .background else { return }   // no GPU in the background
        guard VoiceAnchors.enabled, let q = settings.ttsRepos[.qwen3], let c = settings.ttsRepos[.custom],
              TTSHost.wasDownloaded(q), !TTSHost.isDisabled(.qwen3), !TTSHost.isDisabled(.custom) else { return }
        var sources = voices.values.filter { $0.engine == .qwen3 }
        if settings.narratorProfile.engine == .qwen3 { sources.append(settings.narratorProfile) }
        let todo = sources.filter { !VoiceAnchors.exists($0) }
        guard !todo.isEmpty else { return }
        Task {
            let made = await TTSHost.shared.ensureAnchors(todo, qwenRepo: q, cloneRepo: c)
            if made > 0 { notice = made == 1 ? "Locked a Qwen3 voice so it sounds the same every line." : "Locked \(made) Qwen3 voices so they sound the same every line." }
        }
    }

    func setVoice(_ profile: VoiceProfile, for key: String) {
        voices[key] = profile
        store.saveVoices(voices, for: story)
    }

    /// Recasts a character from their description (after they were edited or the engine changed).
    func recast(_ key: String, engine: TTSEngine) {
        voices[key] = nil
        let entry = visualGuide.entry(key)
        let used = Set(voices.values.map(\.voice)).union([settings.narratorProfile.voice])
        setVoice(VoiceCatalog.cast(key: key, description: entry?.voice ?? "", engine: engine, avoid: used), for: key)
    }

    struct Speaker: Identifiable { var key: String; var name: String; var description: String?; var id: String { key } }

    /// Everyone who has a voice or could speak: voiced speakers first, then other characters in the guide.
    var speakers: [Speaker] {
        var out: [Speaker] = voices.keys.sorted().map { k in
            let e = visualGuide.entry(k)
            return Speaker(key: k, name: e?.name ?? k.capitalized, description: e?.voice)
        }
        for e in visualGuide.entries where e.kind == "character" && voices[e.key] == nil {
            out.append(Speaker(key: e.key, name: e.name, description: e.voice))
        }
        return out
    }

    func previewVoice(_ profile: VoiceProfile, name: String) {
        listener.stop()
        if phase == .speaking { phase = .idle }    // a preview shouldn't start hands-free listening afterwards
        narrator.repos = settings.ttsRepos
        narrator.preview("This is how \(name) sounds. Are you ready to go?", profile: profile)
    }

    // MARK: Illustrations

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

    func illustrate(_ entry: Entry) {
        guard let turn = entry.dmTurn, let scene = entry.parsed?.scene else { return }
        let chapter = story.chapter
        switch settings.backendKind {
        case .off:
            return
        case .apple:
            let prompt = scenePrompt(scene, turn: turn)
            let refFile = sceneEntries(scene).compactMap(\.referenceImage).first
            appleSheet = AppleSheetRequest(chapter: chapter, turn: turn, scene: scene, concepts: prompt.conceptTexts,
                                           referenceURL: refFile.map { store.imageURL($0, story: story) })
            return
        case .web, .comfyUI:
            break
        }
        guard settings.backend != nil else {
            error = "Add your PC's address in Settings > Illustrations first."
            return
        }
        queueScene(chapter: chapter, turn: turn, scene: scene)
    }

    /// The visual guide entries in view: the cast in the DM's order (most important first), then the place.
    private func sceneEntries(_ scene: SceneLine) -> [VisualEntry] {
        (scene.cast + [scene.place].compactMap { $0 }).compactMap { visualGuide.entry($0) }
    }

    /// Built when the picture is about to be painted, so it uses any reference sheet finished since.
    private func scenePrompt(_ scene: SceneLine, turn: Int) -> ImagePrompt {
        let inView = sceneEntries(scene)
        // A stable seed per story keeps the web generator's look steady; each re-illustrate nudges it.
        let storySeed = story.id.uuidString.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 900_000_000 }
        let attempt = pictures(chapter: story.chapter, turn: turn).count
        var prompt = ImagePrompt(scene: scene.scene, style: visualGuide.style,
                                 looks: inView.map { ($0.name, $0.look) },
                                 references: [], seed: storySeed + attempt + 1)
        for e in inView where prompt.references.count < 3 {
            guard let file = e.referenceImage, let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) else { continue }
            prompt.references.append(image)
            prompt.referenceLooks.append((e.name, e.look))
        }
        return prompt
    }

    // MARK: Painting queue
    //
    // Pictures from the PC take a minute or two each. Every request is kept (nothing is replaced) and saved
    // with the story, so the story goes on and pictures fill in as they finish, even after the app was
    // closed or in the background. With the PC, jobs go straight into ComfyUI's own queue, which paints them
    // in order; a scene only waits for reference sheets of its cast that are still being drawn.

    @Published private(set) var artJobs: [PendingArt] = []     // requested and not in yet, in order
    private var artTasks: [UUID: Task<Void, Never>] = [:]      // jobs being sent to the PC or waited on
    private var stalled: Set<UUID> = []                       // lost touch with the PC; tried again on return
    private var sheetsTried: Set<String> = []          // drawn automatically once per session at most
    private var staleSheets: Set<String> = []          // sheets of a look that has since changed
    @Published private(set) var paintingSheets: Set<String> = []
    @Published private(set) var wakingPC = false           // the PC helper is starting ComfyUI
    /// Pictures already turned into JPEGs for other phones at the table, by picture id.
    var jpegCache: [String: Data] = [:] { didSet { if jpegCache.count > 40 { jpegCache = [:] } } }

    var canMakeSheets: Bool { settings.usesReferenceSheets }
    private var onPC: Bool { settings.backendKind == .comfyUI }
    private var pendingURL: URL { store.dir(story).appendingPathComponent("pending-pictures.json") }

    private func queueScene(chapter: Int, turn: Int, scene: SceneLine) {
        addArt(PendingArt(chapter: chapter, turn: turn, scene: scene.scene, cast: scene.cast, place: scene.place))
    }

    private func queueSheet(_ key: String) {
        guard !artJobs.contains(where: { $0.key == key && $0.promptID == nil }) else { return }
        // Sheets go before scenes that haven't gone to the PC yet, so those scenes can use them.
        let job = PendingArt(key: key, look: visualGuide.entry(key)?.look)
        let at = artJobs.firstIndex { $0.key == nil && $0.promptID == nil && artTasks[$0.id] == nil } ?? artJobs.endIndex
        artJobs.insert(job, at: at)
        artChanged()
    }

    private func addArt(_ job: PendingArt) {
        artJobs.append(job)
        artChanged()
    }

    /// Saves the list, updates what the story shows as painting, and starts whatever can start.
    private func artChanged() {
        if artJobs.isEmpty { try? FileManager.default.removeItem(at: pendingURL) }
        else if let d = try? JSONEncoder().encode(artJobs) { try? d.write(to: pendingURL, options: .atomic) }
        illustrating = Set(artJobs.filter { $0.chapter == story.chapter }.compactMap(\.turn))
        paintingSheets = Set(artJobs.compactMap(\.key))
        if onPC, !artJobs.isEmpty { Task { await PCHelper.touch("comfy", near: settings.comfyBaseURL) } }
        pumpArt()
    }

    /// Loads pictures still owed from earlier and checks on them (story opened, or back in the app).
    func collectFinishedPictures() {
        if artJobs.isEmpty, let d = try? Data(contentsOf: pendingURL),
           let saved = try? JSONDecoder().decode([PendingArt].self, from: d) {
            artJobs = saved.filter { Date().timeIntervalSince($0.created) < 86_400 }
        }
        stalled = []
        artChanged()
    }

    private func pumpArt() {
        let limit = onPC ? 8 : 1                     // the web generator gets one at a time
        let sheetKeys = Set(artJobs.compactMap(\.key))
        for job in artJobs where artTasks[job.id] == nil && !stalled.contains(job.id) {
            guard artTasks.count < limit else { return }
            // A scene that hasn't gone yet waits for the sheets of anyone in it.
            if job.key == nil, job.promptID == nil,
               !sheetKeys.isDisjoint(with: (job.cast ?? []) + [job.place].compactMap { $0 }) { continue }
            let id = job.id
            artTasks[id] = Task { [weak self] in
                await self?.runArt(job)
                self?.artTasks[id] = nil
                self?.pumpArt()
            }
        }
    }

    private func runArt(_ job: PendingArt) async {
        guard let backend = settings.backend else { return }
        do {
            if let promptID = job.promptID {
                // Sent to the PC earlier: collect it.
                if let image = await collect(promptID, tag: job.tag) {
                    attach(image, to: job, by: "PC")
                    if Date().timeIntervalSince(job.created) > 120 { notice = "A picture your PC finished is in the story now." }
                } else {
                    finishArt(job.id)            // the PC no longer has it
                }
                return
            }
            var prompt: ImagePrompt
            if let loreID = job.lore {
                guard let l = lore.first(where: { $0.id == loreID }) else { finishArt(job.id); return }
                prompt = lorePrompt(l)
            } else if let key = job.key {
                guard canMakeSheets, let e = visualGuide.entry(key) else { finishArt(job.id); return }
                prompt = ImagePrompt(scene: e.name, style: visualGuide.style, looks: [(e.name, e.look)], references: [], seed: 0,
                                     kind: e.kind == "character" ? .characterSheet : .placeSheet)
            } else {
                prompt = scenePrompt(SceneLine(scene: job.scene ?? "", cast: job.cast ?? [], place: job.place), turn: job.turn ?? 0)
            }
            prompt.jobTag = job.tag
            let jobID = job.id
            prompt.onQueued = { [weak self] promptID in
                Task { @MainActor in self?.sentToPC(jobID, promptID: promptID) }
            }
            let (image, by) = try await draw(prompt, with: backend, fallback: job.key == nil)
            attach(image, to: job, by: by)
        } catch {
            let sent = artJobs.first { $0.id == job.id }?.promptID != nil
            if sent && Self.isConnectionError(error) {
                stalled.insert(job.id)             // the PC has it: collect it when the app comes back
            } else {
                finishArt(job.id)
                report(error, what: job.lore != nil ? "that lore picture" : job.key == nil ? "that scene" : "a reference sheet")
            }
        }
    }

    /// Waits for a job the PC already has: from its history while ComfyUI runs, or from its output folder
    /// through the PC helper after ComfyUI was stopped. nil when the PC has lost it.
    private func collect(_ promptID: String, tag: String) async -> CGImage? {
        guard let url = settings.comfyBaseURL else { return nil }
        if let image = await PCHelper.picture(tagged: tag, near: url) { return image }
        let comfy = ComfyClient(baseURL: url)
        do {
            switch try await comfy.check(promptID) {
            case .done(let image): return image
            case .gone: return nil
            case .waiting: return try await comfy.wait(for: promptID)
            }
        } catch {
            if Self.isConnectionError(error) { return await PCHelper.picture(tagged: tag, near: url) }
            return nil
        }
    }

    private func sentToPC(_ id: UUID, promptID: String) {
        guard let i = artJobs.firstIndex(where: { $0.id == id }) else { return }
        artJobs[i].promptID = promptID
        if let d = try? JSONEncoder().encode(artJobs) { try? d.write(to: pendingURL, options: .atomic) }
    }

    private func attach(_ image: CGImage, to job: PendingArt, by: String) {
        defer { finishArt(job.id) }
        if let loreID = job.lore {
            do { try keepLorePicture(image, for: loreID) }
            catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
        } else if let key = job.key {
            do { try keepSheet(image, key: key, look: job.look ?? visualGuide.entry(key)?.look ?? "") }
            catch { self.error = "Couldn't save that reference sheet: \(error.localizedDescription)" }
        } else if let chapter = job.chapter, let turn = job.turn {
            let scene = SceneLine(scene: job.scene ?? "", cast: job.cast ?? [], place: job.place)
            do { try keepPicture(image, chapter: chapter, turn: turn, scene: scene, backend: by) }
            catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
        }
    }

    private func finishArt(_ id: UUID) {
        artJobs.removeAll { $0.id == id }
        stalled.remove(id)
        artChanged()
    }

    /// Takes a picture off the list, and off the PC's queue if it's there.
    func cancelArt(_ job: PendingArt) {
        artTasks.removeValue(forKey: job.id)?.cancel()
        if let promptID = job.promptID, let url = settings.comfyBaseURL {
            Task { await ComfyClient(baseURL: url).cancel(promptID) }
        }
        finishArt(job.id)
    }

    /// What a scene shows while its picture is on the way.
    func paintStatus(chapter: Int, turn: Int) -> String {
        if wakingPC { return "Waking your PC..." }
        guard let i = artJobs.firstIndex(where: { $0.chapter == chapter && $0.turn == turn }) else { return "Painting the scene..." }
        if !onPC || i == 0 { return "Painting the scene..." }
        return "Queued (\(Self.ordinal(i + 1)))"
    }

    nonisolated static func ordinal(_ n: Int) -> String {
        let tens = n % 100
        let suffix = (11...13).contains(tens) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        return "\(n)\(suffix)"
    }

    private func draw(_ p: ImagePrompt, with backend: ImageBackend, fallback: Bool) async throws -> (CGImage, String) {
        do {
            if onPC {
                let up = await PCHelper.wake("comfy", near: settings.comfyBaseURL) { [weak self] in self?.wakingPC = true }
                wakingPC = false
                // The helper couldn't start ComfyUI: handled like a PC that's off.
                guard up else { throw URLError(.cannotConnectToHost) }
            }
            return (try await backend.generate(p), backend.name)
        } catch let e as URLError where Self.unreachable(e) && fallback && onPC && settings.comfyFallbackWeb {
            let web = PollinationsBackend()
            return (try await web.generate(p), web.name)
        }
    }

    private static func isConnectionError(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError).map(unreachable) == true
    }

    private static func unreachable(_ e: URLError) -> Bool {
        let codes: [URLError.Code] = [.cannotConnectToHost, .cannotFindHost, .timedOut, .notConnectedToInternet,
                                      .networkConnectionLost, .dnsLookupFailed, .secureConnectionFailed]
        return codes.contains(e.code)
    }

    private func report(_ error: Error, what: String) {
        if error is CancellationError { return }
        if let e = error as? URLError, Self.unreachable(e) {
            notice = "Your PC isn't reachable, so \(what) wasn't painted."
        } else {
            self.error = "Couldn't paint \(what): \(error.localizedDescription)"
        }
    }

    // MARK: Pictures on the PC

    var picturesFromPC: Bool { onPC && settings.comfyBaseURL != nil }

    func pcPictures() async -> [PCHelper.PCPicture] { await PCHelper.pictures(near: settings.comfyBaseURL) }

    func pcPictureURL(_ name: String) -> URL? { PCHelper.pictureURL(name, near: settings.comfyBaseURL) }

    /// Puts a picture from the PC's output folder on a scene.
    func attachPCPicture(_ name: String, to entry: Entry) async {
        guard let turn = entry.dmTurn, let scene = entry.parsed?.scene else { return }
        guard let image = await PCHelper.picture(name, near: settings.comfyBaseURL) else {
            error = "Couldn't get that picture from your PC."
            return
        }
        do { try keepPicture(image, chapter: story.chapter, turn: turn, scene: scene, backend: "PC") }
        catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
    }

    /// Draws a reference sheet for a character, place or vehicle (again, if it has one).
    func makeSheet(for key: String) {
        guard canMakeSheets, visualGuide.entry(key) != nil else { return }
        queueSheet(key)
    }

    /// Characters without a reference picture get a sheet, once, when the PC draws the pictures.
    private func makeMissingSheets() {
        guard canMakeSheets, settings.autoSheets else { return }
        for e in visualGuide.entries where e.kind == "character" && (e.referenceImage == nil || staleSheets.contains(e.key))
            && !sheetsTried.contains(e.key) {
            sheetsTried.insert(e.key)
            makeSheet(for: e.key)
        }
    }

    private func keepSheet(_ image: CGImage, key: String, look: String) throws {
        guard let png = ImageFiles.png(image) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = "sheet-\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        if let old = visualGuide.entries[i].referenceImage, old.hasPrefix("sheet-") {
            try? FileManager.default.removeItem(at: store.imageURL(old, story: story))
        }
        visualGuide.entries[i].referenceImage = file
        visualGuide.entries[i].sheet = true
        if visualGuide.entries[i].look == look { staleSheets.remove(key) }
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// Called when Apple's Image Playground sheet hands back a picture.
    func appleSheetFinished(_ request: AppleSheetRequest, imageURL: URL) {
        appleSheet = nil
        guard let image = ImageFiles.cgImage(at: imageURL) else {
            error = "Couldn't read the picture from Image Playground."
            return
        }
        do { try keepPicture(image, chapter: request.chapter, turn: request.turn, scene: request.scene, backend: "Apple") }
        catch { self.error = "Couldn't save that picture: \(error.localizedDescription)" }
    }

    private func keepPicture(_ image: CGImage, chapter: Int, turn: Int, scene: SceneLine, backend: String) throws {
        guard let png = ImageFiles.png(image) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = "\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        for i in illustrations.indices where illustrations[i].chapter == chapter && illustrations[i].turn == turn {
            illustrations[i].chosen = false
        }
        illustrations.append(Illustration(chapter: chapter, turn: turn, scene: scene.scene, cast: scene.cast,
                                          place: scene.place, file: file, backend: backend, chosen: true))
        store.saveIllustrations(illustrations, for: story)
    }

    func pictures(chapter: Int, turn: Int) -> [Illustration] {
        illustrations.filter { $0.chapter == chapter && $0.turn == turn }
    }

    func choose(_ picture: Illustration) {
        for i in illustrations.indices where illustrations[i].chapter == picture.chapter && illustrations[i].turn == picture.turn {
            illustrations[i].chosen = (illustrations[i].id == picture.id)
        }
        store.saveIllustrations(illustrations, for: story)
    }

    /// Makes a picture the reference for a character, place or vehicle, so later scenes match it.
    func useAsReference(_ picture: Illustration, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        visualGuide.entries[i].referenceImage = picture.file
        visualGuide.entries[i].sheet = false
        staleSheets.remove(key)
        store.saveVisualGuide(visualGuide, for: story)
    }

    func updateLook(key: String, look: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        visualGuide.entries[i].look = look
        store.saveVisualGuide(visualGuide, for: story)
    }

    func imageURL(_ p: Illustration) -> URL { store.imageURL(p.file, story: story) }
    func imageURL(file: String) -> URL { store.imageURL(file, story: story) }

    // MARK: Display

    private func rebuildEntries() {
        var out: [Entry] = []
        var dmTurn = 0
        for m in messages {
            let role = m["role"]?.stringValue
            var text = ""
            if let s = m["content"]?.stringValue { text = s }
            else if let blocks = m["content"]?.arrayValue {
                text = blocks.filter { $0["type"]?.stringValue == "text" }
                    .compactMap { $0["text"]?.stringValue }
                    .filter { !$0.hasPrefix("[[party]]") && !$0.hasPrefix("[[host note]]") && !$0.hasPrefix("[[app]]") }   // hidden notes
                    .joined(separator: "\n")
            }
            if role == "user" {
                text = Self.publicView(of: text)
                if !text.isEmpty { out.append(Entry(id: out.count, role: .player, text: text)) }
            } else if role == "assistant", !text.isEmpty {
                if let last = out.last, last.role == .dm {       // same DM turn, split by a tool call
                    let merged = last.text + "\n" + text
                    out[out.count - 1].text = merged
                    out[out.count - 1].parsed = TurnParser.parse(merged)
                } else {
                    out.append(Entry(id: out.count, role: .dm, text: text, parsed: TurnParser.parse(text), dmTurn: dmTurn))
                    dmTurn += 1
                }
            }
        }
        entries = out
    }
}

struct DMError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

// MARK: Multiplayer (several players sharing this phone)

extension GameSession {
    private func saveParty() { store.saveParty(party, for: story) }

    var isBusy: Bool { phase == .thinking }

    /// Changes the party from other files (the setter is private to keep every change saved).
    func updateParty(_ change: (inout Party) -> Void) {
        change(&party)
        saveParty()
    }

    /// Sends the moves that players on their own time made this round (they ride along in the table note).
    func sendOwnTimeRound(actors: [UUID]) {
        post("The players on their own time have moved.", actors: actors)
    }

    /// A move from a player on their own phone. Returns false if the DM is busy and it wasn't taken.
    @discardableResult
    func act(as id: UUID, _ text: String) -> Bool {
        guard let p = party.player(id) else { return false }
        if party.mode == .encounter && party.reaction == nil { declare(id, text); return true }
        guard !isBusy else { return false }
        post(text, speaker: p, actors: [id])
        return true
    }

    func setActive(_ id: UUID) {
        party.activeID = id
        saveParty()
    }

    // MARK: Players

    func addPlayer(_ p: PartyPlayer) {
        let wasEmpty = party.players.isEmpty
        party.players.append(p)
        if !wasEmpty {
            if party.players.count == 2, let host = party.players.first {
                party.notes.append("This story is now multiplayer. \(host.name) has been playing so far. Record who plays which character with update_party.")
            }
            party.notes.append("\(p.name) just joined the table. Before their first scene, run a short session zero for them in [brackets]: who their character is, how they fit into the story, how they like to play, and anything to leave out. Then record their character and profile with update_party.")
        }
        if party.activeID == nil { party.activeID = p.id }
        saveParty()
    }

    /// The story's player character: their name from the bible and, if they have one, their visual guide key.
    var mainCharacter: (name: String, key: String)? {
        guard let name = StoryStore.mainCharacter(in: store.bible(for: story)) else { return nil }
        let first = name.split(separator: " ").first.map(String.init)?.lowercased() ?? ""
        let entry = visualGuide.entries.first { $0.kind == "character" && ($0.name.lowercased() == name.lowercased() || $0.key == first) }
        return (entry?.name ?? name, entry?.key ?? "")
    }

    static var hostName: String {
        get { UserDefaults.standard.string(forKey: "table.hostName") ?? "Me" }
        set { UserDefaults.standard.set(newValue, forKey: "table.hostName") }
    }

    /// A story with no party yet starts with the host (this phone) playing the main character.
    func ensureHost() {
        guard party.players.isEmpty else { return }
        let main = mainCharacter
        party.players = [PartyPlayer(name: Self.hostName, character: main?.name ?? "", characterKey: main?.key ?? "")]
        party.activeID = party.players.first?.id
        saveParty()
    }

    /// "This is me": that player plays the main character and becomes the host.
    func makeHost(_ id: UUID, withMainCharacter: Bool) {
        guard let i = party.players.firstIndex(where: { $0.id == id }) else { return }
        var p = party.players.remove(at: i)
        if withMainCharacter {
            let main = mainCharacter
            for j in party.players.indices where party.players[j].character == main?.name {
                party.players[j].character = ""
                party.players[j].characterKey = ""
            }
            p.character = main?.name ?? p.character
            p.characterKey = main?.key ?? p.characterKey
            party.notes.append("\(p.name) plays \(p.character.isEmpty ? "the story's main character" : p.character), the character played so far.")
        }
        party.players.insert(p, at: 0)
        if party.isMultiplayer { party.notes.append("\(p.name)'s phone is the host.") }
        Self.hostName = p.name
        saveParty()
    }

    /// The host wasn't in the list yet: add them, playing the main character, at the top.
    func addHost(named name: String) {
        let main = mainCharacter
        for j in party.players.indices where party.players[j].character == main?.name {
            party.players[j].character = ""
            party.players[j].characterKey = ""
        }
        let p = PartyPlayer(name: name, character: main?.name ?? "", characterKey: main?.key ?? "")
        party.players.insert(p, at: 0)
        if party.isMultiplayer {
            party.notes.append("\(name) plays \(p.character.isEmpty ? "the story's main character" : p.character), the character played so far, from the host phone. Anyone else who was listed as playing that character needs a character of their own.")
        }
        if party.activeID == nil { party.activeID = p.id }
        Self.hostName = name
        saveParty()
    }

    func updatePlayer(_ p: PartyPlayer) {
        if p.id == party.hostID, !p.name.isEmpty { Self.hostName = p.name }
        party.update(p.id) { $0 = p }
        saveParty()
    }

    func removePlayer(_ id: UUID) {
        guard let p = party.player(id) else { return }
        party.players.removeAll { $0.id == id }
        if party.activeID == id { party.activeID = party.present.first?.id }
        if party.isMultiplayer {
            party.notes.append("\(p.name) has left the game for good. Write \(p.character.isEmpty ? "their character" : p.character) out gently, or keep them as a background character the DM plays.")
        }
        declarations[id] = nil
        saveParty()
    }

    func setPresent(_ id: UUID, _ present: Bool) {
        guard let p = party.player(id), p.present != present else { return }
        party.update(id) { $0.present = present }
        party.notes.append(present
            ? "\(p.name) is back. Catch them up in a sentence or two, then bring up anything held for them."
            : "\(p.name) stepped away. Keep their character with the group on autopilot.")
        if !present {
            declarations[id] = nil
            if party.activeID == id { party.activeID = party.present.first?.id }
        }
        saveParty()
    }

    func setMode(_ mode: Party.Mode) {
        guard party.mode != mode else { return }
        party.mode = mode
        party.notes.append("The table switched to \(mode.rawValue) mode.")
        if mode != .encounter { declarations = [:] }
        saveParty()
    }

    func setCeiling(_ dial: ContentDial, _ level: Int?) {
        party.ceiling[dial.rawValue] = level
        saveParty()
    }

    // MARK: Encounter mode

    /// Records one player's move this round, then moves on to the next player, or resolves once everyone is in.
    func declare(_ id: UUID, _ text: String) {
        declarations[id] = text
        if let next = party.present.first(where: { declarations[$0.id] == nil }) {
            party.activeID = next.id
            saveParty()
            if handsFreeActive { cue("\(next.name), what do you do?") }
        } else {
            resolveEncounter()
        }
    }

    func undeclare(_ id: UUID) { declarations[id] = nil }

    /// Sends this round's moves together, even if not everyone has declared.
    func resolveEncounter() {
        guard !declarations.isEmpty, phase != .thinking else { return }
        let moves = declarations
        let lines = party.players.compactMap { p in moves[p.id].map { "\(p.label): \($0)" } }
        let missing = party.present.filter { moves[$0.id] == nil }.map(\.name)
        var text = "Moves this round:\n" + lines.joined(separator: "\n")
        if !missing.isEmpty { text += "\n(\(missing.joined(separator: ", ")) held back this round.)" }
        declarations = [:]
        party.activeID = party.present.first?.id
        post(text, actors: Array(moves.keys), onFail: { [weak self] in self?.declarations = moves })
    }

    // MARK: Reaction beats

    static let reactionAnswers = ["goes along", "objects", "wants to do something else"]

    func react(_ id: UUID, _ answer: String) {
        guard var r = party.reaction else { return }
        r.answers[id.uuidString] = answer
        party.reaction = r
        if answer == Self.reactionAnswers[2] {
            // They'll say what instead; their next message carries everyone's reactions.
            party.activeID = id
            saveParty()
            return
        }
        saveParty()
        let waiting = r.players.filter { pid in
            r.answers[pid.uuidString] == nil && (party.player(pid)?.present ?? false)
        }
        if waiting.isEmpty && !r.answers.values.contains(Self.reactionAnswers[2]) {
            post("Everyone has reacted.")
        }
    }

    // MARK: Skip and secrets

    /// Asks to move past a moment. Alone, or with only one person here live, it skips right away.
    /// Otherwise the players who are here vote, and who asked stays hidden.
    func requestSkip(by id: UUID?) {
        let voters = party.present.map(\.id)
        guard party.isMultiplayer, voters.count > 1 else { skipNow(); return }
        if party.skipVote != nil {
            if let id { voteSkip(id, true) }
            return
        }
        var vote = SkipVote(voters: voters)
        if let id, voters.contains(id) { vote.votes[id.uuidString] = true }
        updateParty { $0.skipVote = vote }
        skipTimer?.cancel()
        skipTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(SkipVote.seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.settleSkipVote(timeUp: true)
        }
        settleSkipVote(timeUp: false)
    }

    func voteSkip(_ id: UUID, _ yes: Bool) {
        guard var v = party.skipVote, v.voters.contains(id) else { return }
        v.votes[id.uuidString] = yes
        updateParty { $0.skipVote = v }
        settleSkipVote(timeUp: false)
    }

    /// Decides the vote once enough players have answered or the time is up.
    func settleSkipVote(timeUp: Bool) {
        guard let v = party.skipVote else { return }
        // A player who left stops counting, so the vote never waits on someone who isn't here.
        let here = Set(party.present.map(\.id))
        var vote = v
        vote.voters = v.voters.filter { here.contains($0) }
        let keep = Set(vote.voters.map(\.uuidString))
        vote.votes = v.votes.filter { entry in keep.contains(entry.key) }
        guard let skip = vote.outcome(timeUp: timeUp || vote.ends <= Date()) else {
            if vote != v { updateParty { $0.skipVote = vote } }
            return
        }
        skipTimer?.cancel()
        skipTimer = nil
        updateParty { $0.skipVote = nil }
        guard skip else { notice = "The table voted to keep going."; return }
        if isBusy {
            skipAfterTurn = true
            notice = "The table voted to skip. It happens after this turn."
        } else {
            notice = "The table voted to skip."
            skipNow()
        }
    }

    /// Moves past the moment, without saying who asked or why.
    private func skipNow() {
        skipAfterTurn = false
        post("[[skip]] Someone at the table wants to skip this moment. Move past it or fade out now, without asking who or why, and keep it out of the story from here on.")
    }

    func openSecret(for id: UUID) { privateScreen = PrivateScreen(playerID: id, composing: true) }

    /// A move only the DM and that player know about.
    func sendSecret(from id: UUID, _ text: String) {
        guard let p = party.player(id) else { return }
        privateScreen = nil
        post("[[secret from \(p.name)]] \(p.label) does this in secret, so only they and the DM know: \(text)",
             actors: [id], onFail: { [weak self] in self?.error = "That secret move didn't go through. Try it again." })
    }

    // MARK: Private messages

    /// Shows the pass-the-phone screen if a player here has private messages waiting.
    @discardableResult
    func offerPrivateScreen() -> Bool {
        guard party.isMultiplayer, privateScreen == nil,
              let p = party.present.first(where: { !$0.unread.isEmpty && !table.hasPhone($0.id) && $0.deviceID == nil }) else { return false }
        privateScreen = PrivateScreen(playerID: p.id)
        return true
    }

    func markRead(_ id: UUID) {
        party.update(id) { p in for i in p.inbox.indices { p.inbox[i].read = true } }
        saveParty()
    }

    /// Closes the private screen and shows the next player's, or carries on.
    func closePrivateScreen() {
        if let s = privateScreen, !s.composing { markRead(s.playerID) }
        privateScreen = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)       // let the sheet close first
            if !offerPrivateScreen(), handsFreeActive, phase == .idle, !story.chapterComplete { listenAutomatically() }
        }
    }

    /// Says a short line in the narrator's voice, then listens again when hands-free is on.
    private func cue(_ text: String) {
        listener.stop()
        phase = .speaking
        narrator.speakAll(text)
    }

    // MARK: The DM's update_party tool

    func updateParty(_ input: JSON) -> String {
        guard party.isMultiplayer else { return "This story has one player, so there is no party to update." }
        var done: [String] = [], unknown: [String] = []
        func player(_ item: JSON) -> PartyPlayer? {
            guard let n = item["player"]?.stringValue else { return nil }
            if let p = party.find(n) { return p }
            unknown.append(n)
            return nil
        }
        if let m = input["mode"]?.stringValue.flatMap(Party.Mode.init(rawValue:)) {
            party.mode = m
            if m != .encounter { declarations = [:] }
            done.append("mode \(m.rawValue)")
        }
        if let n = input["spotlight"]?.stringValue {
            if let p = party.find(n) {
                party.spotlightID = p.id
                if p.present { party.activeID = p.id }
                done.append("spotlight on \(p.name)")
            } else { unknown.append(n) }
        }
        if let r = input["reaction_beat"], let proposal = r["proposal"]?.stringValue {
            let ids = (r["players"]?.arrayValue ?? []).compactMap { j -> UUID? in
                guard let n = j.stringValue else { return nil }
                if let p = party.find(n) { return p.id }
                unknown.append(n)
                return nil
            }
            if !ids.isEmpty {
                party.reaction = ReactionBeat(proposal: proposal, players: ids)
                done.append("reaction beat")
            }
        }
        for item in input["held_decisions"]?.arrayValue ?? [] {
            guard let p = player(item), let d = item["decision"]?.stringValue, !d.isEmpty else { continue }
            party.update(p.id) { if !$0.held.contains(d) { $0.held.append(d) } }
            done.append("held a decision for \(p.name)")
        }
        for item in input["resolved_decisions"]?.arrayValue ?? [] {
            guard let p = player(item), let d = item["decision"]?.stringValue?.lowercased() else { continue }
            party.update(p.id) { pl in
                pl.held.removeAll { h in
                    let h = h.lowercased()
                    return h == d || h.contains(d) || d.contains(h)
                }
            }
            done.append("resolved a decision for \(p.name)")
        }
        for item in input["profiles"]?.arrayValue ?? [] {
            guard let p = player(item), let text = item["profile"]?.stringValue, !text.isEmpty else { continue }
            party.update(p.id) { $0.profile = text }
            done.append("profile for \(p.name)")
        }
        for item in input["characters"]?.arrayValue ?? [] {
            guard let p = player(item), let c = item["character"]?.stringValue, !c.isEmpty else { continue }
            party.update(p.id) {
                $0.character = c
                if let k = item["key"]?.stringValue?.lowercased(), !k.isEmpty { $0.characterKey = k }
            }
            done.append("\(p.name) plays \(c)")
        }
        saveParty()
        var out = done.isEmpty ? "Nothing changed." : "Updated: " + done.joined(separator: ", ") + "."
        if !unknown.isEmpty {
            out += " No player called \(unknown.joined(separator: ", ")). The players are: \(party.players.map(\.name).joined(separator: ", "))."
        }
        return out
    }

    // MARK: Helpers

    /// "Ana: I open the door", "Ana, B" or "this is Ana, ..." -> (Ana, "I open the door").
    func speakerPrefix(_ heard: String) -> (PartyPlayer, String)? {
        var s = heard.trimmingCharacters(in: .whitespaces)
        for lead in ["this is ", "it's ", "its "] where s.lowercased().hasPrefix(lead) { s = String(s.dropFirst(lead.count)) }
        let lower = s.lowercased()
        let names = party.players.flatMap { p in [p.name, p.character].filter { !$0.isEmpty }.map { ($0.lowercased(), p) } }
            .sorted { $0.0.count > $1.0.count }
        for (name, p) in names where lower.hasPrefix(name) {
            var rest = s.dropFirst(name.count)
            guard let first = rest.first, ":,. ".contains(first) else { continue }
            if rest.lowercased().hasPrefix(" here") { rest = rest.dropFirst(5) }
            let words = rest.trimmingCharacters(in: CharacterSet(charactersIn: ":,.").union(.whitespaces))
            return words.isEmpty ? nil : (p, words)
        }
        return nil
    }

    /// What the transcript shows for a player message: secret moves and skips are masked.
    nonisolated static func publicView(of text: String) -> String {
        if text.hasPrefix("[[skip]]") { return "Someone asked to skip this moment." }
        if text.hasPrefix("[[secret from "), let end = text.range(of: "]]") {
            let name = text[text.index(text.startIndex, offsetBy: 14)..<end.lowerBound]
            return "\(name) did something in secret."
        }
        return text
    }
}

// MARK: Voices for joined phones

extension GameSession {
    /// The host's voices as other phones get them, worked out again only when something changed
    /// (or every half minute, to pick up newly locked Qwen3 clips).
    var tableVoices: TableVoiceSet {
        var h = Hasher()
        h.combine(voices); h.combine(settings.narratorProfile); h.combine(party.voicesLocked)
        h.combine(Int(Date().timeIntervalSince1970 / 30))
        let key = h.finalize()
        if let c = voiceSetCache, c.key == key { return c.set }
        let set = makeTableVoices(narrator: settings.narratorProfile)
        voiceSetCache = (set, key)
        return set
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
        listener.stop()
        if phase == .speaking { phase = .idle }
        narrator.repos = settings.ttsRepos
        narrator.pronunciations = [p] + Pronunciation.effective(pronunciations.filter { $0.id != p.id && $0.term != p.term })
        narrator.preview(p.term + ".", profile: settings.narratorProfile)
    }

    /// Back to the saved guide after hearing an edit.
    func restorePronunciations() { narrator.pronunciations = Pronunciation.effective(pronunciations) }
}

// MARK: Ask the DM (read only) and the lore glossary

extension GameSession {
    /// Rules for the question-answering DM. It gets only what the players can already read (the story so far,
    /// the story notes without the DM Vault, the visual guide and the glossary) and no tools, so it can't
    /// give away secrets it doesn't have, and can't change anything.
    private static let askRules = """
    You answer out-of-game questions about a story for one of its players, inside the Adventure Voice app. You are read only: nothing you say changes the story or goes into it.
    - Answer only from what the player has seen, listed below: the story notes, the universe notes, the visual guide, the lore glossary, their own private messages if any, and the story so far. Treat that as everything that exists.
    - Never guess, hint at or invent secrets, twists, hidden motives, what is coming, or anything the story hasn't shown. If the answer isn't there, say kindly that they haven't learned that yet, and if it helps, how their character might find out in the story (asking someone, looking around), without hinting at the answer.
    - Recaps, who someone is, a clue they saw, what an option means, how the rules, the table or the app work: all fine.
    - If they ask to change the story or what happens in it, say you can't from here: their character can try it in the story, and for the shape of the story itself they can ask the host, who can suggest changes from this screen.
    - Be brief: 1 to 4 plain sentences, no markdown, no lists, written to be read aloud. Speak to the player as the DM, out of game.
    - Stay within the content settings in the story notes.
    """

    /// Everything the player can see, as one block (cached, so follow-up questions cost little).
    private func askContext(asker: UUID?) -> String {
        var parts: [String] = []
        let notes = StoryStore.playerView(of: store.bible(for: story)).trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append("# Story notes\n\n" + (notes.isEmpty ? "(none yet)" : notes))
        if let universe = store.universeContext(for: story) {
            parts.append("# Universe notes\n\n" + StoryStore.playerView(of: universe))
        }
        if !visualGuide.entries.isEmpty {
            parts.append("# Visual guide\n\n" + visualGuide.entries.map { "- \($0.name) (\($0.kind)): \($0.look)" }.joined(separator: "\n"))
        }
        if !lore.isEmpty {
            parts.append("# Lore glossary\n\n" + lore.map { "- \($0.term): \($0.description)" }.joined(separator: "\n"))
        }
        if let id = asker, let p = party.player(id) {
            let mine = p.inbox.filter { $0.question == nil }.suffix(12)
            if !mine.isEmpty {
                parts.append("# Private messages only \(p.name) has seen\n\n" + mine.map { "- " + $0.text }.joined(separator: "\n"))
            }
            parts.append("# Who is asking\n\n\(p.label), a player at the table.")
        } else if party.isMultiplayer {
            parts.append("# Who is asking\n\nThe host of the game.")
        }
        let transcript = entries.suffix(80).map { e in
            e.role == .dm ? "DM: " + (e.parsed?.body ?? e.text) : "Player: " + e.text
        }
        parts.append("# Chapter \(story.chapter) so far\n\n" + (transcript.isEmpty ? "(it hasn't started yet)" : transcript.joined(separator: "\n\n")))
        return parts.joined(separator: "\n\n")
    }

    /// Answers a question about the story, or looks up a term for the glossary, without touching the story:
    /// nothing goes into the conversation with the DM, and the turn doesn't move.
    func askDM(_ question: String, term: String? = nil, asker: UUID? = nil) async throws -> String {
        guard !settings.apiKey.isEmpty else { throw DMError(message: "Add your Anthropic API key in Settings first.") }
        let system: JSON = [
            ["type": "text", "text": .string(Self.askRules)],
            ["type": "text", "text": .string(askContext(asker: asker)), "cache_control": ["type": "ephemeral"]],
        ]
        let prompt = term.map {
            "Look up \"\($0)\" for the player's lore glossary. Reply with only 1 to 3 plain sentences on what the player knows about it, in-world, with no preamble. If it isn't in what the player has seen, reply with exactly UNKNOWN."
        } ?? question
        let messages: [JSON] = [["role": "user", "content": .string(prompt)]]
        let reply = try await settings.askClient.stream(system: system, messages: messages, tools: [], maxTokens: 1500) { _ in }
        if reply.stopReason == "refusal" { throw DMError(message: "The DM declined that question. Try asking it another way.") }
        let text = reply.content.filter { $0["type"]?.stringValue == "text" }
            .compactMap { $0["text"]?.stringValue }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let term else { return text.isEmpty ? "The DM has nothing to add." : text }
        if text.isEmpty || text.uppercased().hasPrefix("UNKNOWN") { return "The story hasn't told you about \(term) yet." }
        keepLore(term: term, description: text)
        return text
    }

    /// A question from a player on their own phone. The answer goes to them alone, in their private messages.
    func answerQuestion(from id: UUID, _ question: String, term: String?) {
        let q = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        let t = term.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
        guard !q.isEmpty || !(t ?? "").isEmpty, party.player(id) != nil, !answering.contains(id) else { return }
        answering.insert(id)
        Task { [weak self] in
            guard let self else { return }
            let answer: String
            do { answer = try await self.askDM(q, term: (t ?? "").isEmpty ? nil : t, asker: id) }
            catch { answer = "The DM couldn't answer just now (\(error.localizedDescription)). Try again in a moment." }
            self.answering.remove(id)
            self.party.update(id) { p in
                p.inbox.append(PrivateBeat(text: answer, read: true, question: t.map { "Look up: \($0)" } ?? q))
                // Keep the last 20 answers.
                let asked = p.inbox.filter { $0.question != nil }
                if asked.count > 20 {
                    let drop = Set(asked.prefix(asked.count - 20).map(\.id))
                    p.inbox.removeAll { drop.contains($0.id) }
                }
            }
            self.saveParty()
        }
    }

    // MARK: The host's changes

    /// The host, out of game, asks for a change to the story. It goes to the DM with the next turn.
    func addHostNote(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        hostNotes.append(t)
        store.saveHostNotes(hostNotes, for: story)
    }

    func removeHostNote(_ text: String) {
        hostNotes.removeAll { $0 == text }
        store.saveHostNotes(hostNotes, for: story)
    }

    // MARK: Lore

    func keepLore(term: String, description: String, aliases: [String]? = nil, key: String? = nil) {
        if let i = lore.firstIndex(where: { $0.term.caseInsensitiveCompare(term) == .orderedSame }) {
            lore[i].description = description
            if let aliases { lore[i].aliases = aliases }
            if let key { lore[i].key = key }
            lore[i].updated = Date()
        } else {
            lore.append(LoreEntry(term: term, aliases: aliases, description: description, key: key))
        }
        store.saveLore(lore, for: story)
    }

    func removeLore(_ id: UUID) {
        if let file = lore.first(where: { $0.id == id })?.picture {
            try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
        }
        lore.removeAll { $0.id == id }
        store.saveLore(lore, for: story)
    }

    /// The picture for a lore entry: its own painted one, else its visual guide entry's reference picture.
    func lorePictureURL(_ l: LoreEntry) -> URL? {
        let file = l.picture ?? l.key.flatMap { visualGuide.entry($0)?.referenceImage }
        return file.map { store.imageURL($0, story: story) }
    }

    var canPaintLore: Bool { settings.backendKind.isAutomatic && settings.backend != nil }
    var lorePainting: Set<UUID> { Set(artJobs.compactMap(\.lore)) }

    func paintLore(_ id: UUID) {
        guard canPaintLore, let l = lore.first(where: { $0.id == id }), !lorePainting.contains(id) else { return }
        var job = PendingArt(scene: l.term)
        job.lore = id
        addArt(job)
    }

    private func lorePrompt(_ l: LoreEntry) -> ImagePrompt {
        var prompt = ImagePrompt(scene: "\(l.term): \(l.description) No text, letters or signs.", style: visualGuide.style,
                                 looks: [], references: [], seed: Int.random(in: 1..<900_000_000))
        if let k = l.key, let e = visualGuide.entry(k) {
            prompt.looks = [(e.name, e.look)]
            if let file = e.referenceImage, let image = ImageFiles.cgImage(at: store.imageURL(file, story: story)) {
                prompt.references = [image]
                prompt.referenceLooks = [(e.name, e.look)]
            }
        }
        return prompt
    }

    private func keepLorePicture(_ image: CGImage, for id: UUID) throws {
        guard let i = lore.firstIndex(where: { $0.id == id }) else { return }
        guard let png = ImageFiles.png(image) else { throw DMError(message: "Couldn't encode the picture.") }
        let file = "lore-\(UUID().uuidString).png"
        try png.write(to: store.imageURL(file, story: story))
        if let old = lore[i].picture { try? FileManager.default.removeItem(at: store.imageURL(old, story: story)) }
        lore[i].picture = file
        store.saveLore(lore, for: story)
    }

    /// Story text with each lore term linked (its first mention in the passage), as lore://<id>.
    static func linked(_ text: String, lore: [LoreEntry]) -> AttributedString {
        var a = AttributedString(text)
        guard !lore.isEmpty else { return a }
        var taken: [Range<AttributedString.Index>] = []
        var done: Set<UUID> = []
        let names = lore.flatMap { l in l.names.map { (name: $0, id: l.id) } }.sorted { $0.name.count > $1.name.count }
        func edge(_ c: Character?) -> Bool { c.map { !$0.isLetter && !$0.isNumber } ?? true }
        for n in names where !done.contains(n.id) {
            var from = a.startIndex
            while from < a.endIndex,
                  let r = a[from..<a.endIndex].range(of: n.name, options: [.caseInsensitive, .diacriticInsensitive]) {
                let before: Character? = r.lowerBound == a.startIndex ? nil : a.characters[a.characters.index(before: r.lowerBound)]
                let after: Character? = r.upperBound == a.endIndex ? nil : a.characters[r.upperBound]
                if edge(before) && edge(after) && !taken.contains(where: { $0.overlaps(r) }),
                   let url = URL(string: "lore://\(n.id.uuidString)") {
                    a[r].link = url
                    a[r].underlineStyle = Text.LineStyle(pattern: .dot)
                    taken.append(r)
                    done.insert(n.id)
                    break
                }
                from = r.upperBound
            }
        }
        return a
    }

    nonisolated static func loreID(_ url: URL) -> UUID? {
        guard url.scheme == "lore", let host = url.host else { return nil }
        return UUID(uuidString: host)
    }
}

// MARK: A turn that fails changes nothing

extension GameSession {
    /// Everything the DM's tools can change during a turn.
    struct TurnSnapshot {
        var story: StoryMeta
        var bible: String
        var universeBible: String?
        var guide: VisualGuide
        var lore: [LoreEntry]
        var pronunciations: [Pronunciation]
        var frameworkNotes: String?
    }

    func takeSnapshot() -> TurnSnapshot {
        let u = store.universe(story.universeID)
        return TurnSnapshot(story: story, bible: store.bible(for: story), universeBible: u.map { store.universeBible($0) },
                            guide: visualGuide, lore: lore, pronunciations: pronunciations,
                            frameworkNotes: try? String(contentsOf: store.frameworkNotesURL, encoding: .utf8))
    }

    /// Puts back whatever a failed turn's tools saved. (The party is put back by the turn's own failure handler.)
    func restore(_ s: TurnSnapshot) {
        if store.bible(for: s.story) != s.bible { store.saveBible(s.bible, for: s.story) }
        if let u = store.universe(s.story.universeID), let text = s.universeBible, store.universeBible(u) != text {
            store.saveUniverseBible(text, for: u)
        }
        if visualGuide != s.guide { visualGuide = s.guide; store.saveVisualGuide(s.guide, for: s.story) }
        if lore != s.lore { lore = s.lore; store.saveLore(s.lore, for: s.story) }
        if pronunciations != s.pronunciations { pronunciations = s.pronunciations; store.savePronunciations(s.pronunciations, for: s.story) }
        let notes = try? String(contentsOf: store.frameworkNotesURL, encoding: .utf8)
        if notes != s.frameworkNotes {
            if let old = s.frameworkNotes { try? old.write(to: store.frameworkNotesURL, atomically: true, encoding: .utf8) }
            else { try? FileManager.default.removeItem(at: store.frameworkNotesURL) }
        }
        if story != s.story { story = s.story; store.save(story) }
    }
}

// MARK: How full the chapter's conversation is

extension GameSession {
    /// The conversation's size, in tokens, when the DM should start wrapping up the chapter, and when it must.
    /// The whole chapter goes with every turn, so past these it gets slow, costly and, at the limit, fails.
    static let contextWrapUp = 140_000
    static let contextMustEnd = 170_000
    static let contextHardStop = 185_000

    /// How full the conversation is, from 0 to 1 (1 is where the chapter must end).
    var contextFullness: Double { Double(story.contextTokens ?? 0) / Double(Self.contextMustEnd) }

    /// A hidden note for the DM when the chapter is getting long.
    func contextNote() -> [JSON] {
        guard let used = story.contextTokens, used >= Self.contextWrapUp, !story.chapterComplete else { return [] }
        let text = used >= Self.contextMustEnd
            ? "[[app]] This chapter's conversation is full. End the chapter with this turn: bring the scene to a resting point, then call save_bible with the complete bible and chapter_complete true."
            : "[[app]] This chapter's conversation is getting long. Steer toward a natural end of the chapter within the next two or three turns, then call save_bible with the complete bible and chapter_complete true."
        return [["type": "text", "text": .string(text)]]
    }

    /// After a turn: tell the host when the chapter is nearly full, and close it if it's past the limit.
    func checkContextSize() {
        guard let used = story.contextTokens, !story.chapterComplete else { return }
        if used >= Self.contextHardStop {
            story.chapterComplete = true
            notice = "This chapter's conversation is full, so it ends here. The next chapter carries on from the latest story notes."
        } else if used >= Self.contextWrapUp, !contextWarned {
            contextWarned = true
            notice = "This chapter is getting long, so the DM will bring it to a close in the next few turns."
        }
    }
}

/// The DM's turn as it streams in.
@MainActor
final class LiveTurn: ObservableObject {
    @Published fileprivate(set) var text = ""
}
