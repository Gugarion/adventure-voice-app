import Foundation

/// When the mic may be opened. Tapping Stop while the story is read stops the voice and opens the mic at once,
/// and right then the mic can report no format at all; putting a tap on that ended the app on every phone.
/// Plain rules, so they're under test.
enum MicRules {
    /// Whether the mic's reported format can carry sound: some samples a second, on at least one channel.
    static func isUsable(sampleRate: Double, channels: UInt32) -> Bool {
        sampleRate.isFinite && sampleRate > 0 && channels > 0
    }

    /// What the player sees when it couldn't be opened yet.
    static let notReady = "The microphone isn't ready yet. Tap the mic again."
}
