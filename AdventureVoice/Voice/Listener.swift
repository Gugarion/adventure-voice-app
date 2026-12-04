import AVFoundation
import Speech

/// Hands-free listening: on-device speech recognition that ends the reply after a pause.
/// GUESS: iOS 26 also has the newer SpeechAnalyzer API; SFSpeechRecognizer is used here because
/// it is long-established. Swapping later only touches this file.
@MainActor
final class Listener: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    private var tapInstalled = false

    var silenceTimeout: TimeInterval = 1.8
    var noSpeechTimeout: TimeInterval = 45
    var onFinal: ((String) -> Void)?
    var onGaveUp: (() -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silenceTimer: Task<Void, Never>?
    /// Text from earlier segments. After a short pause the recognizer can start a fresh segment,
    /// and its partial results then hold only the words since the pause, so earlier words are kept here.
    private var committed = ""
    private var lastPartial = ""
    private var interruptions: NSObjectProtocol?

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
        guard let recognizer, recognizer.isAvailable else {
            throw NSError(domain: "Listener", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech recognition isn't available right now."])
        }
        transcript = ""
        committed = ""
        lastPartial = ""
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = ["A", "B", "C", "option A", "option B", "option C", "repeat", "status", "recap", "end chapter", "framework note"]
        request = req

        // The session must allow recording before the mic is asked for its format. Right after the story's voice
        // stops, it can report no format at all (0 Hz), and putting a tap on that ends the app (MicRules).
        AudioSessionSetup.configure()
        // A fresh engine each time: one kept from an earlier listen still has the mic's format from then, and
        // after the story's voice played (or the route changed) that no longer matches, which also ends the app.
        if engine.isRunning { engine.stop() }
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard MicRules.isUsable(sampleRate: format.sampleRate, channels: format.channelCount) else {
            request = nil
            throw NSError(domain: "Listener", code: 2, userInfo: [NSLocalizedDescriptionKey: MicRules.notReady])
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(for: req))
        tapInstalled = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            tapInstalled = false
            request = nil
            throw error
        }
        isListening = true

        task = recognizer.recognitionTask(with: req, resultHandler: Self.resultHandler { [weak self] text, isFinal, failed in
            guard let self, self.isListening else { return }
            if let text {
                self.absorb(text)
                self.armSilenceTimer(self.silenceTimeout)
                if isFinal { self.finish() }
            } else if failed {
                self.finish()
            }
        })
        armSilenceTimer(noSpeechTimeout)
    }

    /// Stops listening and delivers what was heard (if anything).
    func finish() {
        guard isListening else { return }
        let heard = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stop()
        if heard.isEmpty { onGaveUp?() } else { onFinal?(heard) }
    }

    /// Stops listening and throws away what was heard.
    func stop() {
        silenceTimer?.cancel()
        silenceTimer = nil
        if engine.isRunning { engine.stop() }
        // Only touch the input node if a tap was installed: asking for it on an engine that never ran
        // brings up the microphone hardware and reconfigures audio, which can stall the main thread
        // while narration is playing (seen as a frozen keyboard when tapping the text box mid-narration).
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        isListening = false
    }

    // These run on audio/recognition threads, so they're built outside the main actor.
    nonisolated private static func tapBlock(for req: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in req.append(buffer) }
    }

    nonisolated private static func resultHandler(
        _ deliver: @escaping @MainActor (String?, Bool, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in deliver(text, isFinal, failed) }
        }
    }

    /// Merges a partial result into the transcript, keeping words from earlier segments.
    private func absorb(_ text: String) {
        if Self.isNewSegment(text, after: lastPartial) {
            committed = Self.join(committed, lastPartial)
        }
        lastPartial = text
        transcript = Self.join(committed, text)
    }

    /// A partial that no longer starts with the last one's opening words means the recognizer
    /// began a new segment rather than revising the old one.
    nonisolated static func isNewSegment(_ text: String, after old: String) -> Bool {
        func plain(_ s: String) -> String {
            String(s.lowercased().unicodeScalars.filter { !CharacterSet.punctuationCharacters.contains($0) })
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let o = plain(old)
        let t = plain(text)
        guard !o.isEmpty, !t.isEmpty else { return false }
        let words = o.split(separator: " ")
        let opening = words.prefix(2).joined(separator: " ")
        return !t.hasPrefix(opening) && (t.count < o.count || words.count >= 3)
    }

    nonisolated static func join(_ a: String, _ b: String) -> String {
        let a = a.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = b.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + b
    }

    private func armSilenceTimer(_ seconds: TimeInterval) {
        silenceTimer?.cancel()
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }
}
