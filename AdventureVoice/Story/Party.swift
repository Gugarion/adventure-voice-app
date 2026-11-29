import Foundation

/// Content dials a player can turn down for themselves. The table plays at the strictest setting of the
/// players who are there. Leaving a dial unset means "whatever the story's session zero settings say".
enum ContentDial: String, CaseIterable, Identifiable {
    case violence, romance, horror, gore, dark = "dark themes"
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    static let levels = ["off", "light", "moderate", "intense"]
}

/// Something the DM wants only one player to see, shown on a pass-the-phone screen.
struct PrivateBeat: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
    var options: [String] = []
    var read = false
    var created = Date()
}

/// One person at the table and the character they play.
struct PartyPlayer: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var character = ""              // their character's name
    var characterKey = ""           // the character's visual guide key, once there is one
    var present = true
    var autopilot = ""              // what their character should do while they're away
    var profile = ""                // personality profile, kept up to date by the DM
    var hardLines = ""              // things to leave out entirely
    var dials: [String: Int] = [:]  // ContentDial raw value -> level index; missing means story default
    var held: [String] = []         // big personal choices waiting for them to come back
    var turns = 0                   // how many times they've acted, for spotlight balance
    var inbox: [PrivateBeat] = []

    var label: String { character.isEmpty ? name : "\(name) (\(character))" }
    var unread: [PrivateBeat] { inbox.filter { !$0.read } }
}

/// A moment where one player's plan affects others, who each get to go along, object or do something else.
struct ReactionBeat: Codable, Hashable {
    var proposal: String
    var players: [UUID]
    var answers: [String: String] = [:]   // player id -> answer
}

/// Everyone playing one story on this phone, plus how the table is running right now.
/// Saved as party.json in the story's folder, so story backups include it.
struct Party: Codable, Hashable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case narrative, spotlight, encounter
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var explanation: String {
            switch self {
            case .narrative: return "Anyone can act, in any order."
            case .spotlight: return "One player's moment. The others can still react."
            case .encounter: return "Everyone declares, then the DM resolves it all at once."
            }
        }
    }

    var players: [PartyPlayer] = []
    var activeID: UUID?
    var mode: Mode = .narrative
    var spotlightID: UUID?
    var ceiling: [String: Int] = [:]      // the host's limits for the whole table
    var reaction: ReactionBeat?
    var notes: [String] = []              // table changes to tell the DM with the next message

    /// Multiplayer features turn on once a second person joins.
    var isMultiplayer: Bool { players.count >= 2 }
    var present: [PartyPlayer] { players.filter(\.present) }
    var active: PartyPlayer? { players.first { $0.id == activeID } ?? present.first ?? players.first }
    var hostID: UUID? { players.first?.id }

    func player(_ id: UUID?) -> PartyPlayer? { players.first { $0.id == id } }

    /// Finds a player by their name or their character's name, ignoring case.
    func find(_ name: String) -> PartyPlayer? {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !n.isEmpty else { return nil }
        return players.first { $0.name.lowercased() == n || $0.character.lowercased() == n || $0.characterKey == n }
            ?? players.first { $0.name.lowercased().hasPrefix(n) || n.hasPrefix($0.name.lowercased() + " ") }
    }

    mutating func update(_ id: UUID?, _ change: (inout PartyPlayer) -> Void) {
        guard let i = players.firstIndex(where: { $0.id == id }) else { return }
        change(&players[i])
    }

    /// The strictest level for each dial among the players who are here, capped by the host's ceiling.
    func limits() -> [(ContentDial, Int)] {
        ContentDial.allCases.compactMap { d in
            let levels = present.compactMap { $0.dials[d.rawValue] } + [ceiling[d.rawValue]].compactMap { $0 }
            return levels.min().map { (d, $0) }
        }
    }

    /// A short, hidden note sent before each player message so the DM knows who is at the table.
    func header(speaker: PartyPlayer?) -> String {
        var parts: [String] = []
        let table = players.map { p -> String in
            var s = p.character.isEmpty ? "\(p.name) (character not chosen yet)" : "\(p.name) playing \(p.character)"
            if !p.present {
                s += ", away" + (p.autopilot.isEmpty ? " (autopilot: stay in character, keep out of trouble)" : " (autopilot: \(p.autopilot))")
            } else if p.id == speaker?.id {
                s += ", speaking now"
            }
            return s
        }
        parts.append("Table: " + table.joined(separator: "; ") + ".")
        parts.append("Mode: \(mode.rawValue)" + (mode == .spotlight ? (player(spotlightID).map { ", on \($0.name)" } ?? "") : "") + ".")
        parts.append("Turns so far: " + players.map { "\($0.name) \($0.turns)" }.joined(separator: ", ") + ".")
        let lim = limits()
        if !lim.isEmpty {
            parts.append("Content limits for this turn (strictest of those here): "
                         + lim.map { "\($0.0.rawValue) \(ContentDial.levels[$0.1])" }.joined(separator: ", ") + ".")
        }
        let lines = players.map(\.hardLines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if !lines.isEmpty { parts.append("Hard lines at this table: " + lines.joined(separator: "; ") + ".") }
        for p in players where !p.held.isEmpty {
            parts.append((p.present ? "Waiting for \(p.name), who is here now, so bring it up: " : "Waiting for \(p.name) to come back: ")
                         + p.held.joined(separator: "; ") + ".")
        }
        if let r = reaction {
            let answered = r.players.compactMap { id -> String? in
                guard let p = player(id) else { return nil }
                if let a = r.answers[id.uuidString] { return "\(p.name) \(a)" }
                return "\(p.name) " + (p.present ? "didn't answer, so goes along" : "is away, so their autopilot decides")
            }
            parts.append("Reactions to \"\(r.proposal)\": " + answered.joined(separator: "; ") + ".")
        }
        if !notes.isEmpty { parts.append("Table notes: " + notes.joined(separator: " ")) }
        return "[[party]] " + parts.joined(separator: " ")
    }
}

extension StoryStore {
    func party(for s: StoryMeta) -> Party {
        guard let data = try? Data(contentsOf: dir(s).appendingPathComponent("party.json")) else { return Party() }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return (try? d.decode(Party.self, from: data)) ?? Party()
    }

    func saveParty(_ p: Party, for s: StoryMeta) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        try? e.encode(p).write(to: dir(s).appendingPathComponent("party.json"), options: .atomic)
    }
}
