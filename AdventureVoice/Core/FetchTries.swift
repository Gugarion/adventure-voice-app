import Foundation

/// Asking another phone for files (the host's voice clips, pictures) without getting stuck: an id that
/// didn't arrive is asked for again after a while, and given up on after a few tries, so one clip that
/// can't be sent never holds up the rest.
struct FetchTries {
    var retryAfter: TimeInterval = 12
    var maxTries = 4
    private var tries: [String: (count: Int, at: Date)] = [:]

    init(retryAfter: TimeInterval = 12, maxTries: Int = 4) {
        self.retryAfter = retryAfter
        self.maxTries = maxTries
    }

    /// True once an id has been asked for `maxTries` times without arriving.
    func gaveUp(_ id: String) -> Bool { (tries[id]?.count ?? 0) >= maxTries }

    /// Up to `limit` of the wanted ids that are due (never asked, or asked long enough ago), marked as asked.
    mutating func next(from wanted: [String], limit: Int, now: Date = Date()) -> [String] {
        let due = wanted.filter { id in
            guard let t = tries[id] else { return true }
            return t.count < maxTries && now.timeIntervalSince(t.at) >= retryAfter
        }
        // Ones asked for least come first, so a stubborn id doesn't keep the others waiting.
        let picked = due.enumerated()
            .sorted { ((tries[$0.element]?.count ?? 0), $0.offset) < ((tries[$1.element]?.count ?? 0), $1.offset) }
            .prefix(limit).map(\.element)
        for id in picked { tries[id] = ((tries[id]?.count ?? 0) + 1, now) }
        return picked
    }

    /// The id arrived.
    mutating func done(_ id: String) { tries[id] = nil }

    mutating func reset() { tries = [:] }
}
