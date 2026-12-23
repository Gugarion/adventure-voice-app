import AVFoundation
import Speech

/// Hands-free listening: on-device speech recognition that ends the reply after a pause.
/// GUESS: iOS 26 also has the newer SpeechAnalyzer API; SFSpeechRecognizer is used here because
/// it is long-established. Swapping later only touches this file.
@MainActor
final class Listener: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    @Published private(set) var state = ListenState.waiting
    /// How loud the player is. It changes many times a second, so only the small picture of it watches it.
    let meter = MicMeter()
    private var tapInstalled = false

    var silenceTimeout: TimeInterval = 1.8
    var noSpeechTimeout: TimeInterval = 45
    var onFinal: ((String) -> Void)?
    var onGaveUp: (() -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var engine = AVAudioEngine()
    private let feed = MicFeed()
    private var task: SFSpeechRecognitionTask?
    private var round = 0                    // which recogniser the results belong to; late ones are ignored
    private var roundHeard = false           // whether this one heard any words
    private var emptyRounds = 0              // how many in a row ended without a word
    private var words = HeardWords()
    private var pause = TalkPause(now: 0)
    private var clock: Task<Void, Never>?
    private var flush: Task<Void, Never>?    // waiting for the last words after the mic closed
    private var interruptions: NSObjectProtocol?
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init() {
        // A call or lost headphones ends listening: what was heard so far is delivered, or it gives up.
        interruptions = NotificationCenter.default.addObserver(forName: .storyAudioInterrupted, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
    }

    static func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        return speech && mic
    }

    func start() throws {
        guard !isListening else { return }
        guard recognizer?.isAvailable == true else {
            throw NSError(domain: "Listener", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech recognition isn't available right now."])
        }
        transcript = ""
        words = HeardWords()
        emptyRounds = 0
        state = .waiting

        // The session must allow recording before the mic is asked for its format. Right after the story's voice
        // stops, it can report no format at all (0 Hz), and putting a tap on that ends the app (MicRules).
        AudioSessionSetup.configure()
        // A fresh engine each time: one kept from an earlier listen still has the mic's format from then, and
        // after the story's voice played (or the route changed) that no longer matches, which also ends the app.
        closeMic()
        engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard MicRules.isUsable(sampleRate: format.sampleRate, channels: format.channelCount) else {
            throw NSError(domain: "Listener", code: 2, userInfo: [NSLocalizedDescriptionKey: MicRules.notReady])
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(for: feed))
        tapInstalled = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            tapInstalled = false
            throw error
        }
        isListening = true
        pause = TalkPause(now: Self.now)
        recognize()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    /// Starts a recogniser on the open mic. It can end by itself (after a pause, after a minute, or with an
    /// error); while the mic is open the next one takes over, and the words so far stay.
    private func recognize() {
        guard let recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = ["A", "B", "C", "option A", "option B", "option C", "repeat", "status", "recap", "end chapter", "framework note"]
        round += 1
        roundHeard = false
        let mine = round
        feed.send(to: req)
        task = recognizer.recognitionTask(with: req, resultHandler: Self.resultHandler { [weak self] text, segmentEnded, ended in
            guard let self, self.isListening, self.round == mine else { return }
            if let text, !text.isEmpty { self.heard(text, segmentEnded: segmentEnded, final: ended || self.state == .finishing) }
            if ended { self.recognizerEnded() }
        })
    }

    private func heard(_ text: String, segmentEnded: Bool, final: Bool) {
        roundHeard = true
        let now = Self.now
        words.hear(text, afterPause: pause.lastWords.map { now - $0 > 1 } ?? false, final: final)
        if segmentEnded { words.pause() }
        pause.heardWords(at: now)
        transcript = words.text
    }

    private func recognizerEnded() {
        words.keep()
        if state == .finishing { deliver(); return }
        emptyRounds = roundHeard ? 0 : emptyRounds + 1
        // One that keeps failing without a word isn't coming back: deliver what there is.
        guard emptyRounds < 5 else { deliver(); return }
        recognize()
    }

    /// Several times a second: how loud it is, and whether the player has stopped talking.
    private func tick() {
        guard isListening, state != .finishing else { return }
        let now = Self.now
        if let level = feed.takeLevel() {
            pause.heardSound(level, at: now)
            meter.loudness = pause.loudness(level)
        }
        let next = ListenState.of(heardAnything: pause.lastWords != nil, quiet: pause.quiet(at: now), silence: silenceTimeout)
        if next != state { state = next }
        if pause.isOver(at: now, silence: silenceTimeout, nothing: noSpeechTimeout) { finish() }
    }

    /// Closes the mic, waits a moment for the last words, and delivers what was heard (if anything).
    func finish() {
        guard isListening, state != .finishing else { return }
        state = .finishing
        clock?.cancel()
        clock = nil
        closeMic()
        feed.end()
        flush = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.deliver()
        }
    }

    private func deliver() {
        guard isListening else { return }
        let heard = words.text
        stop()
        if heard.isEmpty { onGaveUp?() } else { onFinal?(heard) }
    }

    /// Stops listening and throws away what was heard.
    func stop() {
        clock?.cancel()
        clock = nil
        flush?.cancel()
        flush = nil
        closeMic()
        feed.end()
        round += 1
        task?.cancel()
        task = nil
        meter.loudness = 0
        state = .waiting
        isListening = false
    }

    private func closeMic() {
        if engine.isRunning { engine.stop() }
        // Only touch the input node if a tap was installed: asking for it on an engine that never ran
        // brings up the microphone hardware and reconfigures audio, which can stall the main thread
        // while narration is playing (seen as a frozen keyboard when tapping the text box mid-narration).
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }

    // These run on audio/recognition threads, so they're built outside the main actor.
    nonisolated private static func tapBlock(for feed: MicFeed) -> AVAudioNodeTapBlock {
        { buffer, _ in feed.take(buffer) }
    }

    nonisolated private static func resultHandler(
        _ deliver: @escaping @MainActor (String?, Bool, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let segmentEnded = result?.speechRecognitionMetadata != nil      // set as a stretch of speech ends
            let ended = result?.isFinal == true || error != nil
            Task { @MainActor in deliver(text, segmentEnded, ended) }
        }
    }
}

/// How loud the player is, 0 to 1.
@MainActor
final class MicMeter: ObservableObject {
    @Published var loudness = 0.0
}

/// Passes the mic's sound to whichever recogniser is listening now, and measures how loud it is.
/// The sound arrives on the audio thread, so everything here is behind a lock.
private final class MicFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var loudest: Float?             // nil until some sound arrives

    func send(to new: SFSpeechAudioBufferRecognitionRequest) { swap(new) }
    func end() { swap(nil) }

    private func swap(_ new: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let old = request
        request = new
        lock.unlock()
        old?.endAudio()
    }

    func take(_ buffer: AVAudioPCMBuffer) {
        var level: Float = 0
        if let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            level = (sum / Float(buffer.frameLength)).squareRoot()
        }
        lock.lock()
        loudest = max(loudest ?? 0, level)
        let now = request
        lock.unlock()
        now?.append(buffer)
    }

    /// The loudest moment since the last look, in decibels, or nil when the mic passed nothing on since then.
    func takeLevel() -> Double? {
        lock.lock()
        defer { loudest = nil; lock.unlock() }
        return loudest.map { 20 * log10(Double(max($0, 0.000_001))) }
    }
}
