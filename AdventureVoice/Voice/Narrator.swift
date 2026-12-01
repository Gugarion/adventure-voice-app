import AVFoundation
import UIKit

/// Speaks the DM's reply sentence by sentence while it is still streaming, giving each speaker their own voice.
///
/// The DM marks who is talking with tags such as `{mira|panicked}` (character key and an optional mood).
/// `{narrator}` or a new line switches back to the narrator. Tags are never spoken or shown.
/// Each line is voiced by Kokoro, Qwen3-TTS or an Apple voice, depending on that speaker's profile.
/// If a neural voice isn't ready (still downloading, not enough memory, app in the background),
/// that line uses an Apple voice instead, so narration never stops.
@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false
    /// The line being read right now, for highlighting it on screen as it's spoken.
    @Published private(set) var reading: Reading?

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

    /// Apple voice used when the narrator's own engine can't be used.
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
    /// Short, readable messages, such as "Downloading the Kokoro voice".
    var onNotice: ((String) -> Void)?

    var narratorProfile = VoiceProfile(engine: .apple, voice: "")
    /// Returns the voice for a character key from a `{key|mood}` tag.
    var resolveVoice: ((String) -> VoiceProfile)?
    /// Hugging Face model repo for each neural engine.
    var repos: [TTSEngine: String] = [:]

    private struct Segment {
        var text: String
        var profile: VoiceProfile
        var mood: String?
        var pause: Double          // seconds of silence before it
        var waitForModel = false   // previews wait for a download; the story never does
        var isNarrator = false
        var id = UUID()
        var anchor: VoiceProfile?  // a locked Qwen3 voice: the profile its anchor is made from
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
    private func takeNext() -> Segment? {
        guard !queue.isEmpty else { return nil }
        var seg = queue.removeFirst()
        while let next = queue.first, next.pause == 0, next.profile == seg.profile, next.mood == seg.mood,
              next.anchor == seg.anchor, next.waitForModel == seg.waitForModel, seg.text.count + next.text.count < 300 {
            seg.text += " " + next.text
            queue.removeFirst()
        }
        return seg
    }

    private let synth = AVSpeechSynthesizer()
    private let player = NeuralAudioPlayer()
    private var buffer = ""
    private var speaker: String?       // nil = narrator
    private var mood: String?
    /// After a speaker tag: true when their words are in quotes (then only the quoted words are theirs and
    /// the rest is narration), false when the DM didn't quote them, nil until the first text after the tag.
    private var quoteMode: Bool?
    private var inQuote = false
    /// For each engine, whether this turn uses it or its Apple stand-in. Decided once per turn, so a voice
    /// never switches to the stand-in halfway through (for example while another model is loading).
    private var turnUsesNeural: [TTSEngine: Bool] = [:]
    private var queue: [Segment] = []
    private var running = false
    private var generation = 0
    private var turnClosed = true
    private var muted = false          // set once the hidden [[scene: ...]] line starts
    private var appleWaiters: [ObjectIdentifier: OnceContinuation] = [:]
    private var preparing: Set<TTSEngine> = []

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
        speaker = nil
        mood = nil
        quoteMode = nil
        inQuote = false
        turnUsesNeural = [:]
        muted = false
        turnClosed = false
    }

    func feed(_ delta: String) {
        guard !muted else { return }
        buffer += delta
        if let r = buffer.range(of: "[[") {           // the scene line is never spoken
            buffer = String(buffer[..<r.lowerBound])
            muted = true
            flush(all: true)
            return
        }
        flush(all: false)
    }

    func finishTurn() {
        flush(all: true)
        turnClosed = true
        if !running && queue.isEmpty { finished() }
    }

    /// Speak a whole block of text at once (used by "repeat").
    func speakAll(_ text: String) {
        stop()
        beginTurn()
        feed(text)
        finishTurn()
    }

    /// Plays one line in a given voice, downloading its model first if needed (used by voice settings).
    func preview(_ text: String, profile: VoiceProfile) {
        stop()
        turnClosed = false
        turnUsesNeural = [:]
        queue.append(locked(Segment(text: text, profile: profile, mood: nil, pause: 0, waitForModel: true)))
        pump()
        turnClosed = true
    }

    private let briefSynth = AVSpeechSynthesizer()

    /// A short spoken notice ("Sending.", an error) in the Apple narrator voice, apart from the story:
    /// no highlighting, and it doesn't count as the narration finishing.
    func sayBrief(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier ?? "") ?? Self.bestDefaultVoice()
        u.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        briefSynth.stopSpeaking(at: .immediate)
        briefSynth.speak(u)
    }

    func stop() {
        generation += 1
        queue.removeAll()
        buffer = ""
        running = false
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
            let tagStart = buffer.firstIndex(of: "{")
            let before = buffer[..<(tagStart ?? buffer.endIndex)]
            if let (cut, newline) = Self.sentenceBoundary(in: before) {
                enqueue(String(buffer[..<cut]))
                buffer = String(buffer[cut...])
                if newline { speaker = nil; mood = nil; quoteMode = nil; inQuote = false }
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
        if option && !readOptions { return }        // they still show on screen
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

    private func add(_ raw: String, profile: VoiceProfile, mood: String?, narrator: Bool, pause: Double) {
        let text = Self.speakable(raw)
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        var p = profile, m = mood
        if narrator {
            // The narrator keeps one voice: a mood only nudges the pace a little, never the timbre.
            p.speed *= Self.narratorPace(mood)
            m = nil
        }
        if text.count < 16 { m = nil }          // a mood on a word or two tends to garble it
        queue.append(locked(Segment(text: text, profile: p, mood: m, pause: pause, isNarrator: narrator)))
        pump()
    }

    /// A gentle pace change for the narrator's mood, within about 6 percent.
    static func narratorPace(_ mood: String?) -> Double {
        guard let m = mood?.lowercased() else { return 1 }
        if ["urgent", "tense", "fast", "frantic", "excited", "panic"].contains(where: m.contains) { return 1.06 }
        if ["quiet", "somber", "sombre", "sad", "slow", "hushed", "whisper", "grave", "solemn"].contains(where: m.contains) { return 0.94 }
        return 1
    }

    // MARK: Playing the queue

    private func pump() {
        isSpeaking = true
        guard !running else { return }
        running = true
        let gen = generation
        Task { await self.drain(gen) }
    }

    private func drain(_ gen: Int) async {
        var prefetched: (seg: Segment, task: Task<TTSHost.Audio?, Never>?)?
        while gen == generation {
            let seg: Segment
            var audio: TTSHost.Audio?
            if let p = prefetched {
                seg = p.seg
                audio = await p.task?.value
            } else {
                guard let s = takeNext() else { break }
                seg = s
                if let t = await synthesisTask(seg) { audio = await t.value }
            }
            // One retry before a line falls back, so a hiccup doesn't change the voice mid-turn.
            if audio == nil, turnUsesNeural[seg.profile.engine] == true, gen == generation,
               let t = await synthesisTask(seg) {
                audio = await t.value
                // Still nothing: use the stand-in for the rest of this turn rather than flip back and forth.
                if audio == nil { turnUsesNeural[seg.profile.engine] = false }
            }
            prefetched = nil
            guard gen == generation else { return }
            // Synthesize the next line while this one plays (one at a time, so the model is never shared),
            // and work out its word timings as soon as its audio is there.
            if let next = takeNext() {
                let task = await synthesisTask(next)
                if let task {
                    timings[next.id] = Task { [weak self] in
                        guard let audio = await task.value else { return nil }
                        return await self?.startTiming(audio, text: next.text)?.value
                    }
                }
                prefetched = (next, task)
            }
            guard gen == generation else { return }

            if seg.pause > 0 { try? await Task.sleep(nanoseconds: UInt64(seg.pause * 1_000_000_000)) }
            if let audio {
                let kokoro = seg.profile.engine == .kokoro      // Kokoro already applied the speed itself
                let speed = kokoro ? 1.0 : min(max(seg.profile.speed, 0.5), 2.0)
                let seconds = Double(audio.samples.count) / Double(max(audio.sampleRate, 1)) / speed
                let line = Reading(text: seg.text, started: Date(), duration: seconds)
                reading = line
                if let timing = timings.removeValue(forKey: seg.id) ?? startTiming(audio, text: seg.text) {
                    Task {
                        guard let w = await timing.value, self.reading?.id == line.id else { return }
                        self.reading?.words = w.map { $0 / speed }
                    }
                }
                await player.play(audio, speed: speed, pitch: seg.profile.pitch)
            } else {
                reading = Reading(text: seg.text, started: Date(), fraction: 0)
                await speakApple(seg)
            }
            if gen == generation { reading = nil }
        }
        guard gen == generation else { return }
        running = false
        if turnClosed { finished() }
    }

    /// Starts neural synthesis for a line, or returns nil when it should use an Apple voice.
    private func synthesisTask(_ seg: Segment) async -> Task<TTSHost.Audio?, Never>? {
        let engine = seg.profile.engine
        guard engine.isNeural, !TTSHost.isDisabled(engine), let repo = repos[engine] else { return nil }
        // iOS doesn't let apps use the GPU in the background.
        guard UIApplication.shared.applicationState != .background, !TTSHost.isPaused else { return nil }
        // Decide once per turn per engine: the neural voice (waiting for it if it's on the phone already)
        // or its Apple stand-in for the whole turn. Switching mid-turn is what made voices drift.
        if turnUsesNeural[engine] == nil {
            let ready = await TTSHost.shared.isReady(engine, repo: repo)
            turnUsesNeural[engine] = ready || seg.waitForModel || TTSHost.wasDownloaded(repo)
            if !ready && seg.waitForModel {
                onNotice?("Getting the \(engine.displayName) voice ready. The first time, it downloads the model.")
            } else if !ready && turnUsesNeural[engine] == false {
                prepareInBackground(engine, repo: repo)
            }
        }
        guard turnUsesNeural[engine] == true else { return nil }
        // Story lines wait for a model that's on the phone but don't push other voices out of memory;
        // previews may, since they're about one voice.
        let text = Pronunciation.respell(seg.text, pronunciations), profile = seg.profile, mood = seg.mood, evict = seg.waitForModel
        let task: Task<TTSHost.Audio?, Never>
        if let source = seg.anchor, let qwenRepo = repos[.qwen3] {
            task = Task { await TTSHost.shared.speakAnchored(text, source: source, qwenRepo: qwenRepo, cloneRepo: repo, evict: evict) }
        } else {
            task = Task { await TTSHost.shared.synthesize(text, profile: profile, mood: mood, repo: repo, wait: true, evict: evict) }
        }
        inflight = Array((inflight + [task]).suffix(8))
        return task
    }

    /// Downloads and loads a model without holding up the story. Apple voices fill in meanwhile.
    func prepareInBackground(_ engine: TTSEngine, repo: String) {
        guard !preparing.contains(engine), !TTSHost.isDisabled(engine) else { return }
        preparing.insert(engine)
        let name = engine.displayName
        onNotice?("Downloading the \(name) voice. Apple voices read until it's ready.")
        Task {
            do {
                try await TTSHost.shared.prepare(engine, repo: repo)
                self.onNotice?("The \(name) voice is ready.")
            } catch {
                self.onNotice?("The \(name) voice couldn't load, so Apple voices are used. \(error.localizedDescription)")
            }
            self.preparing.remove(engine)
        }
    }

    private func speakApple(_ seg: Segment) async {
        let spoken = Pronunciation.forApple(seg.text, pronunciations)
        let u = AVSpeechUtterance(attributedString: spoken)
        appleUtterance = ObjectIdentifier(u)
        appleLength = max(1, spoken.length)
        let id = seg.profile.engine == .apple ? seg.profile.voice
            : seg.isNarrator ? voiceIdentifier : appleStandIn(for: seg.anchor ?? seg.profile)
        u.voice = AVSpeechSynthesisVoice(identifier: id ?? "") ?? Self.bestDefaultVoice()
        let r = rate * Float(seg.profile.speed)
        u.rate = min(max(r, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        u.pitchMultiplier = Float(min(max(seg.profile.pitch, 0.5), 2.0))
        let key = ObjectIdentifier(u)
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            appleWaiters[key] = OnceContinuation(c)
            synth.speak(u)
        }
    }

    /// An Apple voice to stand in for a neural one: the narrator's Apple voice, or one of the same gender.
    private func appleStandIn(for p: VoiceProfile) -> String? {
        if p == narratorProfile { return voiceIdentifier }
        let female = VoiceCatalog.options(for: p.engine).first { $0.id == p.voice }?.female
        let voices = Self.availableVoices().filter { female == nil || ($0.gender == .female) == female! }
        guard !voices.isEmpty else { return voiceIdentifier }
        let best = voices.filter { $0.quality == voices[0].quality }
        let hash = p.voice.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7fffffff }
        return best[hash % best.count].identifier
    }

    private func finished() {
        isSpeaking = false
        reading = nil
        player.idle()
        onFinished?()
    }

    /// Word timings for a line, one recognition at a time.
    private func startTiming(_ audio: TTSHost.Audio, text: String) -> Task<[Double]?, Never>? {
        guard WordTimer.enabled, UserDefaults.standard.object(forKey: "highlightReading") as? Bool ?? true else { return nil }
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
    nonisolated static func stripTags(_ s: String) -> String {
        guard s.contains("{") else { return s }
        return s.replacing(#/\{[A-Za-z0-9_\- ]{1,40}(\|[^{}\n]{0,60})?\}/#, with: "")
    }

    /// Removes markdown, brackets and tags, and reads "A) Run" as "A... Run".
    nonisolated static func speakable(_ s: String) -> String {
        var t = stripTags(s).trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = t.firstMatch(of: #/^\**([ABC])[\)\.:]\**\s*/#) {
            t = "\(m.1)... " + String(t[m.range.upperBound...])
        }
        for junk in ["**", "*", "__", "#", "`", "[", "]", "{", "}"] { t = t.replacingOccurrences(of: junk, with: "") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func isOptionLine(_ s: String) -> Bool {
        stripTags(s).trimmingCharacters(in: .whitespaces).firstMatch(of: #/^\**[ABC][\)\.:]/#) != nil
    }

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
