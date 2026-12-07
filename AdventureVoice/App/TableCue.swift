import AudioToolbox
import Foundation

/// The chime and tap when the table starts waiting on this phone's players (WaitingCue). Once per new thing,
/// never repeated. The chime can be switched off in Settings; it isn't played over the story being read aloud
/// (the voice is already the cue), nor on a phone kept silent for a shared screen (SharedScreen), but the tap always comes.
enum TableCue {
    static let chimeKey = "cue.chime"
    static var chimes: Bool { UserDefaults.standard.object(forKey: chimeKey) as? Bool ?? true }     // Settings > Playing with friends

    /// The system's "Chime" text tone: soft, short and familiar.
    private static let chimeSound: SystemSoundID = 1008

    @MainActor static func play(reading: Bool, quiet: Bool) {
        Haptics.needsYou()
        if chimes && !reading && !quiet { AudioServicesPlaySystemSound(chimeSound) }
    }
}

extension GameSession {
    /// What the table waits on from the players on the host's phone (only at a table with other players).
    var waitingHere: Set<WaitingCue.Reason> {
        guard party.isMultiplayer else { return [] }
        let mine = Set(party.players.filter { playsHere($0.id) }.map(\.id))
        let undeclared = Set(party.players.filter {
            $0.present && declarations[$0.id] == nil && party.ownTimeMoves[$0.id.uuidString] == nil
        }.map(\.id))
        let table = WaitingCue.Table(mine: mine, active: party.activeID, turnOpen: !turnRunning && phase != .thinking,
                                     choice: party.choice, skipVote: party.skipVote, reaction: party.reaction,
                                     undoWaitingOn: [], call: pendingCall?.player.id,
                                     collectsMoves: party.mode.collectsMoves, undeclared: undeclared)
        return WaitingCue.reasons(table)
    }
}

extension TableState {
    /// What the table waits on from the player on this joined phone.
    func waiting(on me: UUID?) -> Set<WaitingCue.Reason> {
        guard let me else { return [] }
        let undeclared = Set(seats.filter { $0.present && !$0.declared }.map(\.id))
        let table = WaitingCue.Table(mine: [me], active: seats.first(where: \.active)?.id, turnOpen: !busy,
                                     choice: choice, skipVote: skipVote, reaction: reaction,
                                     undoWaitingOn: undo?.waitingOn ?? [], call: call?.player,
                                     collectsMoves: mode.collectsMoves, undeclared: undeclared)
        return WaitingCue.reasons(table)
    }
}
