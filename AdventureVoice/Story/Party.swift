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
    var question: String? = nil     // set when this is the DM's answer to the player's own question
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
    var ownTime = false             // plays on their own time through the shared folder
    var deviceID: String?           // the phone they play from through the shared folder
    var inbox: [PrivateBeat] = []

    var label: String { character.isEmpty ? name : "\(name) (\(character))" }
    var unread: [PrivateBeat] { inbox.filter { !$0.read } }
    /// What the DM told them alone, without their answered questions (those show in Ask the DM).
    var privateBeats: [PrivateBeat] { inbox.filter { $0.question == nil } }
}

/// A moment where one player's plan affects others, who each get to go along, object or do something else.
struct ReactionBeat: Codable, Hashable {
    var proposal: String
    var players: [UUID]
    var answers: [String: String] = [:]   // player id -> answer
}

/// A request to move past a moment, decided by the players who are here live. Who asked is never shown.
struct SkipVote: Codable, Hashable {
    static let seconds: TimeInterval = 60
    var voters: [UUID]
    var votes: [String: Bool] = [:]       // player id -> true to skip, false to keep going
    var started = Date()

    var yes: Int { votes.values.filter { $0 }.count }
    var no: Int { votes.values.filter { !$0 }.count }
    var ends: Date { started.addingTimeInterval(Self.seconds) }

    /// true: skip. false: keep going. nil: still open. More than half of the voters decides it early;
    /// when time runs out, those who voted decide, and a tie keeps going.
    func outcome(timeUp: Bool) -> Bool? {
        let half = Double(voters.count) / 2
        if Double(yes) > half { return true }
        if Double(no) >= half { return false }
        if timeUp || votes.count >= voters.count { return yes > no }
        return nil
    }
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
    // Playing over the day through a shared folder
    var folderBookmark: Data?             // the shared iCloud Drive folder, on the host's phone
    var turnHours = 24                    // how long players on their own time get for each round
    var roundStarted: Date?               // when the last DM turn ended
    var ownTimeMoves: [String: String] = [:]     // player id -> their move this round
    var ownTimeSecrets: [String: String] = [:]   // player id -> their secret move this round
    var ownTimeSkips: [String] = []       // ids of players on their own time who voted to skip this round
    var skipVote: SkipVote?               // a live vote to skip, while it's open
    // Playing live from anywhere through the relay on the host's computer
    var relayAddress: String?
    var relayCode: String?
    /// Joined phones use the host's voices (locked), or each player may pick their own.
    var voicesLocked = true

    /// Multiplayer features turn on once a second person joins.
    var isMultiplayer: Bool { players.count >= 2 }
    var present: [PartyPlayer] { players.filter(\.present) }
    /// Players taking part from the shared folder, on their own time.
    var onOwnTime: [PartyPlayer] { players.filter(\.ownTime) }
    var deadline: Date? { roundStarted.map { $0.addingTimeInterval(Double(turnHours) * 3600) } }
    var active: PartyPlayer? { players.first { $0.id == activeID } ?? present.first ?? players.first }
    var hostID: UUID? { players.first?.id }

    func player(_ id: UUID?) -> PartyPlayer? { players.first { $0.id == id } }

    /// Players on their own time who did anything this round: a move, a secret move or a skip vote.
    var ownTimeMovers: [PartyPlayer] {
        onOwnTime.filter { p in
            let k = p.id.uuidString
            return ownTimeMoves[k] != nil || ownTimeSecrets[k] != nil || ownTimeSkips.contains(k)
        }
    }
    /// On their own time, a skip goes ahead when more than half of the players who took part this round asked for it.
    var ownTimeSkipPasses: Bool { !ownTimeSkips.isEmpty && ownTimeSkips.count * 2 > ownTimeMovers.count }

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
            let reading = players.filter { $0.present || $0.ownTime }      // everyone who will read this turn
            let levels = reading.compactMap { $0.dials[d.rawValue] } + [ceiling[d.rawValue]].compactMap { $0 }
            return levels.min().map { (d, $0) }
        }
    }

    /// A short, hidden note sent before each player message so the DM knows who is at the table.
    func header(speaker: PartyPlayer?) -> String {
        var parts: [String] = []
        let table = players.map { p -> String in
            var s = !p.character.isEmpty ? "\(p.name) playing \(p.character)"
                : p.id == hostID ? "\(p.name) playing the story's main character (the one played so far)"
                : "\(p.name) (character not chosen yet)"
            if p.ownTime && !p.present {
                s += ", playing on their own time" + (ownTimeMoves[p.id.uuidString] == nil
                    ? " (no move yet this round" + (p.autopilot.isEmpty ? "" : "; autopilot: \(p.autopilot)") + ")" : "")
            } else if !p.present {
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
        let moves = players.compactMap { p in ownTimeMoves[p.id.uuidString].map { "\(p.label): \($0)" } }
        if !moves.isEmpty { parts.append("Moves from players on their own time: " + moves.joined(separator: "; ") + ".") }
        let secrets = players.compactMap { p in ownTimeSecrets[p.id.uuidString].map { "\(p.label): \($0)" } }
        if !secrets.isEmpty {
            parts.append("Secret moves (only the DM and that player know; answer each with private_beat): " + secrets.joined(separator: "; ") + ".")
        }
        if ownTimeSkipPasses { parts.append("The players on their own time voted to skip the current moment: move past it, without asking who or why.") }
        if !onOwnTime.isEmpty, let d = deadline {
            parts.append("Players on their own time have until \(d.formatted(date: .abbreviated, time: .shortened)) for this round.")
        }
        if !notes.isEmpty { parts.append("Table notes: " + notes.joined(separator: " ")) }
        return "[[party]] " + parts.joined(separator: " ")
    }
}

// Saved parties load even after new fields are added: anything missing takes its default.
extension PartyPlayer {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decode(String.self, forKey: .name))
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? id
        character = try c.decodeIfPresent(String.self, forKey: .character) ?? ""
        characterKey = try c.decodeIfPresent(String.self, forKey: .characterKey) ?? ""
        present = try c.decodeIfPresent(Bool.self, forKey: .present) ?? true
        autopilot = try c.decodeIfPresent(String.self, forKey: .autopilot) ?? ""
        profile = try c.decodeIfPresent(String.self, forKey: .profile) ?? ""
        hardLines = try c.decodeIfPresent(String.self, forKey: .hardLines) ?? ""
        dials = try c.decodeIfPresent([String: Int].self, forKey: .dials) ?? [:]
        held = try c.decodeIfPresent([String].self, forKey: .held) ?? []
        turns = try c.decodeIfPresent(Int.self, forKey: .turns) ?? 0
        ownTime = try c.decodeIfPresent(Bool.self, forKey: .ownTime) ?? false
        deviceID = try c.decodeIfPresent(String.self, forKey: .deviceID)
        inbox = try c.decodeIfPresent([PrivateBeat].self, forKey: .inbox) ?? []
    }
}

extension Party {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        players = try c.decodeIfPresent([PartyPlayer].self, forKey: .players) ?? []
        activeID = try c.decodeIfPresent(UUID.self, forKey: .activeID)
        mode = (try? c.decodeIfPresent(Mode.self, forKey: .mode)) ?? .narrative
        spotlightID = try c.decodeIfPresent(UUID.self, forKey: .spotlightID)
        ceiling = try c.decodeIfPresent([String: Int].self, forKey: .ceiling) ?? [:]
        reaction = try? c.decodeIfPresent(ReactionBeat.self, forKey: .reaction)
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
        folderBookmark = try c.decodeIfPresent(Data.self, forKey: .folderBookmark)
        turnHours = try c.decodeIfPresent(Int.self, forKey: .turnHours) ?? 24
        roundStarted = try c.decodeIfPresent(Date.self, forKey: .roundStarted)
        ownTimeMoves = try c.decodeIfPresent([String: String].self, forKey: .ownTimeMoves) ?? [:]
        ownTimeSecrets = try c.decodeIfPresent([String: String].self, forKey: .ownTimeSecrets) ?? [:]
        ownTimeSkips = try c.decodeIfPresent([String].self, forKey: .ownTimeSkips) ?? []
        skipVote = try? c.decodeIfPresent(SkipVote.self, forKey: .skipVote)
        relayAddress = try c.decodeIfPresent(String.self, forKey: .relayAddress)
        relayCode = try c.decodeIfPresent(String.self, forKey: .relayCode)
        voicesLocked = try c.decodeIfPresent(Bool.self, forKey: .voicesLocked) ?? true
    }
}

extension StoryStore {
    /// The player character's name from the bible's "Player character" section (never the DM Vault).
    static func mainCharacter(in bible: String) -> String? {
        let lines = playerView(of: bible).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = lines.firstIndex(where: { l in
            let low = l.lowercased()
            return (l.hasPrefix("#") || l.first?.isNumber == true || l.hasPrefix("**")) && low.contains("player character")
        }) else { return nil }
        var section: [String] = []
        // A "2. Player character: Name, ..." line can hold the name itself.
        if let colon = lines[start].firstIndex(of: ":") { section.append(String(lines[start][lines[start].index(after: colon)...])) }
        for l in lines[(start + 1)...] {
            if l.hasPrefix("#") { break }
            section.append(l)
            if section.count > 12 { break }
        }
        let text = section.joined(separator: "\n")
        func clean(_ s: Substring) -> String? {
            let t = s.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "_", with: "")
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-:")))
            let name = t.split(whereSeparator: { ",.;(\n".contains($0) }).first.map(String.init)?
                .components(separatedBy: " - ")[0].components(separatedBy: " \u{2014} ")[0]
                .trimmingCharacters(in: .whitespaces)
            guard let name, !name.isEmpty, name.count <= 40, name.split(separator: " ").count <= 5 else { return nil }
            return name
        }
        if let m = text.firstMatch(of: #/(?i)\bname\**\s*[:\-]\s*([^\n]+)/#), let n = clean(m.1) { return n }
        if let first = section.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return clean(Substring(first.drop { $0 == "-" || $0 == " " }))
        }
        return nil
    }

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
