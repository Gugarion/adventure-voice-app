import AudioToolbox
import Combine
import Foundation
import UIKit

/// Something said aloud that the app acts on itself instead of sending it to the story.
/// The host's phone and joined phones understand the same commands.
enum VoiceCommand: Equatable {
    case repeatLast
    case handsFreeOff
    case stopReading
    case skip
    case vote(Bool)              // in a skip vote: true to skip, false to keep going
    case nextChapter
    case resolve                 // encounter mode: resolve the round now
    case ask(String)             // "ask the DM, who is Mira?"
    case option(String)          // "B", "option bee"
    case say(String)             // anything else goes to the story

    /// The commands, for the list in Settings.
    static let help: [(said: String, does: String)] = [
        ("\"A\", \"B\" or \"C\" (or \"option B\")", "Picks that option"),
        ("\"Repeat\" or \"say that again\"", "Reads the last turn again"),
        ("\"Ask the DM\" and a question", "Asks without changing the story; the answer is read out"),
        ("\"Skip this scene\"", "Asks to skip the current moment (everyone votes at a table)"),
        ("\"Vote skip\" or \"keep going\"", "Your vote when someone asked to skip"),
        ("\"Next chapter\"", "Starts the next chapter once one has ended (host)"),
        ("\"Resolve\"", "Encounter mode: the DM resolves the moves so far (host)"),
        ("\"Go quiet\" or \"hands-free off\"", "Stops listening automatically"),
        ("\"Stop reading\"", "Stops the narration"),
    ]

    private static let letters: [String: [String]] = [
        "A": ["a", "hey", "eh", "ay", "aye"],
        "B": ["b", "bee", "be"],
        "C": ["c", "see", "sea", "si"],
    ]

    /// Reads what was heard. `options` are the letters on screen now.
    static func parse(_ heard: String, options: [String] = [], inVote: Bool = false) -> VoiceCommand {
        let raw = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = raw.lowercased()
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            .replacingOccurrences(of: "-", with: " ")
        let plain = t.replacingOccurrences(of: "option ", with: "").replacingOccurrences(of: "choice ", with: "")
        if ["repeat", "repeat that", "say that again", "again", "read that again"].contains(t) { return .repeatLast }
        if ["stop listening", "hands free off", "go quiet", "stop hands free"].contains(t) { return .handsFreeOff }
        if ["stop reading", "stop talking", "quiet"].contains(t) { return .stopReading }
        if ["skip", "skip this", "skip it", "skip this scene", "skip the scene"].contains(t) { return .skip }
        if inVote {
            if ["vote skip", "yes skip", "skip it", "yes", "i vote skip"].contains(t) { return .vote(true) }
            if ["keep going", "vote keep going", "no", "don't skip", "do not skip", "carry on"].contains(t) { return .vote(false) }
        } else if ["vote skip", "yes skip"].contains(t) {
            return .vote(true)
        } else if ["keep going", "vote keep going", "don't skip"].contains(t) {
            return .vote(false)
        }
        if ["next chapter", "begin the next chapter", "start the next chapter", "begin next chapter", "start next chapter"].contains(t) {
            return .nextChapter
        }
        if ["resolve", "resolve now", "resolve it"].contains(t) { return .resolve }
        for prefix in ["ask the dm", "ask the d m", "ask dm", "question for the dm"] where t.hasPrefix(prefix) {
            let q = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            if !q.isEmpty { return .ask(q) }
        }
        for (letter, sounds) in letters where sounds.contains(plain) && options.contains(letter) { return .option(letter) }
        return .say(raw)
    }
}

/// Listening on one phone: the mic, listening again once when nothing was heard, holding a spoken reply for a
/// moment before it goes (so it can be cancelled or edited), and listening automatically after narration.
/// Joined phones use it; it follows the same Settings as the host's phone.
@MainActor
final class TalkInput: ObservableObject {
    let listener = Listener()
    @Published private(set) var listening = false
    @Published private(set) var pendingSend: String?
    @Published private(set) var pendingSecondsLeft = 0
    @Published private(set) var listenSoon = false

    /// What was heard, once listening ends with words.
    var onHeard: ((String) -> Void)?
    /// A problem to show (and, with hands-free on, to say).
    var onProblem: ((String) -> Void)?
    /// Called as a spoken reply goes, with hands-free on (to say "Sending.").
    var onSending: (() -> Void)?
    /// Called just before the mic opens, to stop the story's voice.
    var beforeListening: (() -> Void)?
    /// Whether automatic listening may start now (nothing on its way, no sheet up...).
    var mayListen: () -> Bool = { true }

    private var pendingAction: (() -> Void)?
    private var pendingDraft = ""
    private var pendingTask: Task<Void, Never>?
    private var autoTask: Task<Void, Never>?
    private var autoStarted = false          // this listen was opened by itself
    private var retried = false              // and has already listened again once after silence
    private var sink: AnyCancellable?

    private var d: UserDefaults { .standard }
    var handsFree: Bool {
        get { d.object(forKey: "handsFree.v2") as? Bool ?? false }
        set { d.set(newValue, forKey: "handsFree.v2"); objectWillChange.send() }
    }
    private var sendMode: HeardSendMode { HeardSendMode(rawValue: d.string(forKey: "sendMode") ?? "") ?? .hold }
    private var holdSeconds: Double { d.object(forKey: "sendHoldSeconds") as? Double ?? 3 }

    init() {
        listener.onFinal = { [weak self] heard in
            guard let self else { return }
            self.listening = false
            self.retried = false
            self.onHeard?(heard)
        }
        listener.onGaveUp = { [weak self] in self?.heardNothing() }
        sink = listener.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    var transcript: String { listener.transcript }

    // MARK: Listening

    func listen() { open(auto: false) }

    private func open(auto: Bool) {
        cancelAutoListen()
        cancelPendingSend()
        autoStarted = auto
        if !auto { retried = false }
        beforeListening?()
        Task {
            guard await Listener.requestPermissions() else {
                onProblem?("Allow the microphone and speech recognition in Settings to speak your moves.")
                return
            }
            AudioSessionSetup.configure()
            listener.silenceTimeout = d.object(forKey: "silenceSeconds") as? Double ?? 2.5
            do { try listener.start(); listening = true }
            catch { onProblem?(error.localizedDescription) }
        }
    }

    /// Ends listening now and sends what was heard.
    func finish() { listener.finish() }

    /// Stops listening and throws away what was heard.
    func stop() {
        cancelAutoListen()
        listener.stop()
        listening = false
    }

    /// Nothing was heard: listen once more (with the tone) when it opened by itself, then wait for a tap.
    private func heardNothing() {
        listening = false
        if autoStarted && !retried && handsFree {
            retried = true
            listenAutomatically(retry: true)
        } else {
            retried = false
        }
    }

    /// Opens the mic after a short pause and a tone, so it's clear when it starts hearing the room.
    func listenAutomatically(retry: Bool = false) {
        cancelAutoListen()
        guard UIApplication.shared.applicationState == .active else { return }   // never by itself in another app
        if !retry { retried = false }
        listenSoon = true
        autoTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, !Task.isCancelled, self.listenSoon else { return }
            self.listenSoon = false
            guard self.pendingSend == nil, !self.listening, self.mayListen() else { return }
            AudioServicesPlaySystemSound(1113)     // the system's "begin recording" tone
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, self.mayListen() else { return }
            self.open(auto: true)
        }
    }

    func cancelAutoListen() {
        autoTask?.cancel()
        autoTask = nil
        listenSoon = false
    }

    // MARK: A reply waiting to go

    /// Does what "After I stop talking" says with a heard reply: send now, hold for a few seconds, or put it in
    /// the text box (`review`). `shown` is what the waiting card shows; `typed` what goes in the text box.
    func deliver(_ shown: String, typed: String, review: (String) -> Void, _ send: @escaping () -> Void) {
        // Hands-free, the player hears that it went.
        let action = { [weak self] in
            if self?.handsFree == true { self?.onSending?() }
            send()
        }
        switch sendMode {
        case .now:
            action()
        case .review:
            review(typed)
        case .hold:
            cancelPendingSend()
            pendingSend = shown
            pendingDraft = typed
            pendingAction = action
            let seconds = max(1, Int(holdSeconds.rounded()))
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

    func cancelPendingSend() { clearPending() }

    /// Takes the waiting reply back to change it; returns its text for the text box.
    func editPendingSend() -> String? {
        guard pendingAction != nil else { return nil }
        let text = pendingDraft
        clearPending()
        return text
    }

    private func clearPending() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingAction = nil
        pendingSend = nil
        pendingDraft = ""
        pendingSecondsLeft = 0
    }
}
