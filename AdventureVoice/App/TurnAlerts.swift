import Foundation

/// Sends turn alerts through ntfy (a free push service with its own app), so a player whose Adventure Together
/// is closed hears that the table needs them. The host's phone sends; each player sets up their own private
/// topic in Settings > Playing with friends. No account, no keys.
@MainActor
final class TurnAlerts {
    static let shared = TurnAlerts()

    // MARK: Settings (this phone)

    static let enabledKey = "ntfy.enabled", topicKey = "ntfy.topic", serverKey = "ntfy.server", tableKey = "ntfy.tableName"

    /// This phone wants alerts when it's at a table and the app isn't open.
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// This phone's private topic, made the first time it's needed. Never shown to other players.
    static var topic: String {
        if let t = UserDefaults.standard.string(forKey: topicKey), TurnAlertRules.isValidTopic(t) { return t }
        let t = TurnAlertRules.newTopic()
        UserDefaults.standard.set(t, forKey: topicKey)
        return t
    }

    static var server: String {
        let s = UserDefaults.standard.string(forKey: serverKey) ?? ""
        return s.trimmingCharacters(in: .whitespaces).isEmpty ? TurnAlertRules.defaultServer : s
    }

    /// The host's name for their table, used in the alerts they send.
    static var tableName: String { TurnAlertRules.tableName(UserDefaults.standard.string(forKey: tableKey) ?? "") }

    /// Opens the ntfy app subscribed to this phone's topic.
    static var subscribeURL: URL? {
        guard let host = URL(string: server)?.host else { return nil }
        return URL(string: "ntfy://\(host)/\(topic)")
    }

    // MARK: Sending (host)

    private var lastSent: [UUID: Date] = [:]
    private var waitingSince: [UUID: Date] = [:]
    private var reminders: [UUID: Task<Void, Never>] = [:]

    /// Alerts one player, at most once every two minutes, and reminds them once after half an hour if they
    /// haven't come back. `topic` gives their topic at that moment (nil once they're back in the app).
    func notify(_ id: UUID, _ reason: TurnAlertReason, link: URL? = nil, topic: @escaping @MainActor () -> String?) {
        let now = Date()
        guard let t = topic(), TurnAlertRules.canSend(reason, lastSent: lastSent[id], now: now) else { return }
        lastSent[id] = now
        waitingSince[id] = now
        Task { _ = await Self.post(topic: t, reason: reason, link: link) }
        reminders[id]?.cancel()
        reminders[id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(TurnAlertRules.reminderAfter * 1_000_000_000))
            guard !Task.isCancelled, let self,
                  TurnAlertRules.reminderDue(alertedAt: now, waitingSince: self.waitingSince[id], now: Date()),
                  let t = topic() else { return }
            self.waitingSince[id] = nil
            _ = await Self.post(topic: t, reason: .reminder, link: link)
        }
    }

    /// The player did something or opened the app again: no reminder.
    func cameBack(_ id: UUID) {
        waitingSince[id] = nil
        reminders.removeValue(forKey: id)?.cancel()
    }

    /// Posts one alert. Returns whether the server took it.
    static func post(topic: String, reason: TurnAlertReason, link: URL? = nil) async -> Bool {
        guard let url = TurnAlertRules.url(server: server, topic: topic) else { return false }
        let m = TurnAlertRules.message(reason, table: tableName)
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.httpBody = Data(m.body.utf8)
        r.setValue(m.title, forHTTPHeaderField: "Title")
        // Tapping it takes the player straight back to their seat (or just opens the app, for a test).
        r.setValue((link ?? URL(string: "adventurevoice://open")!).absoluteString, forHTTPHeaderField: "Click")
        guard let (_, response) = try? await URLSession.shared.data(for: r) else { return false }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0) / 100 == 2
    }
}

extension GameSession {
    /// Alerts the players (all, or those given) whose app is closed or in the background and who asked for alerts.
    func alertAway(_ ids: [UUID]? = nil, _ reason: TurnAlertReason) {
        guard party.isMultiplayer else { return }
        for p in party.players where p.id != party.hostID && p.alertTopic != nil && (ids?.contains(p.id) ?? true) {
            let id = p.id
            let link = RejoinLink(table: story.id, mode: RejoinMode.of(ownTime: p.ownTime, deviceID: p.deviceID)).url
            TurnAlerts.shared.notify(id, reason, link: link) { [weak self] in self?.party.player(id)?.alertTopic }
        }
    }

    /// After a DM turn: everyone who can act now. In a reaction beat, only those asked; in spotlight, only
    /// the player in it.
    func alertAfterTurn() {
        guard party.isMultiplayer else { return }
        let ids = party.players.filter { p in
            if let r = party.reaction { return r.players.contains(p.id) }
            if party.mode == .spotlight, let s = party.spotlightID { return p.id == s }
            return true
        }.map(\.id)
        alertAway(ids, .turn)
    }
}
