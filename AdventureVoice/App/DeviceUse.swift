import Foundation

// Where the story asks whether this phone paints its own pictures (Settings > On this phone).
extension GameSession {
    /// Pictures are set to paint on this iPhone, and the phone doesn't make them itself right now. Nothing else
    /// changes: no message, the story goes on, and another painter chosen in Settings works as before.
    var phoneHoldsPictures: Bool { settings.backendKind == .phone && !ThisPhone.mayRun(.pictures) }
}
