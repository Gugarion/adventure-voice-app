import Foundation

/// A shared screen ("party mode"): one iPhone or iPad in the room (often mirrored to a TV) shows the story to
/// everyone, and every phone is a controller. It joins nearby with the display role (TableWire.forDisplay), so it
/// is never sent anything private. These are its rules: who stays silent, and what the big screen shows.
enum SharedScreen {
    // MARK: Sound

    /// The flag every phone at the table gets: the host chose "The screen plays the sound" and a screen is at the
    /// table now. Nil otherwise, so a table without a screen sends nothing new.
    static func soundFlag(hostWants: Bool, screenAtTable: Bool) -> Bool? {
        hostWants && screenAtTable ? true : nil
    }

    /// Whether a phone at the table stays silent (no narration, no chimes, no tones; taps you feel stay).
    /// `inRoom` is the phone's own "I'm in the room with the screen" switch, nil until its player touches it.
    /// Untouched, a phone joined nearby is taken to be in the room (it found the table over Wi-Fi or Bluetooth)
    /// and the host's phone is too; a phone joined over iCloud is taken to be somewhere else, so it keeps its sound.
    static func phoneIsSilent(screenPlaysSound: Bool?, inRoom: Bool?, joinedNearby: Bool) -> Bool {
        guard screenPlaysSound == true else { return false }
        return inRoom ?? joinedNearby
    }

    /// What the "I'm in the room with the screen" switch shows before its player touches it.
    static func inRoomByDefault(joinedNearby: Bool) -> Bool { joinedNearby }

    /// Whether the screen itself reads the story aloud: only when the host chose "The screen plays the sound".
    /// Otherwise the phones read as they always did, and a screen reading too would talk over them.
    static func screenSpeaks(_ s: TableState) -> Bool { s.display == true && s.screenPlaysSound == true }

    // MARK: What the screen shows

    /// One option on the screen, with its votes. `voters` is empty while votes are hidden; `count` is then nil.
    struct Option: Equatable {
        var letter: String
        var text: String
        var count: Int?
        var voters: [String]
        var leading = false
    }

    /// A player's move as the room sees it, with the fate check drawn for it.
    struct Move: Equatable {
        var text: String
        var fate: String?
    }

    enum Phase: Equatable {
        case waiting          // nothing to show yet: the lobby, or the story hasn't started
        case thinking         // the DM is writing
        case telling          // the DM's turn is streaming in
        case playing          // the turn is in: over to the players
    }

    struct View: Equatable {
        var title: String
        var chapter: Int
        var phase: Phase
        var story: String                 // the DM's latest turn, or the part of the next one that has arrived
        var notes: [String] = []          // the DM's short answers to Apply now on that turn
        var picture: TablePicture?        // the latest scene picture up to the turn shown
        var lead: [Move]                  // the moves the turn shown answers
        var since: [Move]                 // moves sent after it, waiting for the DM
        var turn: String?                 // whose turn it is, in a line
        var options: [Option]
        var votes: [String]               // other open votes (skip this moment, a new table style), a line each
        var players: [String]             // everyone at the table, for the waiting screen
        var clock: String?
        var chapterEnded: Bool
    }

    /// The screen's view of the table. It reads only what the display role is sent, so nothing private can show.
    static func view(_ s: TableState) -> View {
        let name: (UUID) -> String = { id in s.seats.first { $0.id == id }?.name ?? "A player" }
        let lastDM = s.entries.last(where: \.dm)
        let previousDM = lastDM.flatMap { last in s.entries.last { $0.dm && $0.id < last.id } }
        func move(_ e: TableEntry) -> Move {
            let text = e.result.map { r in r.rows.first(where: \.won).map { "\($0.letter)) \($0.text)" } ?? r.outcome } ?? e.text
            return Move(text: text, fate: e.fate.map(FateCheck.shown))
        }
        let lead = s.entries.filter { !$0.dm && $0.id < (lastDM?.id ?? Int.max) && $0.id > (previousDM?.id ?? -1) }.map(move)
        let since = s.entries.filter { !$0.dm && $0.id > (lastDM?.id ?? -1) }.map(move)

        let phase: Phase
        if !s.live.isEmpty { phase = .telling }
        else if s.busy { phase = .thinking }
        else if s.lobby == true || lastDM == nil { phase = .waiting }
        else { phase = .playing }

        let shownEntry = lastDM?.id ?? -1
        let picture = s.pictures.filter { p in p.entry.map { $0 <= shownEntry } ?? false }.max { ($0.entry ?? 0) < ($1.entry ?? 0) }

        var options: [Option] = []
        if let c = s.choice, c.turn == lastDM?.id {
            let counts = c.voteCounts()
            let leaders = Set(c.leaders())
            for o in c.options {
                let voters = counts.first { $0.id == o.id }?.voters ?? []
                options.append(Option(letter: o.letter, text: o.shown, count: c.hidden ? nil : voters.count,
                                      voters: c.hidden ? [] : voters.map(name).sorted(),
                                      leading: !c.hidden && leaders.contains(o.id) && leaders.count == 1))
            }
            if let dm = counts.first(where: { $0.id == PartyChoice.dmPicks }), !c.hidden {
                options.append(Option(letter: "", text: "Let the DM pick", count: dm.voters.count, voters: dm.voters.map(name).sorted(),
                                      leading: leaders == [PartyChoice.dmPicks]))
            }
        } else if phase == .playing, let lastDM {
            options = lastDM.options.map { Option(letter: $0.letter, text: $0.text, count: nil, voters: []) }
        }

        var votes: [String] = []
        if let v = s.skipVote {
            votes.append("Skip this moment? \(v.yes) yes, \(v.no) no, \(max(v.voters.count - v.votes.count, 0)) still to vote")
        }
        if let v = s.styleVote, let style = s.proposedStyle {
            votes.append("Switch to \(style.label)? \(v.yes) yes, \(v.no) no, \(max(v.voters.count - v.votes.count, 0)) still to vote")
        }

        return View(title: s.title, chapter: s.chapter, phase: phase,
                    story: !s.live.isEmpty ? s.live : (lastDM?.text ?? ""),
                    notes: s.live.isEmpty ? (lastDM?.notes ?? []) : [],
                    picture: picture, lead: lead, since: since,
                    turn: phase == .playing ? turnLine(s, name: name) : nil,
                    options: phase == .telling || phase == .thinking ? [] : options,
                    votes: votes, players: s.seats.map(\.name), clock: s.clock, chapterEnded: s.crawl != nil)
    }

    /// Every name, the way a room reads it out: "Kit, Mira and Sam". The big screen has room for all of them.
    static func joined(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }

    /// Whose turn it is, as the room sees it. Nil when the story isn't waiting on anyone in particular.
    static func turnLine(_ s: TableState, name: (UUID) -> String) -> String? {
        if let call = s.call { return "Waiting for \(call.name) to make a call" }
        if let p = s.snapFor { return "Only \(name(p)) answers this one" }
        if let r = s.reconciling, !r.isEmpty { return joined(r.map(name)) + " settle a clash" }
        if let c = s.choice {
            if let who = c.callName(name) { return "It's \(who)'s call" }
            let here = Set(s.seats.filter(\.present).map(\.id))
            let waiting = c.waitingOn(here: here).map(name)
            let voted = c.voters.filter { c.votes[$0.uuidString] != nil }.map(name)
            if waiting.isEmpty { return "Everyone has voted" }
            return "Vote: waiting for " + joined(waiting) + (voted.isEmpty ? "" : ". Voted: " + joined(voted))
        }
        if s.mode.collectsMoves {
            let waiting = s.seats.filter { $0.present && !$0.declared }.map(\.name)
            return waiting.isEmpty ? "Every move is in" : "Waiting for moves from " + joined(waiting)
        }
        if s.mode == .spotlight, let id = s.spotlight { return "Spotlight on \(name(id))" }
        if let active = s.seats.first(where: \.active) { return "\(active.name)'s turn" }
        return nil
    }
}
