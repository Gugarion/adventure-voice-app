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
    /// `final`: the recogniser's last word on what it heard, which may tidy up the guess before it.
    mutating func hear(_ text: String, afterPause: Bool = false, final: Bool = false) {
        guard !Self.plain(text).isEmpty else { return }       // an empty guess never wipes what was heard
        if Self.startsOver(text, after: latest, paused: paused || afterPause, final: final) { keep() }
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

    /// Whether a guess is new speech instead of a better guess at the same words: a better guess still holds
    /// most of what the old one said, in the same order. When in doubt a word is said twice, never lost.
    static func startsOver(_ text: String, after old: String, paused: Bool, final: Bool = false) -> Bool {
        let o = plain(old).split(separator: " "), t = plain(text).split(separator: " ")
        guard !o.isEmpty, !t.isEmpty else { return false }
        // The last word on a short reply often comes after a pause and spells it differently ("see" and "C").
        // Two different short words ("Wait", then "Run") are both kept.
        if final, paused, o.count <= 3, t.count == o.count {
            // When the words before it are the same, only the last one tells ("go north", "go south").
            let same = o.dropLast().elementsEqual(t.dropLast())
            let a = same ? o.suffix(1).map { $0 } : o, b = same ? t.suffix(1).map { $0 } : t
            return cover(of: a, by: b) < 0.7 && !VoiceCommand.sameLetter(a.joined(), b.joined())
        }
        if paused {
            // A few words share too many letters with anything longer ("I run", "I turn around"): only the same
            // words with more after them, or about the same length, are a better guess.
            if o.count <= 3 {
                return !(t.starts(with: o) || (t.joined().count <= o.joined().count + 1 && cover(of: o, by: t) >= 0.7))
            }
            return cover(of: o, by: t) < 0.7
        }
        if final { return o.count > 1 && cover(of: o, by: t) < 0.3 }
        return o.count >= 3 && cover(of: o, by: t) < 0.4
    }

    /// How much of the old guess the start of the new one still holds, 0 to 1. A few words are compared letter by
    /// letter ("option be" and "option B" are the same), more of them word by word.
    private static func cover(of old: [Substring], by new: [Substring]) -> Double {
        if old.count <= 3 { return shared(Array(old.joined()), Array(new.joined())) }
        return shared(Array(old.prefix(60)), new)
    }

    /// The longest run of `a`'s items found in the same order near the start of `b`, as a part of `a`.
    private static func shared<T: Equatable>(_ a: [T], _ b: [T]) -> Double {
        let b = Array(b.prefix(a.count + 3))
        var row = [Int](repeating: 0, count: b.count + 1)
        for x in a {
            var corner = 0
            for j in b.indices {
                let above = row[j + 1]
                row[j + 1] = x == b[j] ? corner + 1 : max(above, row[j])
                corner = above
            }
        }
        return Double(row[b.count]) / Double(a.count)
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
        // Never below -65: a silent moment as the mic opens would make an ordinary room sound like a voice.
        floor = max(-65, level < floor ? level : min(floor + 0.1, level, -25))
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
