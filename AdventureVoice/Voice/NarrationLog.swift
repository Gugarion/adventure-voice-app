import Foundation

/// How long each line of the last few turns took to voice, for Settings > Voices > Advanced > Test voice engines.
/// Kept in memory only, never saved or sent anywhere.
@MainActor
final class NarrationLog: ObservableObject {
    static let shared = NarrationLog()

    struct Entry: Identifiable {
        let id = UUID()
        var when = Date()
        var voice: String          // engine and voice, like "Kokoro bm_george"
        var characters: Int
        var synthSeconds: Double   // waiting for and making the audio
        var audioSeconds: Double   // how long it plays (0: skipped, or read by an Apple voice)
        var retries: Int
        var outcome: String        // "ok", "redone", "skipped", "odd audio, skipped"
    }

    @Published private(set) var entries: [Entry] = []
    /// Seconds from the start of the last turn until its narration began playing.
    @Published var lastWait: Double?

    func add(_ e: Entry) {
        entries.append(e)
        if entries.count > 80 { entries.removeFirst(entries.count - 80) }
    }

    func clear() { entries.removeAll(); lastWait = nil }
}
