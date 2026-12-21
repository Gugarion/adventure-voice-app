import Foundation

/// A joined phone's moves over iCloud, kept until iCloud has them. A write that fails (no signal, iCloud busy)
/// used to be lost without a word, so an option typed at the table could vanish; now each move waits here, in
/// order, and is tried again until it's in. Saved on the phone, so a move survives the app being closed. It waits
/// here as it is and is sealed for the host only when it's written, so it always gets the host's current key.
struct CloudOutbox: Codable, Equatable {
    struct Item: Codable, Equatable {
        var path: String
        var move: Data                     // the move itself (SharedMove), not sealed yet
        var choice: ChoiceAction?          // a Party choice move, still shown on this phone until the host has it
        var written: Date?                 // when iCloud took it
        var created = Date()
    }

    private(set) var items: [Item] = []

    /// The outbox as it was saved. `lost` when it held something that can't go out any more: it was saved by an
    /// older build, or for the id this phone had before.
    static func load(_ saved: Data?, phone: String) -> (box: CloudOutbox, lost: Bool) {
        guard let saved else { return (CloudOutbox(), false) }
        guard var box = try? JSONDecoder().decode(CloudOutbox.self, from: saved) else { return (CloudOutbox(), true) }
        let waiting = box.unwritten.count
        box.items.removeAll { CloudRules.moveSender($0.path) != phone }
        return (box, box.unwritten.count < waiting)
    }

    static let lostNotice = "Something you sent earlier may not have gone out. Check your last move and send it again if it's missing."

    /// How long after a move reached iCloud the host's table is trusted to include it: two of the host's checks.
    static let hostCatchUp: TimeInterval = 15
    /// Waits between tries of a write that failed: quickly at first, then once a minute.
    static func retryDelay(attempt: Int) -> TimeInterval { [2, 5, 10, 20, 30, 60][min(max(attempt, 0), 5)] }

    mutating func add(path: String, move: Data, choice: ChoiceAction?) {
        items.append(Item(path: path, move: move, choice: choice))
    }

    /// The moves still to write, oldest first.
    var unwritten: [Item] { items.filter { $0.written == nil } }

    /// iCloud has it. Only a Party choice stays, to be shown until the host has it; anything else (a photo, a
    /// secret) leaves this phone at once.
    mutating func markWritten(_ path: String, at date: Date) {
        guard let i = items.firstIndex(where: { $0.path == path }) else { return }
        if items[i].choice == nil { items.remove(at: i) } else { items[i].written = date }
    }

    /// Drops Party choices the host has surely picked up: written, and the host's table updated well after. True
    /// when anything went.
    @discardableResult
    mutating func forget(hostUpdated: Date) -> Bool {
        let before = items.count
        items.removeAll { item in
            guard let w = item.written else { return false }
            return hostUpdated > w.addingTimeInterval(Self.hostCatchUp)
        }
        return items.count != before
    }

    /// A vote or option that never got out within this long is for a round long gone, so it isn't sent late.
    /// Other moves (a move on the player's own time, a question) still go, however late.
    static let choiceTooOld: TimeInterval = 600

    mutating func dropOldChoices(now: Date) {
        items.removeAll { $0.written == nil && $0.choice != nil && now.timeIntervalSince($0.created) > Self.choiceTooOld }
    }

    /// The host's copy of a Party choice with this phone's own moves the host hasn't picked up yet put back on
    /// top, so a vote or an added option doesn't flicker away while it travels. Only the latest of each kind
    /// counts (an option sent after "writing" means the writing is over).
    func overlay(_ choice: PartyChoice, by player: UUID) -> PartyChoice {
        var c = choice
        let pending = items.compactMap(\.choice)
        let option = pending.last { if case .add = $0 { return true }; if case .withdraw = $0 { return true }; if case .writing = $0 { return true }; return false }
        let vote = pending.last { if case .vote = $0 { return true }; if case .unvote = $0 { return true }; return false }
        for a in [option, vote].compactMap({ $0 }) {
            var copy = c
            if copy.apply(a, by: player) { c = copy }
        }
        return c
    }
}

/// An option being written that nobody has heard about for a while is let go, so the "writing" dots and the
/// ghost row never stay up for good when a phone went quiet. The phone writing says so again every minute.
enum TypingRules {
    static let renewEvery: TimeInterval = 60
    static let staleAfter: TimeInterval = 300

    /// The writers to clear: those last heard from too long ago, or never heard from on this phone (an app
    /// opened again after being closed counts its writers from then).
    static func stale(writing: [UUID], lastHeard: [UUID: Date], since opened: Date, now: Date) -> [UUID] {
        writing.filter { now.timeIntervalSince(lastHeard[$0] ?? opened) > staleAfter }
    }
}
