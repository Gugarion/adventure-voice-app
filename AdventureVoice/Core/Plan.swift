import Foundation

/// Who runs a part of the game for a table: the publisher's service, the host's own equipment, or a mix.
enum HostingChoice: String, Codable, CaseIterable {
    case weRunIt, mixed, iRunIt
}

extension HostingChoice {
    /// Only the host running everything exists today; the others are shown as coming later.
    var isAvailable: Bool { self == .iRunIt }
}

/// The parts that can be run in different places.
enum HostedPart: String, Codable, CaseIterable {
    case dm, pictures, voices
}

/// What a table may use in a month and who runs each part. The host's plan covers the whole table; players who
/// join are never checked. Today there is one plan, `local`: the host runs everything and nothing is limited.
/// Paid plans later are more values of this same record, so the rest of the app doesn't change.
struct Plan: Codable, Hashable {
    var id: String
    var turnsPerMonth: Int? = nil           // nil: no limit
    var picturesPerMonth: Int? = nil
    var seats: Int? = nil
    var runs: [String: HostingChoice] = [:] // HostedPart -> who runs it; missing means the host does

    static let local = Plan(id: "local")

    func hosting(_ part: HostedPart) -> HostingChoice { runs[part.rawValue] ?? .iRunIt }

    enum Answer: Equatable {
        case yes
        case limitReached(Usage.Kind, limit: Int)
    }

    /// Whether one more of something fits this month. Only parts the plan's service runs are counted against it.
    func allows(_ kind: Usage.Kind, used: Usage) -> Answer {
        switch kind {
        case .turn:
            if hosting(.dm) != .iRunIt, let limit = turnsPerMonth, used.turns >= limit { return .limitReached(.turn, limit: limit) }
        case .picture:
            if hosting(.pictures) != .iRunIt, let limit = picturesPerMonth, used.pictures >= limit { return .limitReached(.picture, limit: limit) }
        case .voiceSecond:
            break
        }
        return .yes
    }

    func seatFree(taken: Int) -> Bool { seats.map { taken < $0 } ?? true }
}

/// What a table used in one month.
struct Usage: Codable, Hashable {
    enum Kind: String, Codable { case turn, picture, voiceSecond }
    var turns = 0
    var pictures = 0
    var voiceSeconds = 0
}

/// Counts what each month used, on the device. Shown to the host as plain information, and the numbers a plan's
/// limits are checked against.
struct UsageMeter: Codable, Hashable {
    static let monthsKept = 12
    private(set) var months: [String: Usage] = [:]      // "2026-12" -> that month's use

    /// The month a moment falls in, the same everywhere in the world.
    static func month(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        let c = cal.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    func usage(at date: Date = Date()) -> Usage { months[Self.month(date)] ?? Usage() }

    mutating func count(_ kind: Usage.Kind, _ amount: Int = 1, at date: Date = Date()) {
        guard amount > 0 else { return }
        let key = Self.month(date)
        var u = months[key] ?? Usage()
        switch kind {
        case .turn: u.turns += amount
        case .picture: u.pictures += amount
        case .voiceSecond: u.voiceSeconds += amount
        }
        months[key] = u
        for old in months.keys.sorted().dropLast(Self.monthsKept) { months[old] = nil }
    }
}

/// Where the app learns the host's plan. Today the only source is `LocalPlans`. A store subscription or a host
/// box licence becomes another source behind the same question.
protocol PlanSource: Sendable {
    func plan() async -> Plan
}

struct LocalPlans: PlanSource {
    func plan() async -> Plan { .local }
}
