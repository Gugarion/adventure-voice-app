import Foundation

// Where the story asks whether this phone paints its own pictures (Settings > On this phone).
extension GameSession {
    /// Pictures are set to paint on this iPhone, and the phone doesn't make them itself right now. Automatic
    /// pictures are simply not painted and the story goes on; a tap that asks for one says why
    /// (`Windows.explainHeld`), and another painter chosen in Settings works as before.
    var phoneHoldsPictures: Bool { settings.backendKind == .phone && !ThisPhone.mayRun(.pictures) }
}
