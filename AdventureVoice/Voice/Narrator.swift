import AVFoundation

/// Speaks narration with an on-device Apple voice, sentence by sentence while the reply is still streaming.
@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false

    var voiceIdentifier: String?
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    /// Called once everything queued has been spoken and `finishTurn()` was called.
    var onFinished: (() -> Void)?

    private let synth = AVSpeechSynthesizer()
    private var buffer = ""
    private var queued = 0
    private var turnClosed = true
    private var muted = false          // set once the hidden [[scene: ...]] line starts

    override init() {
        super.init()
        synth.delegate = self
    }

    // MARK: Voices

    /// English voices, best quality first. Premium and Enhanced voices must be downloaded in
    /// Settings > Accessibility > Read & Speak (Spoken Content) > Voices. Siri's own voices are
    /// not offered to third-party apps by iOS.
    static func availableVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }
            .sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
    }

    static func bestDefaultVoice() -> AVSpeechSynthesisVoice? {
        availableVoices().first { $0.quality == .premium } ?? availableVoices().first
    }

    // MARK: Streaming narration

    func beginTurn() {
        buffer = ""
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
        checkFinished()
    }

    /// Speak a whole block of text at once (used by "repeat").
    func speakAll(_ text: String) {
        stop()
        beginTurn()
        feed(text)
        finishTurn()
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        buffer = ""
        queued = 0
        isSpeaking = false
    }

    private func flush(all: Bool) {
        while let cut = Self.sentenceBoundary(in: buffer) {
            let sentence = String(buffer[..<cut])
            buffer = String(buffer[cut...])
            enqueue(sentence)
        }
        if all {
            enqueue(buffer)
            buffer = ""
        }
    }

    /// End of a sentence (. ! ? followed by whitespace) or a line break.
    private static func sentenceBoundary(in s: String) -> String.Index? {
        var prev: Character?
        for i in s.indices {
            let ch = s[i]
            if ch == "\n" { return s.index(after: i) }
            if let p = prev, ".!?…".contains(p), ch == " " { return s.index(after: i) }
            prev = ch
        }
        return nil
    }

    private func enqueue(_ raw: String) {
        let text = Self.speakable(raw)
        guard !text.isEmpty else { return }
        let u = AVSpeechUtterance(string: text)
        if let id = voiceIdentifier, let v = AVSpeechSynthesisVoice(identifier: id) {
            u.voice = v
        } else {
            u.voice = Self.bestDefaultVoice()
        }
        u.rate = rate
        if Self.isOptionLine(raw) { u.preUtteranceDelay = 0.35 }
        queued += 1
        isSpeaking = true
        synth.speak(u)
    }

    /// Removes markdown and brackets, and reads "A) Run" as "A... Run".
    static func speakable(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = t.firstMatch(of: #/^\**([ABC])[\)\.:]\**\s*/#) {
            t = "\(m.1)... " + String(t[m.range.upperBound...])
        }
        for junk in ["**", "*", "__", "#", "`", "[", "]"] { t = t.replacingOccurrences(of: junk, with: "") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isOptionLine(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespaces).firstMatch(of: #/^\**[ABC][\)\.:]/#) != nil
    }

    private func checkFinished() {
        if turnClosed && queued == 0 {
            isSpeaking = false
            onFinished?()
        }
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            self.queued = max(0, self.queued - 1)
            self.checkFinished()
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in
            self.queued = max(0, self.queued - 1)
        }
    }
}
