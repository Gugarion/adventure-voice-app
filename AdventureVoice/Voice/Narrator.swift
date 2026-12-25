import AVFoundation
import UIKit

/// Speaks the DM's reply sentence by sentence while it is still streaming, giving each speaker their own voice.
///
/// The DM marks who is talking with tags such as `{mira|panicked}` (character key and an optional mood).
/// `{narrator}` or a new line switches back to the narrator. Tags are never spoken or shown.
/// Each line is voiced by Kokoro, Qwen3-TTS or an Apple voice, depending on that speaker's profile.
/// A line is only ever read in its speaker's own voice. If that voice can't make it (not enough memory, the app
/// left the screen, the engine was switched off), the line is skipped silently and its text stays on screen;
/// it's never read in another voice.
///
/// Lines are voiced ahead of playback. By default nothing plays until the whole turn is voiced, so it then
/// plays without gaps, even when it switches voices (Settings > Reading aloud > Start reading when).
@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false
    /// The line being read right now, for highlighting it on screen as it's spoken.
    @Published private(set) var reading: Reading?
    /// While a turn is being voiced before it starts playing: how far along, for "Preparing narration...".
    @Published private(set) var preparing: Preparing?

    struct Preparing: Equatable {
        var ready: Int
        var total: Int
        var textDone: Bool       // the DM has finished writing, so the total is final
        var startsIn: Double?    // Smart start: about how long until it starts playing
    }

    struct Reading: Equatable {
        var id = UUID()
        var text: String             // the line as shown (before pronunciation respellings)
        /// Neural voices: when each word of `text` starts, in seconds of playback, once speech recognition
        /// has lined the audio up with the text. nil: not known accurately, so only the line is highlighted.
        var words: [Double]? = nil
        var started: Date
        var duration: Double?        // neural voices: how long its audio plays
        var fraction: Double?        // Apple voices: how far through the line the voice is, from its word callbacks
        /// How far through the line, 0 to 1, at a given moment.
        func progress(at now: Date) -> Double {
            if let fraction { return fraction }
            guard let duration, duration > 0 else { return 0 }
            return min(1, max(0, now.timeIntervalSince(started) / duration))
        }
    }

    /// The story's pronunciation guide: applied to what the voices say, never to the text on screen.
    var pronunciations: [Pronunciation] = []
    private var appleUtterance: ObjectIdentifier?
    private var timings: [UUID: Task<[Double]?, Never>] = [:]   // word timings being worked out, by line
    private var lastTiming: Task<[Double]?, Never>?
    private var inflight: [Task<TTSHost.Audio?, Never>] = []     // lines the voice model is making
    private var appleLength = 1

    /// The Apple voice for short spoken notices (sayBrief).
    var voiceIdentifier: String?
    /// Apple speaking rate at speed 1.0.
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    /// Called once everything queued has been spoken and `finishTurn()` was called.
    var onFinished: (() -> Void)?
    /// Narration was cut off by a call, Siri or lost headphones (it stopped; Repeat reads the turn again).
    var onInterrupted: (() -> Void)?
    private var interruptionObserver: NSObjectProtocol?
    /// When false, the A/B/C option lines are left out of the narration.
    var readOptions = true
    /// For one player's own options (`[[options: key]]`): the name said before them, or nil to leave them out
    /// on this phone. Not set: the key itself is said.
    var optionsHeader: ((String) -> String?)?
    private var skippingOptions = false        // inside another player's options block, on a joined phone
    private var optionOwner = OptionOwner()
    /// Short, readable messages, such as "Downloading the Kokoro voice".
    var onNotice: ((String) -> Void)?
    /// Party mode: a shared screen in the room reads the story, so this phone says nothing (SharedScreen). Turns
    /// still "finish" at once, so hands-free listening and everything waiting on the narration goes on as usual.
    /// Voice previews, which the player asks for on this phone, still play. Turned on mid-turn, the rest of the turn
    /// streaming in stays unspoken too.
    var quiet = false { didSet { if quiet { muted = true } } }

    var narratorProfile = VoiceProfile(engine: .apple, voice: "")
    /// Returns the voice for a character key from a `{key|mood}` tag.
    var resolveVoice: ((String) -> VoiceProfile)?
    /// Hugging Face model repo for each neural engine.
    var repos: [TTSEngine: String] = [:]
    /// Some character in this story speaks with a neural voice, so a turn is voiced before it plays
    /// even when the narrator is an Apple voice. All-Apple stories start reading at once.
    var castUsesNeural = false

    private struct Segment {
        var text: String
        var profile: VoiceProfile
        var mood: String?
        var pause: Double          // seconds of silence before it
        var waitForModel = false   // a preview: it may push other voices out of memory (story lines wait without doing so)
        var id = UUID()
        var anchor: VoiceProfile?  // a locked Qwen3 voice: the profile its anchor is made from
        var option = false         // an A/B/C option, read whole and never dropped for sounding a little odd
    }

    /// A line whose audio is made (or that an Apple voice will read), waiting to be played. A neural line
    /// without audio is skipped.
    private struct Prepared {
        var seg: Segment
        var audio: TTSHost.Audio?
    }

    /// Qwen3 voices are spoken through their locked anchor (see VoiceAnchors) when that's on.
    private func locked(_ seg: Segment) -> Segment {
        guard seg.profile.engine == .qwen3, VoiceAnchors.enabled, repos[.custom] != nil, repos[.qwen3] != nil else { return seg }
        var s = seg
        s.anchor = seg.profile
        s.profile = VoiceProfile(engine: .custom, voice: VoiceAnchors.id(seg.profile).uuidString,
                                 speed: seg.profile.speed, pitch: seg.profile.pitch)
        s.mood = nil
        return s
    }

    /// The next line to voice. Lines in a row from the same voice are joined (up to about 300 characters),
    /// so the narrator reads a whole passage in one breath instead of being regenerated every sentence.
    /// A very short line joins its neighbour even if the mood or pace differs a little.
    private func takeNext() -> Segment? {
        guard !queue.isEmpty else { return nil }
        var seg = queue.removeFirst()
        while !seg.option, let next = queue.first, !next.option, next.pause == 0, next.anchor == seg.anchor,
              next.waitForModel == seg.waitForModel {
            let tiny = min(seg.text.count, next.text.count) < NarrationRules.tinyLine
            var other = next.profile
            if tiny { other.speed = seg.profile.speed }
            guard other == seg.profile, NarrationRules.canJoin(seg.text, next.text, sameMood: next.mood == seg.mood) else { break }
            if next.text.count > seg.text.count { seg.mood = next.mood }     // the longer part sets the mood
            if paragraphEnds.contains(next.id) { paragraphEnds.insert(seg.id) }
            seg.text += " " + next.text
            queue.removeFirst()
        }
        return seg
    }

    private let synth = AVSpeechSynthesizer()
    private let player = NeuralAudioPlayer()
    private var buffer = ""
    private var asides = AsideFilter()
    private var speaker: String?       // nil = narrator
    private var mood: String?
    /// After a speaker tag: true when their words are in quotes (then only the quoted words are theirs and
    /// the rest is narration), false when the DM didn't quote them, nil until the first text after the tag.
    private var quoteMode: Bool?
    private var inQuote = false
    /// The buffer starts at the beginning of a line, where an option line can start.
    private var atLineStart = true
    /// For each engine, whether this turn voices its lines or skips them. Decided once per turn, so an engine
    /// that fails isn't waited on again for every line.
    private var turnUsesNeural: [TTSEngine: Bool] = [:]
    /// Engines this turn skips because their voice is still downloading (reading never waits for a download).
    private var turnSilent: Set<TTSEngine> = []
    private var queue: [Segment] = []          // lines waiting to be voiced
    private var ready: [Prepared] = []         // voiced lines waiting to be played
    private var producing = false              // the voicing loop is running
    private var playing = false                // the playback loop is running
    private var playbackStarted = false        // this turn has started playing (no more buffering)
    private var announced = true               // onFinished was called for this turn
    private var previewing = false             // a voice preview plays as soon as it's ready
    private var wake: OnceContinuation?        // the playback loop waiting for the next line
    private var paragraphEnds: Set<UUID> = []  // lines that end a paragraph
    private var lastAddedID: UUID?
    private var pendingTiming: [(id: UUID, audio: TTSHost.Audio, text: String)] = []
    private var currentLine: (segID: UUID, lineID: UUID, speed: Double)?
    private var lastPlayed: VoiceProfile?
    private var turnStart = Date()
    private var warming: Set<String> = []      // model repos being loaded ahead of their first line
    private var producingSeg: Segment?         // the line being voiced now, and since when
    private var producingSince: Date?
    private var paceTimer: Task<Void, Never>?  // Smart start: looks again when it should be able to start
    private var stalledOn: UUID?               // the line the reading had to wait for (counted once)
    /// How fast each kind of voice is on this phone ("apple", "kokoro", "qwen3", "custom").
    private var paces: [String: VoicePace] = {
        guard let data = UserDefaults.standard.data(forKey: VoicePace.key),
              let saved = try? JSONDecoder().decode([String: VoicePace].self, from: data) else { return [:] }
        return saved
    }()
    private var generation = 0
    private var turnClosed = true
    private var muted = false          // set once the hidden [[scene: ...]] line starts
    private var appleWaiters: [ObjectIdentifier: OnceContinuation] = [:]
    private var preparingEngines: Set<TTSEngine> = []

    override init() {
        super.init()
        synth.delegate = self
        interruptionObserver = NotificationCenter.default.addObserver(forName: .storyAudioInterrupted, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isSpeaking else { return }
                self.stop()
                self.onInterrupted?()
            }
        }
    }

    // MARK: Voices

    /// English Apple voices, best quality first. Premium and Enhanced voices must be downloaded in
    /// Settings > Accessibility > Read & Speak (Spoken Content) > Voices. Siri's own voices are
    /// not offered to third-party apps by iOS.
    static func availableVoices() -> [AVSpeechSynthesisVoice] { VoiceCatalog.appleVoices() }

    static func bestDefaultVoice() -> AVSpeechSynthesisVoice? {
        availableVoices().first { $0.quality == .premium } ?? availableVoices().first
    }

    // MARK: Streaming narration

    func beginTurn() {
        buffer = ""
        asides = AsideFilter()
        speaker = nil
        mood = nil
        quoteMode = nil
        inQuote = false
        turnUsesNeural = [:]
        turnSilent = []
        muted = false
        skippingOptions = false
        atLineStart = true
        turnClosed = false
        announced = false
        previewing = false
        playbackStarted = false
        paragraphEnds = []
        lastAddedID = nil
        lastPlayed = nil
        turnStart = Date()
        // With VoiceOver on and "Let VoiceOver read the story" chosen, the narrator stays quiet.
        muted = Self.voiceOverReads || quiet
        if !muted { warm(narratorProfile) }
    }

    /// Settings > Reading aloud > Let VoiceOver read the story, while VoiceOver is on.
    static let voiceOverReadsKey = "voiceOverReads"
    static var voiceOverReads: Bool {
        UIAccessibility.isVoiceOverRunning && UserDefaults.standard.bool(forKey: voiceOverReadsKey)
    }

    func feed(_ delta: String) {
        let told = asides.feed(delta)       // a question to one player is never read to the table
        guard !muted else { return }        // (one that starts while muted may end when it isn't)
        buffer += told
        readBuffer()
    }

    /// Reads what has come in, up to brackets that aren't finished yet.
    private func readBuffer() {
        while let r = buffer.range(of: "[[") {
            let after = buffer[r.upperBound...]
            if let close = after.range(of: "]]"),
               let key = TurnParser.optionsMarker("[[" + String(after[..<close.lowerBound]) + "]]") {
                // One player's options: read what came before, then say whose they are.
                let rest = String(after[close.upperBound...])
                buffer = String(buffer[..<r.lowerBound])
                flush(all: true)
                startOptions(for: key)
                buffer = rest
                atLineStart = true
                continue
            }
            if let close = after.range(of: "]]"), isSilentMarker("[[" + String(after[..<close.lowerBound]) + "]]") {
                buffer = String(buffer[..<r.lowerBound]) + String(after[close.upperBound...])   // never spoken
                continue
            }
            if let close = after.range(of: "]]"), TogetherRules.reconcileMarker("[[" + String(after[..<close.lowerBound]) + "]]") != nil {
                // A clash between two moves: the line after the marker is read as story.
                buffer = String(buffer[..<r.lowerBound]) + String(after[close.upperBound...])
                continue
            }
            if let close = after.range(of: "]]"), YourCallRules.marker("[[" + String(after[..<close.lowerBound]) + "]]") != nil {
                // A check-in: read it out, with its alternatives, so a player listening hears the question.
                let rest = String(after[close.upperBound...])
                buffer = String(buffer[..<r.lowerBound])
                flush(all: true)
                buffer = "Your call." + rest
                continue
            }
            let start = after.drop { $0 == " " }.lowercased()
            let markers = ["options", "your call", "snap", "reconcile", "clock", "interviews", "at stake"]
            if after.range(of: "]]") == nil,
               markers.contains(where: { $0.hasPrefix(String(start.prefix($0.count))) || start.hasPrefix($0) }) {
                flush(all: false)                       // might be an options or check-in marker: wait for the rest
                return
            }
            let close = after.range(of: "]]")
            let inside = after[..<(close?.lowerBound ?? after.endIndex)]
            if !inside.contains(where: { $0 == ":" || $0 == "|" || $0.isNewline }) {
                guard let close else {
                    flush(all: false)                   // may be words of the story: wait for the rest
                    return
                }
                buffer = String(buffer[..<r.lowerBound]) + String(inside) + String(after[close.upperBound...])
                continue
            }
            // The scene line is never spoken.
            buffer = String(buffer[..<r.lowerBound])
            muted = true
            flush(all: true)
            return
        }
        flush(all: false)
    }

    /// Markers the app reads but nobody hears: a Snap, a story clock, the start of the interviews, what's at stake.
    private func isSilentMarker(_ m: String) -> Bool {
        TurnParser.isSnapMarker(m) || TogetherRules.clockMarker(m) != nil || LobbyRules.isInterviewsMarker(m)
            || FateCheck.stakesMarker(m) != nil
    }

    private func startOptions(for key: String) {
        optionOwner.beginBlock()
        let name: String? = optionsHeader.map { $0(key) } ?? key.capitalized
        skippingOptions = name == nil || !readOptions
        guard let name, readOptions else { return }
        speaker = nil; mood = nil; quoteMode = nil; inQuote = false
        add(name + ".", profile: narratorProfile, mood: nil, narrator: true, pause: 0.35)
    }

    func finishTurn() {
        let told = asides.finish()
        if !muted {
            buffer += told
            readBuffer()
        }
        if let r = buffer.range(of: "[[") { buffer = String(buffer[..<r.lowerBound]) }   // an unfinished marker
        flush(all: true)
        turnClosed = true
        updatePreparing()
        startPlaybackIfReady()
        checkFinished()
    }

    /// Speak a whole block of text at once (used by "repeat").
    func speakAll(_ text: String) {
        stop()
        let running = asides        // a turn may still be coming in, and be in the middle of a question
        let hidden = muted          // or of its scene line
        beginTurn()
        feed(text)
        finishTurn()
        asides = running
        muted = hidden
    }

    /// Plays one line in a given voice, downloading its model first if needed (used by voice settings).
    func preview(_ text: String, profile: VoiceProfile) {
        stop()
        turnClosed = false
        turnUsesNeural = [:]
        turnSilent = []
        announced = false
        previewing = true
        playbackStarted = false
        queue.append(locked(Segment(text: text, profile: profile, mood: nil, pause: 0, waitForModel: true)))
        pump()
        turnClosed = true
        startPlaybackIfReady()
    }

    private let briefSynth = AVSpeechSynthesizer()

    /// A short spoken notice ("Sending.", an error) in the Apple narrator voice, apart from the story:
    /// no highlighting, and it doesn't count as the narration finishing.
    func sayBrief(_ text: String) {
        guard !quiet else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier ?? "") ?? Self.bestDefaultVoice()
        u.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        briefSynth.stopSpeaking(at: .immediate)
        briefSynth.speak(u)
    }

    func stop() {
        generation += 1
        announced = true            // a stopped turn never counts as finished, so it never opens the mic by itself
        queue.removeAll()
        ready.removeAll()
        pendingTiming.removeAll()
        buffer = ""                 // `asides` stays: the rest of a question it holds back may still come in
        producing = false
        playing = false
        preparing = nil
        currentLine = nil
        producingSeg = nil
        producingSince = nil
        paceTimer?.cancel()
        paceTimer = nil
        let w = wake
        wake = nil
        w?.resume()
        synth.stopSpeaking(at: .immediate)
        player.stop()
        for w in appleWaiters.values { w.resume() }
        appleWaiters.removeAll()
        isSpeaking = false
        reading = nil
        for t in timings.values { t.cancel() }
        timings.removeAll()
        // Stop the voice model working on lines nobody will hear, so the next line doesn't wait behind them.
        for t in inflight { t.cancel() }
        inflight.removeAll()
    }

    // MARK: Splitting the stream into lines

    private func flush(all: Bool) {
        while true {
            if atLineStart {
                // An option line is read whole, in the narrator's voice: never split at a full stop ("B. Hide")
                // or a speaker tag inside it, so no part of it goes to another voice, or is skipped with one.
                let end = buffer.firstIndex(of: "\n")
                let line = String(buffer[..<(end ?? buffer.endIndex)])
                if end == nil && !all && line.count < 600 && OptionLine.mayBeOption(line) { return }   // wait for the rest
                if OptionLine.match(line) != nil {
                    enqueueOption(line)
                    buffer = end.map { String(buffer[buffer.index(after: $0)...]) } ?? ""
                    speaker = nil; mood = nil; quoteMode = nil; inQuote = false
                    if let id = lastAddedID { paragraphEnds.insert(id) }
                    if end == nil { return }
                    continue
                }
                if line.trimmingCharacters(in: .whitespaces).isEmpty, let end {     // a blank line
                    buffer = String(buffer[buffer.index(after: end)...])
                    speaker = nil; mood = nil; quoteMode = nil; inQuote = false
                    continue
                }
                atLineStart = false
            }
            let tagStart = buffer.firstIndex(of: "{")
            let before = buffer[..<(tagStart ?? buffer.endIndex)]
            if let (cut, newline) = Self.sentenceBoundary(in: before) {
                enqueue(String(buffer[..<cut]))
                buffer = String(buffer[cut...])
                if newline {
                    atLineStart = true
                    speaker = nil; mood = nil; quoteMode = nil; inQuote = false
                    if let id = lastAddedID { paragraphEnds.insert(id) }
                }
                continue
            }
            guard let ts = tagStart else { break }
            if let close = buffer[ts...].firstIndex(of: "}") {
                enqueue(String(buffer[..<ts]))
                applyTag(String(buffer[buffer.index(after: ts)..<close]))
                buffer = String(buffer[buffer.index(after: close)...])
                continue
            }
            // An unfinished tag: wait for the rest, unless it can't be a tag.
            if !all && buffer.distance(from: ts, to: buffer.endIndex) < 80 { return }
            buffer.remove(at: ts)
        }
        if all {
            enqueue(buffer)
            buffer = ""
        }
    }

    private func applyTag(_ inner: String) {
        let parts = inner.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let key = (parts.first ?? "").lowercased()
        guard !key.isEmpty, key.count < 40 else { return }
        if key == "narrator" || key == "dm" {
            speaker = nil
        } else {
            speaker = key
            // Start loading this character's voice now, while the DM is still writing their line.
            if let v = resolveVoice?(key) { warm(v) }
        }
        mood = parts.count > 1 && !parts[1].isEmpty ? String(parts[1].prefix(60)) : nil
        quoteMode = nil
        inQuote = false
    }

    /// End of a sentence (. ! ? followed by whitespace) or a line break.
    private static func sentenceBoundary(in s: Substring) -> (String.Index, Bool)? {
        var prev: Character?
        for i in s.indices {
            let ch = s[i]
            if ch == "\n" { return (s.index(after: i), true) }
            if let p = prev, ".!?…".contains(p), ch == " " { return (s.index(after: i), false) }
            prev = ch
        }
        return nil
    }

    private func enqueue(_ raw: String) {
        guard !Self.speakable(raw).isEmpty else { return }
        let option = Self.isOptionLine(raw)
        if option && (!readOptions || isSkipped(raw)) { return }        // they still show on screen
        guard !option, let key = speaker, let character = resolveVoice?(key) else {
            add(raw, profile: narratorProfile, mood: option ? nil : mood, narrator: true, pause: option ? 0.35 : 0)
            return
        }
        if quoteMode == nil {
            let first = raw.first { !$0.isWhitespace && $0 != "*" }
            guard let first else { return }
            quoteMode = Self.quoteMarks.contains(first)
        }
        guard quoteMode == true else {
            add(raw, profile: character, mood: mood, narrator: false, pause: 0)
            return
        }
        // Only words inside quotes are the character's; "she said" and the rest stay with the narrator.
        var run = "", runIsCharacter = inQuote
        for ch in raw {
            let opens = ch == "\u{201C}" || (ch == "\"" && !inQuote)
            let closes = ch == "\u{201D}" || (ch == "\"" && inQuote)
            if opens && !inQuote {
                if !run.isEmpty { add(run, profile: runIsCharacter ? character : narratorProfile, mood: runIsCharacter ? mood : nil, narrator: !runIsCharacter, pause: 0) }
                run = String(ch); runIsCharacter = true; inQuote = true
            } else if closes && inQuote {
                run.append(ch)
                add(run, profile: character, mood: mood, narrator: false, pause: 0)
                run = ""; runIsCharacter = false; inQuote = false
            } else {
                run.append(ch)
            }
        }
        if !run.isEmpty { add(run, profile: runIsCharacter ? character : narratorProfile, mood: runIsCharacter ? mood : nil, narrator: !runIsCharacter, pause: 0) }
    }

    private static let quoteMarks: Set<Character> = ["\"", "\u{201C}"]

    /// Whether an option is another player's. The table's own, written after such a block, are read.
    private func isSkipped(_ line: String) -> Bool {
        guard skippingOptions, let m = OptionLine.match(line) else { return false }
        if !optionOwner.isOwn(m.letter) { skippingOptions = false }
        return skippingOptions
    }

    /// A whole option line: "B. Hide in the crates.", in the narrator's voice, a short breath before it.
    private func enqueueOption(_ line: String) {
        guard readOptions, !isSkipped(line), let spoken = OptionLine.spoken(line) else { return }   // still shown on screen
        add(spoken, profile: narratorProfile, mood: nil, narrator: true, pause: 0.35, option: true)
    }

    private func add(_ raw: String, profile: VoiceProfile, mood: String?, narrator: Bool, pause: Double, option: Bool = false) {
        let text = NarrationRules.clean(Self.speakable(raw))
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        var p = profile, m = mood
        if narrator {
            // The narrator keeps one voice: a mood only nudges the pace a little, never the timbre.
            p.speed *= Self.narratorPace(mood)
            m = nil
        }
        if text.count < 16 { m = nil }          // a mood on a word or two tends to garble it
        let seg = locked(Segment(text: text, profile: p, mood: m, pause: pause, option: option))
        lastAddedID = seg.id
        queue.append(seg)
        pump()
    }

    /// A gentle pace change for the narrator's mood, within about 6 percent.
    static func narratorPace(_ mood: String?) -> Double {
        guard let m = mood?.lowercased() else { return 1 }
        if ["urgent", "tense", "fast", "frantic", "excited", "panic"].contains(where: m.contains) { return 1.06 }
        if ["quiet", "somber", "sombre", "sad", "slow", "hushed", "whisper", "grave", "solemn"].contains(where: m.contains) { return 0.94 }
        return 1
    }

    // MARK: Voicing ahead, then playing

    private func pump() {
        isSpeaking = true
        if !producing && !queue.isEmpty {
            producing = true
            let gen = generation
            Task { await self.produce(gen) }
        }
        updatePreparing()
    }

    /// Voices the queued lines one after another, ahead of playback.
    private func produce(_ gen: Int) async {
        while gen == generation, let seg = takeNext() {
            let t0 = Date()
            producingSeg = seg
            producingSince = t0
            // Only lines from a voice that was already loaded say how fast it is (not ones that waited for a load).
            let measurable = turnUsesNeural[seg.profile.engine] != nil && warming.isEmpty
            var audio: TTSHost.Audio?
            var retries = 0
            if let t = await synthesisTask(seg, attempt: 0) { audio = await t.value }
            // One retry before a line is skipped, so a hiccup doesn't lose it.
            if audio == nil, turnUsesNeural[seg.profile.engine] == true, gen == generation,
               let t = await synthesisTask(seg, attempt: 1) {
                retries += 1
                audio = await t.value
                // Still nothing: this engine's lines are skipped for the rest of the turn, rather than waiting on
                // each. Not when the app merely left the screen: once it's back, the voice carries on.
                if audio == nil, !TTSHost.isPaused, UIApplication.shared.applicationState != .background {
                    turnUsesNeural[seg.profile.engine] = false
                }
            }
            var outcome = audio == nil ? "skipped" : "ok"
            // A clip that ran on, went silent or distorted is made again with a new seed, then skipped.
            if let a = audio, !clipLooksRight(a, seg) {
                audio = nil
                if seg.profile.engine != .kokoro, gen == generation, let t = await synthesisTask(seg, attempt: retries + 1) {
                    retries += 1
                    if let again = await t.value, clipLooksRight(again, seg) { audio = again }
                }
                outcome = audio == nil ? "odd audio, skipped" : "redone"
            }
            guard gen == generation else { return }
            producingSeg = nil
            producingSince = nil
            let seconds = audio.map { Double($0.samples.count) / Double(max($0.sampleRate, 1)) } ?? 0
            if audio != nil, outcome == "ok", measurable, retries == 0 {
                learn(kind(seg), synthSeconds: Date().timeIntervalSince(t0), audioSeconds: seconds, characters: seg.text.count)
            }
            NarrationLog.shared.add(.init(voice: Self.describe(seg.profile, anchor: seg.anchor), characters: seg.text.count,
                                          synthSeconds: Date().timeIntervalSince(t0), audioSeconds: seconds,
                                          retries: retries, outcome: outcome))
            if let a = audio { pendingTiming.append((seg.id, a, seg.text)) }
            ready.append(Prepared(seg: seg, audio: audio))
            updatePreparing()
            signal()
            startPlaybackIfReady()
        }
        guard gen == generation else { return }
        producing = false
        // Word timings use speech recognition, which would slow the voices down, so it waits until they're done.
        startTimings()
        updatePreparing()
        signal()
        startPlaybackIfReady()
        checkFinished()
    }

    private func clipLooksRight(_ audio: TTSHost.Audio, _ seg: Segment) -> Bool {
        let stats = NarrationRules.stats(samples: audio.samples, sampleRate: audio.sampleRate)
        let speed = seg.profile.engine == .kokoro ? seg.profile.speed : 1     // Kokoro applies its speed itself
        return NarrationRules.clipLooksRight(stats, characters: seg.text.count, speed: speed, lenient: seg.option)
    }

    private static func describe(_ p: VoiceProfile, anchor: VoiceProfile?) -> String {
        if let a = anchor { return "Qwen3 \(a.voice) (steady)" }
        return p.engine == .apple ? "Apple" : "\(p.engine.displayName) \(p.voice)"
    }

    /// Whether enough is voiced to start playing, by the "Start reading when" setting.
    private var startMode: NarrationStart {
        let neural = narratorProfile.engine.isNeural || castUsesNeural
        return previewing || !neural ? .rightAway : NarrationStart.saved
    }

    private var bufferDone: Bool {
        let allIn = turnClosed && queue.isEmpty && !producing
        switch startMode {
        case .smart: return allIn || smartDelay() <= 0.05
        case .rightAway: return true
        case .firstParagraph: return allIn || ready.contains { paragraphEnds.contains($0.seg.id) }
        case .wholeTurn: return allIn
        }
    }

    private func startPlaybackIfReady() {
        if playing { signal(); return }
        guard !ready.isEmpty, playbackStarted || bufferDone else { scheduleRecheck(); return }
        paceTimer?.cancel()
        paceTimer = nil
        if !playbackStarted && !previewing { NarrationLog.shared.lastWait = Date().timeIntervalSince(turnStart) }
        playbackStarted = true
        preparing = nil
        playing = true
        let gen = generation
        Task { await self.playLoop(gen) }
    }

    private func updatePreparing() {
        guard !playbackStarted, !previewing, producing || !queue.isEmpty || !ready.isEmpty, !bufferDone else {
            if preparing != nil { preparing = nil }
            return
        }
        let total = ready.count + queue.count + (producing ? 1 : 0)
        preparing = Preparing(ready: ready.count, total: max(total, 1), textDone: turnClosed,
                              startsIn: startMode == .smart ? smartDelay() : nil)
    }

    // MARK: Smart start

    /// Which pace a line goes at: its engine's, or an Apple voice's ("apple" also for a skipped line's guess).
    private func kind(_ seg: Segment) -> String {
        let e = seg.profile.engine
        guard e.isNeural, turnUsesNeural[e] != false else { return "apple" }
        return e.rawValue
    }

    private func pace(_ kind: String) -> VoicePace { paces[kind] ?? VoicePace.seed(kind) }

    private func learn(_ kind: String, synthSeconds: Double, audioSeconds: Double, characters: Int) {
        paces[kind] = pace(kind).updated(synthSeconds: synthSeconds, audioSeconds: audioSeconds, characters: characters)
        savePaces()
    }

    private func savePaces() {
        if let data = try? JSONEncoder().encode(paces) { UserDefaults.standard.set(data, forKey: VoicePace.key) }
    }

    private func playSeconds(_ item: Prepared) -> Double {
        let seg = item.seg
        if turnSilent.contains(seg.profile.engine) { return 0 }
        let failed = seg.profile.engine.isNeural && turnUsesNeural[seg.profile.engine] == false
        if let a = item.audio, !failed {
            let speed = seg.profile.engine == .kokoro ? 1.0 : min(max(seg.profile.speed, 0.5), 2.0)
            return Double(a.samples.count) / Double(max(a.sampleRate, 1)) / speed
        }
        if seg.profile.engine.isNeural { return 0 }        // skipped
        return Double(seg.text.count) * pace("apple").perCharacter
    }

    private func predicted(_ seg: Segment, characters: Int? = nil) -> NarrationPacing.Line {
        let p = pace(kind(seg))
        let duration = Double(characters ?? seg.text.count) * p.perCharacter
        return NarrationPacing.Line(duration: duration, synth: p.realTime * duration)
    }

    /// Seconds until playback can start without the reading catching up with the voices: lines ready now,
    /// the one being made, the ones waiting and, while the DM is still writing, about one more paragraph.
    private func smartDelay() -> Double {
        var lines = ready.map { NarrationPacing.Line(duration: playSeconds($0), synth: 0) }
        if let seg = producingSeg {
            var line = predicted(seg)
            line.synth = max(0, line.synth - (producingSince.map { Date().timeIntervalSince($0) } ?? 0))
            lines.append(line)
        }
        lines += queue.map { predicted($0) }
        if !turnClosed {
            lines.append(predicted(locked(Segment(text: "", profile: narratorProfile, mood: nil, pause: 0)),
                                   characters: NarrationPacing.paragraphGuess))
        }
        return NarrationPacing.startDelay(lines)
    }

    /// Smart start: looks again once enough should be made, so it starts on time even when nothing else happens.
    private func scheduleRecheck() {
        guard startMode == .smart, !playbackStarted, producing || !queue.isEmpty || !ready.isEmpty else { return }
        let wait = min(max(smartDelay(), 0.2), 3)
        let gen = generation
        paceTimer?.cancel()
        paceTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self, gen == self.generation else { return }
            self.updatePreparing()
            self.startPlaybackIfReady()
        }
    }

    private func playLoop(_ gen: Int) async {
        while gen == generation {
            if ready.isEmpty {
                if turnClosed && queue.isEmpty && !producing { break }
                // The reading caught up with the voice (between lines, never mid-word): it's slower than
                // expected on this phone, so the next turn waits a little longer.
                if startMode == .smart, let seg = producingSeg, stalledOn != seg.id {
                    stalledOn = seg.id
                    let k = kind(seg)
                    if k != "apple" { paces[k] = pace(k).slower(); savePaces() }
                }
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in wake = OnceContinuation(c) }
                continue
            }
            let item = ready.removeFirst()
            await play(item, gen)
            if gen == generation { reading = nil }
        }
        guard gen == generation else { return }
        playing = false
        checkFinished()
    }

    private func signal() {
        let w = wake
        wake = nil
        w?.resume()
    }

    private func play(_ item: Prepared, _ gen: Int) async {
        let seg = item.seg
        var pause = seg.pause
        // A short, even breath when the voice changes, so speakers don't run into each other.
        if let last = lastPlayed, last.voice != seg.profile.voice || last.engine != seg.profile.engine { pause = max(pause, 0.15) }
        lastPlayed = seg.profile
        if pause > 0 { try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000)) }
        guard gen == generation else { return }
        if turnSilent.contains(seg.profile.engine) { return }       // its voice is still downloading
        // An engine that failed later in the turn is skipped for the rest of it, not played for half of it.
        let failed = seg.profile.engine.isNeural && turnUsesNeural[seg.profile.engine] == false
        if let audio = item.audio, !failed {
            let kokoro = seg.profile.engine == .kokoro      // Kokoro already applied the speed itself
            let speed = kokoro ? 1.0 : min(max(seg.profile.speed, 0.5), 2.0)
            let seconds = Double(audio.samples.count) / Double(max(audio.sampleRate, 1)) / speed
            let line = Reading(text: seg.text, started: Date(), duration: seconds)
            reading = line
            currentLine = (seg.id, line.id, speed)
            if timings[seg.id] == nil, !producing, let i = pendingTiming.firstIndex(where: { $0.id == seg.id }) {
                let p = pendingTiming.remove(at: i)
                timings[seg.id] = startTiming(p.audio, text: p.text)
            }
            attachWords()
            await player.play(audio, speed: speed, pitch: seg.profile.pitch)
            currentLine = nil
        } else if !seg.profile.engine.isNeural {
            reading = Reading(text: seg.text, started: Date(), fraction: 0)
            await speakApple(seg)
        }
        // A neural line without audio is skipped: no other voice reads it, and its text stays on screen.
    }

    /// Word timings for every voiced line still to play, worked out one at a time.
    private func startTimings() {
        for p in pendingTiming where timings[p.id] == nil {
            if let t = startTiming(p.audio, text: p.text) { timings[p.id] = t }
        }
        pendingTiming.removeAll()
        attachWords()
    }

    /// Gives the line being read its word timings once they're known.
    private func attachWords() {
        guard let c = currentLine, let timing = timings.removeValue(forKey: c.segID) else { return }
        Task {
            guard let w = await timing.value, self.reading?.id == c.lineID else { return }
            self.reading?.words = w.map { $0 / c.speed }
        }
    }

    private func checkFinished() {
        guard turnClosed, !announced, queue.isEmpty, ready.isEmpty, !producing, !playing else { return }
        announced = true
        finished()
    }

    /// Loads a character's (or the narrator's) neural voice ahead of their first line, without pushing other
    /// voices out of memory. If it can't fit, that voice's lines are skipped for the turn.
    private func warm(_ profile: VoiceProfile) {
        let p = locked(Segment(text: "", profile: profile, mood: nil, pause: 0)).profile
        let engine = p.engine
        guard engine.isNeural, !TTSHost.isDisabled(engine), ThisPhone.mayRun(.neuralVoices), let repo = repos[engine], TTSHost.wasDownloaded(repo),
              UIApplication.shared.applicationState != .background, !warming.contains(repo) else { return }
        warming.insert(repo)
        Task {
            if !(await TTSHost.shared.isReady(engine, repo: repo)) { try? await TTSHost.shared.prepare(engine, repo: repo) }
            self.warming.remove(repo)
        }
    }

    /// Starts neural synthesis for a line, or returns nil when the line is skipped.
    private func synthesisTask(_ seg: Segment, attempt: Int) async -> Task<TTSHost.Audio?, Never>? {
        let engine = seg.profile.engine
        // A phone that doesn't make voices itself (Settings > On this phone) skips the line, as when a voice fails.
        guard engine.isNeural, !TTSHost.isDisabled(engine), ThisPhone.mayRun(.neuralVoices), let repo = repos[engine] else { return nil }
        // iOS doesn't let apps use the GPU in the background.
        guard UIApplication.shared.applicationState != .background, !TTSHost.isPaused else { return nil }
        // The chosen voice, never another one. A voice still downloading doesn't hold up the reading: its lines
        // are shown but not read until it's on the phone, and the first turn after that reads normally. A voice
        // that's on the phone is waited for while it loads. Decided once per turn per engine.
        if turnUsesNeural[engine] == nil {
            let ready = await TTSHost.shared.isReady(engine, repo: repo)
            if !ready && !seg.waitForModel && !TTSHost.wasDownloaded(repo) {
                turnUsesNeural[engine] = false
                turnSilent.insert(engine)
                prepareInBackground(engine, repo: repo)
                PhoneStats.used(.narrationSkipped)
                onNotice?("The \(engine.displayName) voice is downloading. Until it's ready, its lines are shown but not read.")
                return nil
            }
            turnUsesNeural[engine] = true
            if !ready {
                onNotice?("Loading the \(engine.displayName) voice.")
            }
        }
        guard turnUsesNeural[engine] == true else { return nil }
        // Story lines wait for a model that's on the phone but don't push other voices out of memory;
        // previews may, since they're about one voice.
        let text = Pronunciation.respell(seg.text, pronunciations), profile = seg.profile, mood = seg.mood, evict = seg.waitForModel
        let task: Task<TTSHost.Audio?, Never>
        if let source = seg.anchor, let qwenRepo = repos[.qwen3] {
            task = Task { await TTSHost.shared.speakAnchored(text, source: source, qwenRepo: qwenRepo, cloneRepo: repo, evict: evict, attempt: attempt) }
        } else {
            task = Task { await TTSHost.shared.synthesize(text, profile: profile, mood: mood, repo: repo, wait: true, evict: evict, attempt: attempt) }
        }
        inflight = Array((inflight + [task]).suffix(8))
        return task
    }

    /// Downloads and loads a model without holding up the story. Its lines are skipped meanwhile.
    func prepareInBackground(_ engine: TTSEngine, repo: String) {
        guard !preparingEngines.contains(engine), !TTSHost.isDisabled(engine) else { return }
        let name = engine.displayName
        // A voice model is hundreds of megabytes or more: on mobile data it waits for Wi-Fi unless allowed.
        if !TTSHost.wasDownloaded(repo) && !DataSaver.mayDownloadBig {
            onNotice?("The \(name) voice waits for Wi-Fi to download. Its lines are shown but not read. To use mobile data, turn it on in Settings > Storage.")
            return
        }
        preparingEngines.insert(engine)
        onNotice?("Downloading the \(name) voice. Its lines are skipped until it's ready.")
        Task {
            do {
                try await TTSHost.shared.prepare(engine, repo: repo)
                self.onNotice?("The \(name) voice is ready.")
            } catch {
                self.onNotice?("The \(name) voice couldn't load, so its lines are skipped. \(error.localizedDescription)")
            }
            self.preparingEngines.remove(engine)
        }
    }

    private func speakApple(_ seg: Segment) async {
        let spoken = Pronunciation.forApple(seg.text, pronunciations)
        let u = AVSpeechUtterance(attributedString: spoken)
        appleUtterance = ObjectIdentifier(u)
        appleLength = max(1, spoken.length)
        u.voice = AVSpeechSynthesisVoice(identifier: seg.profile.voice) ?? Self.bestDefaultVoice()
        let r = rate * Float(seg.profile.speed)
        u.rate = min(max(r, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        u.pitchMultiplier = Float(min(max(seg.profile.pitch, 0.5), 2.0))
        let key = ObjectIdentifier(u)
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            appleWaiters[key] = OnceContinuation(c)
            synth.speak(u)
        }
    }

    private func finished() {
        isSpeaking = false
        reading = nil
        preparing = nil
        player.idle()
        onFinished?()
    }

    /// Word timings for a line, one recognition at a time.
    private func startTiming(_ audio: TTSHost.Audio, text: String) -> Task<[Double]?, Never>? {
        guard WordTimer.enabled, UserDefaults.standard.object(forKey: "highlightReading") as? Bool ?? true,
              !UIAccessibility.isVoiceOverRunning else { return nil }
        let before = lastTiming
        let t = Task { () -> [Double]? in
            _ = await before?.value
            return await WordTimer.align(audio, text: text)
        }
        lastTiming = t
        return t
    }

    // MARK: Text cleanup

    /// Removes `{key}` and `{key|mood}` speaker tags (for showing text on screen).
    nonisolated static func stripTags(_ s: String) -> String { StoryText.stripTags(s) }

    /// Removes markdown, brackets and tags, and reads "A) Run" as "A... Run".
    nonisolated static func speakable(_ s: String) -> String { StoryText.speakable(s) }

    nonisolated static func isOptionLine(_ s: String) -> Bool { StoryText.isOptionLine(s) }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in
            guard key == self.appleUtterance, var r = self.reading else { return }
            r.fraction = Double(range.location) / Double(self.appleLength)
            self.reading = r
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in self.appleWaiters.removeValue(forKey: key)?.resume() }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in self.appleWaiters.removeValue(forKey: key)?.resume() }
    }
}
