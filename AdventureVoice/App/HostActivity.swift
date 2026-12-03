import Foundation

/// The Live Activity on the host's phone while friends are at the table: whose move it is.
extension GameSession {
    func refreshTableActivity() {
        TableActivityController.shared.refresh { [weak self] in
            guard let self, self.party.isMultiplayer,
                  self.table.isOpen || self.cloud.isConnected else { return nil }
            let party = self.party
            // The players on this phone: everyone not playing from a phone of their own.
            let mine = Set(party.players.filter { !self.table.hasPhone($0.id) && $0.deviceID == nil }.map(\.id))
            let seats = party.players.map { p in
                TableActivityRules.Seat(id: p.id, name: p.name, here: p.present || p.ownTime,
                                        declared: self.declarations[p.id] != nil || party.ownTimeMoves[p.id.uuidString] != nil)
            }
            let reaction = party.reaction.map { r in (asked: r.players, answered: Set(r.answers.keys.compactMap(UUID.init(uuidString:)))) }
            let vote = party.skipVote.map { v in (voters: v.voters, voted: Set(v.votes.keys.compactMap(UUID.init(uuidString:))), ends: v.ends) }
                ?? party.choice.map { c in (voters: c.voters, voted: Set(c.votes.keys.compactMap(UUID.init(uuidString:))), ends: c.ends) }
            let status = TableActivityRules.status(mine: mine, seats: seats, mode: party.mode, active: party.active?.id,
                                                   spotlight: party.spotlightID, reaction: reaction, vote: vote,
                                                   busy: self.phase == .thinking, planEnds: self.planEnds)
            let link = URL(string: "adventurevoice://open")!
            return (status, TableActivityAttributes(tableID: self.story.id, table: self.story.title, link: link.absoluteString))
        }
    }
}
