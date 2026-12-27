import Foundation

/// Joins and leaves at the table, told on every phone: "Sam rejoined", "Sam stepped away (autopilot)",
/// "Sam left the table". The rules (and the 30-second wait that keeps a shaky connection quiet) are in
/// Core/RejoinRules.swift.
@MainActor
final class TablePresence {
    var rules: PresenceNotices?
    var notices: [TableNotice] = []
    var ticking: Task<Void, Never>?
    var toldTooOld: Set<String> = []        // phones the host has heard are too old, by player or by name
}

extension GameSession {
    /// Who is on a phone at the table now, worked out the first time anything happens.
    private func presenceRules() -> PresenceNotices {
        if let r = presence.rules { return r }
        let here = party.players.filter { p in table.hasPhone(p.id) || (p.deviceID != nil && p.present && !p.ownTime) }.map(\.id)
        let known = party.players.filter { $0.deviceID != nil }.map(\.id) + Array(table.savedTokens(story.id).values)
        return PresenceNotices(here: Set(here), known: Set(known))
    }

    /// A player's phone came to the table (joined, or back).
    func presenceArrived(_ id: UUID) {
        guard id != party.hostID else { return }
        var r = presenceRules()
        let change = r.arrived(id)
        presence.rules = r
        if let change { announce(id, change) }
    }

    /// A player's phone went: away (autopilot), left, or removed by the host.
    func presenceDeparted(_ id: UUID, _ change: PresenceChange) {
        guard id != party.hostID else { return }
        var r = presenceRules()
        let now = r.departed(id, change, now: Date())
        presence.rules = r
        if let now { announce(id, now) }
        guard !r.pending.isEmpty, presence.ticking == nil else { return }
        presence.ticking = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, var rules = self.presence.rules else { return }
                let due = rules.due(now: Date())
                self.presence.rules = rules
                for d in due { self.announce(d.id, d.change) }
                if rules.pending.isEmpty { self.presence.ticking = nil; return }
            }
        }
    }

    /// The host closed the nearby table: nobody needs telling that everyone "stepped away".
    func presenceTableClosed() {
        presence.ticking?.cancel()
        presence.ticking = nil
        presence.rules = nil
    }

    /// The notices other phones still show.
    var tableNotices: [TableNotice]? {
        let r = PresenceNotices.recent(presence.notices, now: Date())
        return r.isEmpty ? nil : r
    }

    private func announce(_ id: UUID, _ change: PresenceChange) {
        guard party.isMultiplayer, let p = party.player(id) else { return }
        let text = change.text(p.name)
        presence.notices = PresenceNotices.recent(presence.notices + [TableNotice(player: id, text: text)], now: Date())
        notice = text                       // shown on the host's screen, which also sends it to the other phones
        if handsFreeActive, !narrator.isSpeaking, !listener.isListening { narrator.sayBrief(text) }
    }

    /// A phone too old for this table asked to join, or sent something: it isn't let in, nobody waits for its player,
    /// and the host hears it once. `live`: not on their own time, when nobody was waiting for them here.
    func phoneTooOld(_ id: UUID?, name: String, live: Bool) {
        let p = party.player(id)
        if live, let p, !table.hasPhone(p.id) {
            if p.present { setPresent(p.id, false) } else { stopAwaiting(p.id) }
        }
        guard presence.toldTooOld.insert(p?.id.uuidString ?? name).inserted else { return }
        notice = TableWire.oldPhoneLine(player: p?.name, phone: name, live: live)
    }

    // MARK: Removing a phone

    /// Whether a player plays from a phone of their own, so the host can take it off the table.
    func playsOnOwnPhone(_ p: PartyPlayer) -> Bool {
        p.id != party.hostID && (table.hasPhone(p.id) || p.deviceID != nil || table.savedTokens(story.id).values.contains(p.id))
    }

    /// Host only: takes a player's phone off the table. It isn't let back in by itself any more, nearby or over
    /// iCloud. Their character stays with the group on autopilot.
    func removeFromTable(_ id: UUID) {
        guard id != party.hostID, let p = party.player(id) else { return }
        table.remove(id)
        var r = presenceRules()
        let told = r.departed(id, .removed, now: Date())
        presence.rules = r
        if let told { announce(id, told) } else { notice = PresenceChange.removed.text(p.name) }
        keepParty { party in
            if let d = p.deviceID, !party.removedPhones.contains(d) { party.removedPhones.append(d) }
            party.update(id) { pl in pl.deviceID = nil; pl.ownTime = false }
        }
        setPresent(id, false)
    }

    /// Lets phones the host removed join over iCloud again.
    func allowRemovedPhonesBack() {
        updateParty { $0.removedPhones = [] }
    }
}
