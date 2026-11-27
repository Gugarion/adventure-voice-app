import Foundation
import SwiftUI
import Combine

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
    @Published private(set) var liveText = ""               // DM text while it streams
    @Published var error: String?
    @Published var draft = ""                                // typed reply box
    @Published var handsFreeActive: Bool
    @Published private(set) var visualGuide: VisualGuide
    @Published private(set) var illustrations: [Illustration]
    @Published private(set) var illustrating: Set<Int> = []  // DM turns being drawn
    @Published private(set) var voices: [String: VoiceProfile]  // each speaker's voice, by visual guide key
    @Published var notice: String?                           // short voice-engine messages

    let narrator = Narrator()
    let listener = Listener()
    private let settings: AppSettings
    private let store = StoryStore.shared
    private var messages: [JSON] = []
    private var system: JSON = .null
    private var turnTask: Task<Void, Never>?
    private var listenerSink: AnyCancellable?

    init(story: StoryMeta, settings: AppSettings) {
        self.story = story
        self.settings = settings
        self.handsFreeActive = settings.handsFree
        self.visualGuide = StoryStore.shared.visualGuide(for: story)
        self.illustrations = StoryStore.shared.illustrations(for: story)
        self.voices = StoryStore.shared.voices(for: story)
        loadChapter()

        narrator.onFinished = { [weak self] in self?.narrationFinished() }
        narrator.onNotice = { [weak self] text in self?.notice = text }
        narrator.resolveVoice = { [weak self] key in
            self?.voiceFor(key) ?? VoiceProfile(engine: .apple, voice: "")
        }
        listener.onFinal = { [weak self] heard in self?.handleHeard(heard) }
        listener.onGaveUp = { [weak self] in self?.phase = .idle }
        // Show the live transcript while listening.
        listenerSink = listener.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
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
        AudioSessionSetup.configure()
        if messages.isEmpty && !story.chapterComplete {
            let note = story.chapter == 1 ? (story.openingNote ?? "") : ""
            send(("Begin Chapter \(story.chapter). " + note).trimmingCharacters(in: .whitespaces))
        } else if let last = latestDMTurn {
            speak(last)
        }
    }

    func stopAll() {
        turnTask?.cancel()
        narrator.stop()
        listener.stop()
        phase = .idle
    }

    func beginNextChapter() {
        stopAll()
        story.chapter += 1
        story.chapterComplete = false
        store.save(story)
        loadChapter()                 // takes a fresh snapshot of the latest bible
        send("Begin Chapter \(story.chapter)")
    }

    // MARK: Player input

    func choose(_ option: TurnOption) { send("\(option.letter)) \(option.text)") }

    func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        send(text)
    }

    func send(_ text: String) {
        guard phase != .thinking else { return }
        guard !settings.apiKey.isEmpty else { error = "Add your Anthropic API key in Settings first."; return }
        listener.stop()
        narrator.stop()
        error = nil
        let rollbackPoint = messages.count
        messages.append(["role": "user", "content": .string(text)])
        rebuildEntries()
        turnTask = Task { await runTurn(rollbackTo: rollbackPoint, playerText: text) }
    }

    private func runTurn(rollbackTo rollback: Int, playerText: String) async {
        phase = .thinking
        liveText = ""
        narrator.beginTurn()
        let client = settings.client
        do {
            var rounds = 0
            while true {
                rounds += 1
                let reply = try await client.stream(system: system, messages: messages, tools: DMTools.definitions) { [weak self] delta in
                    guard let self else { return }
                    self.liveText += delta
                    self.narrator.feed(delta)
                    if self.phase == .thinking { self.phase = .speaking }
                }
                if reply.stopReason == "refusal" {
                    throw DMError(message: "[The story engine declined that turn. Try putting it another way.]")
                }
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
            store.saveMessages(messages, for: story, chapter: story.chapter)
            store.save(story)
            liveText = ""
            rebuildEntries()
            if phase == .thinking { phase = .speaking }
            narrator.finishTurn()
            if let turn = latestDMTurn, settings.autoIllustrate, settings.backendKind.isAutomatic, turn.parsed?.scene != nil,
               !illustrations.contains(where: { $0.chapter == story.chapter && $0.turn == turn.dmTurn }) {
                illustrate(turn)
            }
        } catch {
            // Undo the half-finished turn so the conversation stays valid, and give the words back.
            messages = Array(messages.prefix(rollback))
            store.saveMessages(messages, for: story, chapter: story.chapter)
            rebuildEntries()
            liveText = ""
            narrator.stop()
            phase = .idle
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !cancelled {
                self.error = error.localizedDescription
                if !playerText.hasPrefix("Begin Chapter") { draft = playerText }
            }
        }
    }

    // MARK: Hands-free

    private func narrationFinished() {
        guard phase == .speaking else { return }
        phase = .idle
        if handsFreeActive && !story.chapterComplete { listen() }
    }

    func listen() {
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

    func stopListening() { listener.stop(); phase = .idle }

    /// Skip the rest of the narration and start listening right away.
    func interrupt() {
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

    private func handleHeard(_ heard: String) {
        phase = .idle
        let t = heard.lowercased()
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            .replacingOccurrences(of: "option ", with: "")
            .replacingOccurrences(of: "choice ", with: "")
        let letters: [String: [String]] = [
            "A": ["a", "hey", "eh", "ay", "aye"],
            "B": ["b", "bee", "be"],
            "C": ["c", "see", "sea", "si"],
        ]
        if ["repeat", "repeat that", "say that again", "again"].contains(t) { repeatLast(); return }
        if ["stop listening", "hands free off", "go quiet"].contains(t) { handsFreeActive = false; return }
        if let options = latestDMTurn?.parsed?.options, !options.isEmpty {
            for (letter, sounds) in letters where sounds.contains(t) {
                if let o = options.first(where: { $0.letter == letter }) { choose(o); return }
            }
        }
        send(heard)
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
                guide.entries.append(VisualEntry(
                    key: key, kind: e["kind"]?.stringValue ?? "object", name: e["name"]?.stringValue ?? key, look: look,
                    referenceImage: visualGuide.entry(key)?.referenceImage, voice: voice))
            }
            visualGuide = guide
            store.saveVisualGuide(guide, for: story)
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
        let guide = visualGuide
        let keys = scene.cast + [scene.place].compactMap { $0 }
        let entriesInView = keys.compactMap { guide.entry($0) }
        let refFiles = entriesInView.compactMap(\.referenceImage)
        // A stable seed per story keeps the web generator's look steady; each re-illustrate nudges it.
        let storySeed = story.id.uuidString.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 900_000_000 }
        let attempt = pictures(chapter: story.chapter, turn: turn).count
        var prompt = ImagePrompt(scene: scene.scene, style: guide.style,
                                 looks: entriesInView.map { ($0.name, $0.look) },
                                 references: [], seed: storySeed + attempt + 1)
        let chapter = story.chapter

        switch settings.backendKind {
        case .off:
            return
        case .apple:
            appleSheet = AppleSheetRequest(chapter: chapter, turn: turn, scene: scene, concepts: prompt.conceptTexts,
                                           referenceURL: refFiles.first.map { store.imageURL($0, story: story) })
            return
        case .web, .comfyUI:
            break
        }
        guard let backend = settings.backend else { return }
        prompt.references = refFiles.compactMap { ImageFiles.cgImage(at: store.imageURL($0, story: story)) }
        illustrating.insert(turn)
        Task {
            defer { illustrating.remove(turn) }
            do {
                let image = try await backend.generate(prompt)
                try keepPicture(image, chapter: chapter, turn: turn, scene: scene, backend: backend.name)
            } catch {
                self.error = "Couldn't draw that scene: \(error.localizedDescription)"
            }
        }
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
        store.saveVisualGuide(visualGuide, for: story)
    }

    func updateLook(key: String, look: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        visualGuide.entries[i].look = look
        store.saveVisualGuide(visualGuide, for: story)
    }

    func imageURL(_ p: Illustration) -> URL { store.imageURL(p.file, story: story) }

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
                    .compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
            }
            if role == "user" {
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
