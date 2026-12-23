import Foundation

/// The words heard since the mic opened. The recogniser reports its best guess again and again, and after a
/// pause it can start over with only the newest words, so everything before that is kept here.
struct HeardWords: Equatable {
    private var kept = ""
    private var latest = ""
    private var paused = false

    /// Everything heard so far.
    var text: String { Self.join(kept, latest) }

    /// A new guess. `afterPause`: some quiet came before it, so a shorter or different text is new speech.
    mutating func hear(_ text: String, afterPause: Bool = false) {
        guard !Self.plain(text).isEmpty else { return }       // an empty guess never wipes what was heard
        if Self.startsOver(text, after: latest, paused: paused || afterPause) { keep() }
        latest = text
        paused = false
    }

    /// The recogniser marked the end of a stretch of speech; the next guess may start over.
    mutating func pause() { paused = true }

    /// The recogniser ended. What it heard stays, and the next one adds to it.
    mutating func keep() {
        kept = text
        latest = ""
        paused = false
    }

    /// Whether a guess is new speech instead of a better guess at the same words.
    static func startsOver(_ text: String, after old: String, paused: Bool) -> Bool {
        let o = plain(old), t = plain(text)
        guard !o.isEmpty, !t.isEmpty else { return false }
        let words = o.split(separator: " ")
        let sameOpening = t.hasPrefix(words.prefix(2).joined(separator: " "))
        if paused { return !sameOpening || t.count < o.count }
        return !sameOpening && (t.count < o.count || words.count >= 3)
    }

    private static func plain(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { !CharacterSet.punctuationCharacters.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func join(_ a: String, _ b: String) -> String {
        [a, b].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// When a spoken reply is over. The recogniser's words can arrive seconds late, so the sound at the mic counts
/// too: while someone is still talking, the reply stays open. Times are in seconds, from any one clock.
struct TalkPause: Equatable {
    /// How long new words may be missing while the mic still hears sound (a fan or a TV must not hold it open).
    static let soundOnly: TimeInterval = 6

    private(set) var lastWords: TimeInterval?
    private(set) var lastSound: TimeInterval
    private let opened: TimeInterval
    private var floor: Double = -50

    init(now: TimeInterval) {
        opened = now
        lastSound = now
    }

    mutating func heardWords(at now: TimeInterval) { lastWords = now }

    /// The mic's loudness in decibels (0 is the loudest). The room's own noise is learned as it goes.
    mutating func heardSound(_ level: Double, at now: TimeInterval) {
        guard level.isFinite else { return }
        floor = level < floor ? level : min(floor + 0.1, level, -25)
        if level > floor + 12 && level > -50 { lastSound = now }
    }

    /// How loud it is over the room, 0 to 1, for the picture on the screen.
    func loudness(_ level: Double) -> Double {
        guard level.isFinite else { return 0 }
        return min(1, max(0, (level - floor - 6) / 30))
    }

    /// Seconds of quiet so far, once something was said.
    func quiet(at now: TimeInterval) -> TimeInterval {
        guard let lastWords else { return 0 }
        return max(0, now - max(lastWords, min(lastSound, lastWords + Self.soundOnly)))
    }

    /// Whether the reply is over: quiet for `silence` after some words, or no words at all for `nothing`.
    func isOver(at now: TimeInterval, silence: TimeInterval, nothing: TimeInterval) -> Bool {
        lastWords == nil ? now - opened >= nothing : quiet(at: now) >= silence
    }
}

/// What the screen says while the mic is open, so it's always clear whether it still hears the player.
enum ListenState: Equatable {
    case waiting, hearing, pausing, finishing

    var label: String {
        switch self {
        case .waiting: "Listening. Say something."
        case .hearing: "Listening"
        case .pausing: "Still listening. Stay quiet to finish."
        case .finishing: "Getting your last words"
        }
    }

    static func of(heardAnything: Bool, quiet: TimeInterval, silence: TimeInterval) -> ListenState {
        guard heardAnything else { return .waiting }
        return quiet > max(0.8, silence / 2) ? .pausing : .hearing
    }
}
