import Foundation

/// Going straight back to a seat from a turn alert, and showing the joins and leaves the host tells every phone.
extension TableGuest {
    // MARK: Seats this phone has had

    private static let seatsKey = "table.seats"            // story id -> [host, token]
    private static let hostTokensKey = "table.hostTokens"  // host's table name -> the latest token there

    /// Remembers this phone's nearby seat at a story, so it can come back without the host letting it in again.
    static func saveSeat(_ story: UUID, host: String, token: String) {
        var seats = UserDefaults.standard.dictionary(forKey: seatsKey) as? [String: [String]] ?? [:]
        guard seats[story.uuidString] != [host, token] else { return }
        seats[story.uuidString] = [host, token]
        UserDefaults.standard.set(seats, forKey: seatsKey)
        var hosts = UserDefaults.standard.dictionary(forKey: hostTokensKey) as? [String: String] ?? [:]
        hosts[host] = token
        UserDefaults.standard.set(hosts, forKey: hostTokensKey)
    }

    static func savedSeat(_ story: UUID) -> (host: String, token: String)? {
        let seats = UserDefaults.standard.dictionary(forKey: seatsKey) as? [String: [String]] ?? [:]
        guard let s = seats[story.uuidString], s.count == 2 else { return nil }
        return (s[0], s[1])
    }

    static func savedToken(forHost host: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: hostTokensKey) as? [String: String])?[host]
    }

    static func forgetSeat(_ story: UUID) {
        var seats = UserDefaults.standard.dictionary(forKey: seatsKey) as? [String: [String]] ?? [:]
        guard let s = seats.removeValue(forKey: story.uuidString) else { return }
        UserDefaults.standard.set(seats, forKey: seatsKey)
        var hosts = UserDefaults.standard.dictionary(forKey: hostTokensKey) as? [String: String] ?? [:]
        if s.count == 2, hosts[s[0]] == s[1] { hosts[s[0]] = nil }
        UserDefaults.standard.set(hosts, forKey: hostTokensKey)
    }

    // MARK: From a turn alert

    /// Goes back to this phone's seat at the table in the link: nearby with its saved token, or through the
    /// relay or folder it used last time. No list to pick from and nothing for the host to accept.
    func rejoinTable(_ link: RejoinLink) {
        // Already at that table (the app was only in the background): it reconnects by itself.
        if status == .connected, state?.storyID == link.table || dropStory == link.table.uuidString { return }
        switch link.mode {
        case .nearby:
            guard let seat = Self.savedSeat(link.table) else {
                browse(as: Self.savedName.isEmpty ? "Player" : Self.savedName)
                notice = "Pick the host's table below to go back in."
                return
            }
            startNearbyRejoin(host: seat.host, token: seat.token)
        case .relay:
            let r = Self.savedRelay
            guard !r.address.isEmpty, !r.code.isEmpty else {
                notice = "Open the host's invite link once more to find their table."
                return
            }
            openRelay(address: r.address, code: r.code, rejoining: link.table.uuidString)
        case .folder:
            guard Self.savedFolder != nil else {
                notice = "Choose the shared folder once more to find the story."
                return
            }
            openFolder(rejoining: link.table.uuidString)
        }
        lastRejoin = link
    }

    // MARK: Joins and leaves

    /// Shows (and, hands-free, says) the newest join or leave this phone hasn't seen yet, for a few seconds.
    /// Notices about this phone's own player, and old ones from before it was looking, are skipped.
    func showNotices(_ s: TableState) {
        let fresh = (s.notices ?? []).filter { !seenNotices.contains($0.id) }
        guard !fresh.isEmpty else { return }
        seenNotices.formUnion(fresh.map(\.id))
        guard let n = fresh.last(where: { $0.player != s.you?.id && abs(Date().timeIntervalSince($0.at)) < 30 }) else { return }
        tableNotice = n.text
        if talk.handsFree, !narrator.isSpeaking, !talk.listening { narrator.sayBrief(n.text) }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if self?.tableNotice == n.text { self?.tableNotice = nil }
        }
    }
}
