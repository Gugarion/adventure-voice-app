import Foundation

/// How a player's phone reaches the table: nearby (same room), the relay on the host's computer, a
/// shared folder (on their own time), or a table shared over iCloud.
enum RejoinMode: String, Codable, CaseIterable {
    case nearby, relay, folder, cloud

    /// The way a seated player plays, from their seat: own time is the folder, another phone live is the
    /// relay, and anyone else is nearby.
    static func of(ownTime: Bool, deviceID: String?) -> RejoinMode {
        if ownTime { return .folder }
        return deviceID == nil ? .nearby : .relay
    }
}

/// The link in a turn alert: adventurevoice://rejoin?table=<story id>&mode=<nearby|relay|folder|cloud>.
/// Opening it takes the phone straight back to its seat at that table, with no list to pick from.
struct RejoinLink: Equatable, Hashable {
    var table: UUID
    var mode: RejoinMode

    var url: URL {
        var c = URLComponents()
        c.scheme = "adventurevoice"
        c.host = "rejoin"
        c.queryItems = [URLQueryItem(name: "table", value: table.uuidString), URLQueryItem(name: "mode", value: mode.rawValue)]
        return c.url ?? URL(string: "adventurevoice://open")!
    }

    init(table: UUID, mode: RejoinMode) {
        self.table = table
        self.mode = mode
    }

    init?(_ url: URL) {
        guard url.scheme == "adventurevoice", url.host == "rejoin" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let t = items.first(where: { $0.name == "table" })?.value.flatMap(UUID.init(uuidString:)),
              let m = items.first(where: { $0.name == "mode" })?.value.flatMap(RejoinMode.init(rawValue:)) else { return nil }
        table = t
        mode = m
    }
}

enum RejoinRules {
    static let hostClosed = "The host's table isn't open right now."
    static let removed = "The host removed you from this table. Ask them if you'd like to come back."
    /// Seconds a phone keeps looking for the host's table nearby before saying it isn't open.
    static let nearbyWait: TimeInterval = 45
    /// The host's phone writes the relay's table every few seconds while the story is open.
    static let relayQuietAfter: TimeInterval = 60

    /// Whether the host's phone has stopped updating a live table (their app is closed or the story isn't open).
    static func hostAway(updated: Date, now: Date) -> Bool {
        now.timeIntervalSince(updated) > relayQuietAfter
    }
}

/// A join or leave at the table, as every phone hears about it.
enum PresenceChange: String, Codable {
    case joined, rejoined, away, left, removed

    func text(_ name: String) -> String {
        switch self {
        case .joined: return "\(name) joined the table"
        case .rejoined: return "\(name) rejoined"
        case .away: return "\(name) stepped away (autopilot)"
        case .left: return "\(name) left the table"
        case .removed: return "\(name) was removed from the table"
        }
    }
}

/// One notice shown on every phone for a little while.
struct TableNotice: Codable, Hashable, Identifiable {
    var id = UUID()
    var player: UUID?
    var text: String
    var at = Date()
}

/// Decides which joins and leaves to announce. Arrivals are told at once. Departures wait 30 seconds and
/// are dropped if the player is back by then, so a shaky connection doesn't fill the table with notices.
struct PresenceNotices {
    static let settle: TimeInterval = 30
    /// Notices other phones are still sent, and for how long.
    static let keep = 5
    static let showFor: TimeInterval = 120

    private(set) var here: Set<UUID>
    private(set) var known: Set<UUID>
    private(set) var pending: [UUID: (change: PresenceChange, at: Date)] = [:]

    /// `here`: players on a phone at the table now. `known`: players who have had a phone seat before.
    init(here: Set<UUID> = [], known: Set<UUID> = []) {
        self.here = here
        self.known = known.union(here)
    }

    /// A player's phone came to the table. Returns what to announce, or nil (already here, or back before
    /// their leaving was told).
    mutating func arrived(_ id: UUID) -> PresenceChange? {
        if pending.removeValue(forKey: id) != nil { here.insert(id); return nil }
        guard !here.contains(id) else { return nil }
        here.insert(id)
        let change: PresenceChange = known.contains(id) ? .rejoined : .joined
        known.insert(id)
        return change
    }

    /// A player's phone went. Removal is told at once; anything else waits to settle (see `due`).
    mutating func departed(_ id: UUID, _ change: PresenceChange, now: Date) -> PresenceChange? {
        if change == .removed {
            let wasHere = here.remove(id) != nil
            let wasLeaving = pending.removeValue(forKey: id) != nil
            return wasHere || wasLeaving ? .removed : nil
        }
        if let p = pending[id] {
            if change == .left { pending[id] = (.left, p.at) }    // "left" says more than "stepped away"
            return nil
        }
        guard here.remove(id) != nil else { return nil }
        pending[id] = (change, now)
        return nil
    }

    /// Departures that have settled, to announce now (oldest first).
    mutating func due(now: Date) -> [(id: UUID, change: PresenceChange)] {
        let ready = pending.filter { now.timeIntervalSince($0.value.at) >= Self.settle }
            .sorted { $0.value.at < $1.value.at }
        for r in ready { pending[r.key] = nil }
        return ready.map { ($0.key, $0.value.change) }
    }

    /// The notices still worth sending to other phones: the newest few, from the last two minutes.
    static func recent(_ list: [TableNotice], now: Date) -> [TableNotice] {
        Array(list.filter { now.timeIntervalSince($0.at) < showFor }.suffix(keep))
    }
}
