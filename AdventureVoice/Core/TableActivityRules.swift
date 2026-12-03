import Foundation

/// Works out the status from the table, the same way on the host's phone and on joined phones.
enum TableActivityRules {
    struct Seat: Equatable {
        var id: UUID
        var name: String
        var here: Bool
        var declared: Bool
    }

    /// - Parameters:
    ///   - mine: the players on this phone (the host's phone may have several).
    ///   - active: in narrative mode, the player the DM is waiting on.
    ///   - reaction: players asked to react right now, and who already answered.
    ///   - vote: an open skip vote or Party choice: who may vote, who did, when it ends (nil: no time limit).
    static func status(mine: Set<UUID>, seats: [Seat], mode: Party.Mode, active: UUID?, spotlight: UUID?,
                       reaction: (asked: [UUID], answered: Set<UUID>)?, vote: (voters: [UUID], voted: Set<UUID>, ends: Date?)?,
                       busy: Bool, planEnds: Date?) -> TableActivityStatus {
        if busy { return TableActivityStatus(phase: .dmTelling) }
        if let v = vote, v.voters.contains(where: { mine.contains($0) && !v.voted.contains($0) }) {
            return TableActivityStatus(phase: .vote, ends: v.ends)
        }
        let here = seats.filter(\.here)
        let others = here.filter { !mine.contains($0.id) }
        func name(_ id: UUID?) -> [String] { seats.first { $0.id == id }.map { [$0.name] } ?? [] }

        if let r = reaction {
            let open = r.asked.filter { !r.answered.contains($0) }
            if open.contains(where: mine.contains) { return TableActivityStatus(phase: .yourTurn, othersWaiting: others.count) }
            return TableActivityStatus(phase: .waiting, waitingOn: open.flatMap { name($0) })
        }
        if let v = vote, !mode.collectsMoves {
            // This phone has voted: the table waits on whoever hasn't.
            let open = v.voters.filter { voter in !v.voted.contains(voter) && here.contains(where: { s in s.id == voter }) }
            return TableActivityStatus(phase: .waiting, waitingOn: open.flatMap { name($0) }, ends: v.ends)
        }
        if mode.collectsMoves {
            let ends = mode.isOneShot ? planEnds : nil
            if here.contains(where: { mine.contains($0.id) && !$0.declared }) {
                return TableActivityStatus(phase: .yourTurn, othersWaiting: others.filter(\.declared).count, ends: ends)
            }
            return TableActivityStatus(phase: .waiting, waitingOn: others.filter { !$0.declared }.map(\.name), ends: ends)
        }
        let up = mode == .spotlight ? (spotlight ?? active) : active
        if let up, mine.contains(up) { return TableActivityStatus(phase: .yourTurn, othersWaiting: others.count) }
        return TableActivityStatus(phase: .waiting, waitingOn: name(up))
    }
}
