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
    var returned: Bool? = nil       // the player's own words, given back because they didn't go: an undo keeps it
    var turn: UUID? = nil           // the turn whose clearing up gave them back: done twice, it still gives them once

    /// These words are in it, as lines of their own.
    func holds(_ words: String) -> Bool { ("\n" + text + "\n").contains("\n" + words + "\n") }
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
    var ownTime = false             // plays on their own time over iCloud
    var activity = ""               // what their character is busy with in story time, and until when
    var deviceID: String?           // the phone they play from over iCloud
    var photo: String?              // a photo for their character, kept until the DM has written the character
    var inbox: [PrivateBeat] = []
    var arc: ArcCard?               // their character's arc card; only the player changes it
    var arcOffered = false          // the card was shown to them (they may have skipped it)
    var spotlights = 0              // Spotlight calls they've made, for the spotlight ledger
    var face: FaceRecipe?           // their reaction faces, when they made them themselves (else from their character)
    var faceOfPlayer = false        // their reactions show the player themself, not their character
    var aboutMe = ""                // how the player describes their own face, for that
    var myFace: FaceRecipe?         // the player's own face, when they made it by hand

    /// What was edited on the player's page, and nothing else: the DM or the player may have changed the rest since.
    mutating func takeEdits(from old: PartyPlayer, to new: PartyPlayer) {
        if new.name != old.name { name = new.name }
        if new.character != old.character { character = new.character }
        if new.characterKey != old.characterKey { characterKey = new.characterKey }
        if new.autopilot != old.autopilot { autopilot = new.autopilot }
        if new.profile != old.profile { profile = new.profile }
        if new.hardLines != old.hardLines { hardLines = new.hardLines }
        if new.dials != old.dials { dials = new.dials }
        if new.face != old.face { face = new.face }
        if new.faceOfPlayer != old.faceOfPlayer { faceOfPlayer = new.faceOfPlayer }
        if new.aboutMe != old.aboutMe { aboutMe = new.aboutMe }
        if new.myFace != old.myFace { myFace = new.myFace }
        let deleted = Set(old.held).subtracting(new.held)       // one that arrived meanwhile still waits
        if !deleted.isEmpty { held.removeAll { deleted.contains($0) } }
    }

    var label: String { character.isEmpty ? name : "\(name) (\(character))" }
    /// The keys the DM may use for this player's own options: character key, character's name (and its first
    /// word) and the player's name, lowercased.
    var optionKeys: [String] {
        let first = character.split(separator: " ").first.map(String.init) ?? ""
        return [characterKey, character, first, name].map { $0.lowercased() }.filter { !$0.isEmpty }
    }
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
/// It waits for everyone unless the host set a time limit for votes.
struct SkipVote: Codable, Hashable {
    var voters: [UUID]
    var votes: [String: Bool] = [:]       // player id -> true to skip, false to keep going
    var started = Date()
    var ends: Date? = nil                 // the host's time limit, if one is set

    var yes: Int { votes.values.filter { $0 }.count }
    var no: Int { votes.values.filter { !$0 }.count }

    /// true: skip. false: keep going. nil: still open. More than half of the voters decides it early;
    /// when time runs out (or the host goes on), those who voted decide, and a tie keeps going.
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
        case narrative, spotlight, encounter, plan, montage
        var id: String { rawValue }
        /// Named by what the players do (the DM's tools use the raw names).
        var label: String {
            switch self {
            case .narrative: return "Vote together"
            case .spotlight: return "One player decides"
            case .encounter: return "Everyone at once"
            case .plan: return "Plan together"
            case .montage: return "Montage"
            }
        }
        var explanation: String {
            switch self {
            case .narrative: return "With friends, everyone votes on the options, can add one, and can do something of their own meanwhile."
            case .spotlight: return "One player's call. The others lean, react, add an option, and can help or hinder."
            case .encounter: return "Everyone declares, then the DM resolves it all at once."
            case .plan: return "Everyone says what they'll do over the next stretch of story time, then the DM plays it out together."
            case .montage: return "Travel or downtime: everyone gives one line for what their character does, and the DM tells it as a montage."
            }
        }
        /// Modes where each present player gives a move and the DM resolves them all together.
        var collectsMoves: Bool { self == .encounter || self == .plan || self == .montage }
        /// One round, then the table goes back to narrative.
        var isOneShot: Bool { self == .plan || self == .montage }
        /// Modes where shared options open a table round (Party choice, or a Spotlight with the table weighing in).
        var hasRounds: Bool { self == .narrative || self == .spotlight }
    }

    var players: [PartyPlayer] = []
    var activeID: UUID?
    var mode: Mode = .narrative
    var spotlightID: UUID?
    var planSpan: String?                 // in a planning round, the stretch of story time it covers
    /// The host's time limit for votes and planning rounds, in minutes. Nil: wait for everyone (the host can
    /// always go on without the rest).
    var voteLimit: Int? = nil
    /// Party choice votes show who voted, but not what, until the round closes.
    var hiddenVotes = false
    var choice: PartyChoice?              // an open Party choice round
    /// Your call: the DM checks in before a character does something big their player didn't pick, and
    /// players can retouch how their character was written. A story setting, on by default.
    var yourCall = true
    var retouched: [String] = []          // "<chapter>-<DM turn>" of passages revised by a Retouch
    var interviews: [String: Interview] = [:]   // player id -> their private character interview, while one runs
    var style: TableStyle = .party        // how often the DM uses each kind of moment
    var styleVote: SkipVote? = nil        // a table vote on changing the style to `proposedStyle` (yes: change)
    var proposedStyle: TableStyle? = nil
    var tableMood = false                 // the host lets the DM see the table's emoji on its turns (tone only)
    var mood: [String: [String]] = [:]    // player id -> their emoji on the DM's latest turn
    var optionReactions = OptionReactions()   // emoji left on turns' options outside a vote
    var interviewsStart = false           // the interviews start the story: the Bonds round follows when all are done
    var ceiling: [String: Int] = [:]      // the host's limits for the whole table
    var reaction: ReactionBeat?
    var notes: [String] = []              // table changes to tell the DM with the next message
    var corrections: [StoryCorrection] = []   // "That's not right" from the Story so far page, for the DM's next turn
    // Playing on their own time over iCloud
    var turnHours = 24                    // how long players on their own time get for each round
    var roundStarted: Date?               // when the last DM turn ended
    var ownTimeMoves: [String: String] = [:]     // player id -> their move this round
    var ownTimeSecrets: [String: String] = [:]   // player id -> their secret move this round
    var ownTimeSkips: [String] = []       // ids of players on their own time who voted to skip this round
    var skipVote: SkipVote?               // a live vote to skip, while it's open
    /// Joined phones use the host's voices (locked), or each player may pick their own.
    var voicesLocked = true
    /// The host's "The screen plays the sound": with a shared screen at the table, it reads the story aloud and the
    /// phones in the room stay silent (SharedScreen).
    var screenSound = false
    /// Phones the host took off the table: their claims and moves over iCloud are ignored.
    var removedPhones: [String] = []
    /// The iCloud invite link while the table is shared over iCloud.
    var cloudShareURL: String?
    /// How each closed Party choice of this chapter shows in the story (ChoiceResult), by `resultKey`.
    var choiceResults: [String: ChoiceResult] = [:]
    /// How the table answers the open turn. Nil when nothing is asked of it.
    var moment: Moment? = nil
    /// Questions to players, open ones and those whose result shows in the story.
    var questions: [AskedQuestion] = []
    /// When votes and moves stay hidden until the round closes (`whenHidden` also reads stories from before it).
    var hiddenRule: HiddenRule? = nil

    /// A closed round's place in the story: its chapter, and the index of the message that sent it to the DM.
    static func resultKey(chapter: Int, message: Int) -> String { "\(chapter):\(message)" }

    /// Keeps a closed round's result, and only this chapter's.
    mutating func keepResult(_ r: ChoiceResult, chapter: Int, message: Int) {
        choiceResults = choiceResults.filter { $0.key.hasPrefix("\(chapter):") }
        choiceResults[Self.resultKey(chapter: chapter, message: message)] = r
    }

    /// Multiplayer features turn on once a second person joins.
    var isMultiplayer: Bool { players.count >= 2 }

    private static let leftForGood = " has left the game for good."
    /// The note that tells the DM someone left, and how to spot it among the waiting notes.
    static func goodbye(_ p: PartyPlayer) -> String {
        "\(p.name)\(leftForGood) Write \(p.character.isEmpty ? "their character" : p.character) out gently, or keep them as a background character the DM plays."
    }
    static func isGoodbye(_ note: String) -> Bool { note.contains(leftForGood) }

    private static let joined = " just joined the table"
    static let nowMultiplayer = "This story is now multiplayer."

    /// Takes back what still waits to tell the DM about someone's arrival. True if the DM never heard they came.
    @discardableResult mutating func dropArrival(of name: String) -> Bool {
        let unheard = notes.contains { $0.hasPrefix(name + Self.joined) }
        notes.removeAll { $0.hasPrefix(name + Self.joined) || LobbyRules.isLateJoinerNote($0, player: name) }
        if !isMultiplayer { notes.removeAll { $0.hasPrefix(Self.nowMultiplayer) } }
        return unheard
    }

    /// A new name before the DM heard of their arrival: the waiting notes say the new one.
    mutating func renameArrival(_ old: String, to new: String) {
        guard !old.isEmpty, !new.isEmpty, old != new else { return }
        for i in notes.indices where notes[i].hasPrefix(old + Self.joined) || LobbyRules.isLateJoinerNote(notes[i], player: old) {
            notes[i] = new + notes[i].dropFirst(old.count)
        }
    }
    var present: [PartyPlayer] { players.filter(\.present) }
    /// Players taking part over iCloud, on their own time.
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
            if !p.activity.isEmpty { s += ", busy with: \(p.activity)" }
            return s
        }
        parts.append("Table: " + table.joined(separator: "; ") + ".")
        parts.append("Mode: \(mode.rawValue)" + (mode == .spotlight ? (player(spotlightID).map { ", on \($0.name)" } ?? "")
            : mode.isOneShot ? (planSpan.map { ", covering \($0)" } ?? "") : "") + ".")
        parts.append("Turns so far: " + players.map { "\($0.name) \($0.turns)" }.joined(separator: ", ") + ".")
        parts.append("Spotlights so far: " + players.map { "\($0.name) \($0.spotlights)" }.joined(separator: ", ") + ".")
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
        parts.append(style.forDM)
        parts += arcLines()
        if tableMood, let m = Crawl.moodLine(mood) { parts.append(m) }
        if !yourCall { parts.append("Your call is off at this table: no check-ins.") }
        else if !style.checksIn { parts.append("No check-ins in this style.") }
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
        activity = try c.decodeIfPresent(String.self, forKey: .activity) ?? ""
        deviceID = try c.decodeIfPresent(String.self, forKey: .deviceID)
        photo = try c.decodeIfPresent(String.self, forKey: .photo)
        inbox = try c.decodeIfPresent([PrivateBeat].self, forKey: .inbox) ?? []
        arc = try? c.decodeIfPresent(ArcCard.self, forKey: .arc)
        arcOffered = try c.decodeIfPresent(Bool.self, forKey: .arcOffered) ?? false
        spotlights = try c.decodeIfPresent(Int.self, forKey: .spotlights) ?? 0
        face = try? c.decodeIfPresent(FaceRecipe.self, forKey: .face)
        faceOfPlayer = (try? c.decodeIfPresent(Bool.self, forKey: .faceOfPlayer)) ?? false
        aboutMe = (try? c.decodeIfPresent(String.self, forKey: .aboutMe)) ?? ""
        myFace = try? c.decodeIfPresent(FaceRecipe.self, forKey: .myFace)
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
        planSpan = try c.decodeIfPresent(String.self, forKey: .planSpan)
        voteLimit = try c.decodeIfPresent(Int.self, forKey: .voteLimit)
        hiddenVotes = try c.decodeIfPresent(Bool.self, forKey: .hiddenVotes) ?? false
        choice = try? c.decodeIfPresent(PartyChoice.self, forKey: .choice)
        yourCall = try c.decodeIfPresent(Bool.self, forKey: .yourCall) ?? true
        retouched = try c.decodeIfPresent([String].self, forKey: .retouched) ?? []
        interviews = (try? c.decodeIfPresent([String: Interview].self, forKey: .interviews)) ?? [:]
        interviewsStart = try c.decodeIfPresent(Bool.self, forKey: .interviewsStart) ?? false
        tableMood = try c.decodeIfPresent(Bool.self, forKey: .tableMood) ?? false
        style = (try? c.decodeIfPresent(TableStyle.self, forKey: .style)) ?? .party
        styleVote = try? c.decodeIfPresent(SkipVote.self, forKey: .styleVote)
        proposedStyle = try? c.decodeIfPresent(TableStyle.self, forKey: .proposedStyle)
        mood = try c.decodeIfPresent([String: [String]].self, forKey: .mood) ?? [:]
        optionReactions = (try? c.decodeIfPresent(OptionReactions.self, forKey: .optionReactions)) ?? OptionReactions()
        ceiling = try c.decodeIfPresent([String: Int].self, forKey: .ceiling) ?? [:]
        reaction = try? c.decodeIfPresent(ReactionBeat.self, forKey: .reaction)
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
        corrections = (try? c.decodeIfPresent([StoryCorrection].self, forKey: .corrections)) ?? []
        turnHours = try c.decodeIfPresent(Int.self, forKey: .turnHours) ?? 24
        roundStarted = try c.decodeIfPresent(Date.self, forKey: .roundStarted)
        ownTimeMoves = try c.decodeIfPresent([String: String].self, forKey: .ownTimeMoves) ?? [:]
        ownTimeSecrets = try c.decodeIfPresent([String: String].self, forKey: .ownTimeSecrets) ?? [:]
        ownTimeSkips = try c.decodeIfPresent([String].self, forKey: .ownTimeSkips) ?? []
        skipVote = try? c.decodeIfPresent(SkipVote.self, forKey: .skipVote)
        voicesLocked = try c.decodeIfPresent(Bool.self, forKey: .voicesLocked) ?? true
        screenSound = try c.decodeIfPresent(Bool.self, forKey: .screenSound) ?? false
        removedPhones = try c.decodeIfPresent([String].self, forKey: .removedPhones) ?? []
        cloudShareURL = try c.decodeIfPresent(String.self, forKey: .cloudShareURL)
        choiceResults = (try? c.decodeIfPresent([String: ChoiceResult].self, forKey: .choiceResults)) ?? [:]
        moment = try? c.decodeIfPresent(Moment.self, forKey: .moment)
        questions = (try? c.decodeIfPresent([AskedQuestion].self, forKey: .questions)) ?? []
        hiddenRule = try? c.decodeIfPresent(HiddenRule.self, forKey: .hiddenRule)
    }
}
