import Foundation

// The session's part in the anonymous stats (Engine/Telemetry.swift): how DM turns went, and the host's table
// options once a week. Nothing here waits or fails a turn, and nothing is counted until the player said yes.
extension GameSession {
    /// A DM turn ended: how long until its first words and the whole reply took, its length and how it ended.
    func recordTurn(started: Date, firstWords: Date?, outcome: StatsOutcome) {
        let s = settings.statsSettings
        let end = Date()
        records.telemetry.record(.dmTurn(model: s.dmModel, effort: s.effort,
                                         firstWordsSeconds: (firstWords ?? end).timeIntervalSince(started),
                                         totalSeconds: end.timeIntervalSince(started), characters: liveText.count,
                                         retries: autoRetried ? 1 : 0, outcome: outcome))
    }

    /// The host's table options (counted at most once a week however often this is called): when a story opens and
    /// after its settings change. Only the host's phone runs a GameSession, so joined phones never send these.
    func recordTableSettings() {
        var s = settings.statsSettings
        s.players = max(party.players.count, 1)
        let others = party.players.filter { $0.id != party.hostID }
        s.playStyle = !others.isEmpty && others.allSatisfy(\.ownTime) ? .ownTime : others.contains(where: \.ownTime) ? .mixed : .live
        s.voteLimitHours = party.voteLimit.map { Double($0) / 60 }
        s.hosting = records.usage.hosting
        records.telemetry.recordSettings(s)
    }
}
