import Foundation

/// The Live Activity on a joined phone: whose move it is at the table it's at.
extension TableGuest {
    /// How this phone reaches its table, for the links in alerts and the Live Activity.
    var rejoinMode: RejoinMode { usesDrop ? (dropLive ? .relay : .folder) : .nearby }

    func refreshActivity() {
        TableActivityController.shared.refresh { [weak self] in
            guard let self, self.status == .connected, let s = self.state, let story = s.storyID, let me = s.you else { return nil }
            let seats = s.seats.map { TableActivityRules.Seat(id: $0.id, name: $0.name, here: $0.present, declared: $0.declared) }
            let reaction = s.reaction.map { r in (asked: r.players, answered: Set(r.answers.keys.compactMap(UUID.init(uuidString:)))) }
            let vote = s.skipVote.map { v in (voters: v.voters, voted: Set(v.votes.keys.compactMap(UUID.init(uuidString:))), ends: v.ends) }
            let status = TableActivityRules.status(mine: [me.id], seats: seats, mode: s.mode,
                                                   active: s.seats.first(where: \.active)?.id, spotlight: s.spotlight,
                                                   reaction: reaction, vote: vote, busy: s.busy, planEnds: s.planEnds)
            let link = RejoinLink(table: story, mode: self.rejoinMode).url
            return (status, TableActivityAttributes(tableID: story, table: s.title, link: link.absoluteString))
        }
    }
}
