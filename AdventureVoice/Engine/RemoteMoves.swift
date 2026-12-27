import Foundation

/// One thing a player's phone sent over iCloud, as it is in its file there (Multiplayer/CloudHost.swift).
struct SharedMove: Codable {
    var phone: String
    var name: String
    var message: TableMessage
    var ownTime: Bool? = nil            // the player chose to play on their own time
    var version: Int? = nil             // the phone's TableWire.version when this was written (nil: from before phones told it)
}

extension GameSession {
    /// A move a player made on their own phone over iCloud. Returns false when it has to wait (the DM is
    /// busy), so it's kept and tried again.
    func applyRemoteMove(_ m: SharedMove, live: Bool, floor: Int = TableWire.oldestThatPlays) -> Bool {
        if closed || outdated { return false }
        if party.removedPhones.contains(m.phone) { return true }      // the host took this phone off the table
        let mine = party.players.first { $0.deviceID == m.phone }
        if !TableWire.canPlay(m.version, floor: floor) {
            // Not used: it may be from before either phone was updated. Leaving is as true as ever.
            guard case .leave = m.message else {
                if let mine, let words = m.message.words {
                    giveBack(words, to: mine.id, "This phone needed the newest Adventure Together, so the story doesn't have this. Send it again if it still fits:")
                } else if let mine, case .characterPhoto = m.message {
                    let beat = PrivateBeat(text: "This phone needed the newest Adventure Together, so your photo didn't arrive. Please send it again.")
                    keepParty { $0.update(mine.id) { $0.inbox.append(beat) } }
                }
                phoneTooOld(mine?.id, name: m.name, live: live)
                return true
            }
        }
        switch m.message {
        case .claim(let id):
            let elsewhere = party.player(id).map { $0.deviceID != nil && $0.deviceID != m.phone } ?? false
            guard TableMoveRules.canClaim(id, party: party, heldByAnotherPhone: elsewhere), let p = party.player(id) else { return true }
            for other in party.players where other.deviceID == m.phone && other.id != id {
                keepParty { party in party.update(other.id) { pl in pl.deviceID = nil; pl.ownTime = false } }
            }
            keepParty { party in
                party.update(id) { pl in pl.deviceID = m.phone; pl.ownTime = !live }
                if !live { party.update(id) { pl in pl.present = false } }
                party.notes.append(live ? "\(p.name) is now playing live from their own phone."
                                        : "\(p.name) now plays on their own time from their phone. Their moves arrive between turns.")
            }
            if live { setPresent(id, true) } else { stopAwaiting(id) }
            presenceArrived(id)
        case .newPlayer(let name):
            let n = name.trimmingCharacters(in: .whitespaces)
            guard mine == nil, !n.isEmpty, TableMoveRules.nameTaken(n, in: party) == nil else { return true }
            let newcomer = PartyPlayer(name: n, present: live, ownTime: !live, deviceID: m.phone)
            addPlayer(newcomer)
            presenceArrived(newcomer.id)
        case .leave:
            guard let p = mine else { return true }
            if live { setPresent(p.id, false) }
            presenceDeparted(p.id, .left)
            keepParty { party in party.update(p.id) { pl in pl.deviceID = nil; pl.ownTime = false } }
        default:
            // Everything a player does at the table follows the same rules as nearby.
            // Pictures and voices go through the table's own files in iCloud instead of requests.
            guard let move = TableMove(m.message) else { break }
            return perform(TableMoveRules.action(for: move, player: mine?.id, live: live, party: party))
        }
        return true
    }
}
