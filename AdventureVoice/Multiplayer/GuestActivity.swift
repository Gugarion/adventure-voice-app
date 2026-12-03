import Foundation

/// The Live Activity on a joined phone: whose move it is at the table it's at.
extension TableGuest {
    /// How this phone reaches its table, for the links in notices and the Live Activity.
    var rejoinMode: RejoinMode { usesCloud ? .cloud : .nearby }

    func refreshActivity() {
        TableActivityController.shared.refresh { [weak self] in
            guard let self, self.status == .connected, let s = self.state, let story = s.storyID, let me = s.you else { return nil }
            let status = s.activityStatus(mine: me.id)
            let link = RejoinLink(table: story, mode: self.rejoinMode).url
            return (status, TableActivityAttributes(tableID: story, table: s.title, link: link.absoluteString))
        }
    }
}

extension TableState {
    /// Whose move it is, for the player in seat `mine`.
    func activityStatus(mine: UUID) -> TableActivityStatus {
        let seats = self.seats.map { TableActivityRules.Seat(id: $0.id, name: $0.name, here: $0.present, declared: $0.declared) }
        let reaction = self.reaction.map { r in (asked: r.players, answered: Set(r.answers.keys.compactMap(UUID.init(uuidString:)))) }
        let vote = skipVote.map { v in (voters: v.voters, voted: Set(v.votes.keys.compactMap(UUID.init(uuidString:))), ends: v.ends) }
            ?? choice.map { c in (voters: c.voters, voted: Set(c.votes.keys.compactMap(UUID.init(uuidString:))), ends: c.ends) }
        return TableActivityRules.status(mine: [mine], seats: seats, mode: mode, active: self.seats.first(where: \.active)?.id,
                                         spotlight: spotlight, reaction: reaction, vote: vote, busy: busy, planEnds: planEnds)
    }
}
