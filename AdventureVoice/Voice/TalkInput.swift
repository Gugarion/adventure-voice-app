import AudioToolbox
import Combine
import Foundation
import UIKit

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
    /// Words that were waiting or being heard when the mic was opened again: they go in the text box.
    var onKeep: ((String) -> Void)?
    /// Called just before the mic opens, to stop the story's voice.
    var beforeListening: (() -> Void)?
    /// Whether automatic listening may start now (nothing on its way, no sheet up...).
    var mayListen: () -> Bool = { true }
    /// Party mode: a shared screen plays the sound, so the mic opens without its tone (SharedScreen).
    var quietTone = false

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
        set {
            d.set(newValue, forKey: "handsFree.v2")
            objectWillChange.send()
            NotificationCenter.default.post(name: .handsFreeChanged, object: nil)     // Settings shows the same switch
        }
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
        let kept = takeWords()
        if !kept.isEmpty { onKeep?(kept) }
        autoStarted = auto
        if !auto { retried = false }
        beforeListening?()
        Task {
            guard await Listener.requestPermissions() else {
                onProblem?("Allow the microphone and speech recognition in Settings to speak your moves.")
                return
            }
            listener.silenceTimeout = d.object(forKey: "silenceSeconds") as? Double ?? 2.5
            do { try listener.start(); listening = true; Haptics.micOpens() }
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
            if !self.quietTone { AudioServicesPlaySystemSound(1113) }     // the system's "begin recording" tone; none in party mode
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

    /// Takes the reply waiting to go and whatever is being heard, for the text box, and closes the mic.
    func takeWords() -> String {
        var words = pendingAction == nil ? "" : pendingDraft
        clearPending()
        if listening {
            words = TypedText.adding(transcript, to: words)
            stop()
        }
        return words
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
