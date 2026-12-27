import Foundation

/// Playing when not in the same room, through the table's zone in iCloud (CloudDrop.swift). The host's phone
/// still runs the story. Each story's files in the zone:
///   <story id>/table.json              written by the host: the shared story and who plays from which phone
///   <story id>/players/<id>.json       written by the host: one player's record, with their private messages,
///                                      sealed so only that player's phone can open it (Core/TableSeal.swift)
///   <story id>/moves/<phone>-<n>.json  written by players' phones, signed and sealed so only the host's phone
///                                      can open it, read and removed by the host
///   <story id>/images, <story id>/voices  the table's pictures and voice clips, put there by the host
///   <story id>/chapters/<n>-<mark>.json   the finished chapters' pages, put there by the host (CloudRules.chapterFile)

struct SharedTable: Codable {
    var state: TableState
    var claims: [String: UUID]          // phone id -> player id
    var deadline: Date?
    var updated = Date()
    var hostKey: String? = nil          // the host phone's public key: players' phones seal their moves for it and open their own file with it
    var chapters: [String]? = nil       // the finished chapters' pages that are up, by file name (CloudRules.chapterFile)
    var removed: [String]? = nil        // phones the host took off the table
}

struct SharedSeat: Codable {
    var player: PartyPlayer
    var move: String?
    /// The open Party choice as this player may see it: their own Meanwhile move, help or hinder, and their own
    /// vote when votes are hidden. The table's copy, which everyone can read, has none of those.
    var choice: PartyChoice? = nil
    /// The world as this player's character knows it (the table's copy has only what everyone knows), and their
    /// "That's not right" notes still waiting for the DM.
    var world: WorldUpdate? = nil
    var corrections: [String]? = nil
    /// The latest turn with this player's own options, on screen and read aloud, in a round where each has their own.
    var latest: TableEntry? = nil
}

struct SharedMove: Codable {
    var phone: String
    var name: String
    var message: TableMessage
    var ownTime: Bool? = nil            // the player chose to play on their own time
    var version: Int? = nil             // the phone's TableWire.version when this was written (nil: from before phones told it)
}

struct CloudTableFound: Identifiable, Hashable {
    var story: String
    var title: String
    var id: String { story }
}

enum TableCodec {
    static func encode<T: Encodable>(_ v: T) -> Data? {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        return try? e.encode(v)
    }

    static func decode<T: Decodable>(_ t: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try? d.decode(T.self, from: data)
    }

    /// This phone's id for remote play: its public keys (not tied to the person or the device).
    static var phoneID: String { TableIdentity.phoneID }
}

// MARK: Host

/// Runs on the host's phone while a story is open: publishes the story to iCloud, picks up players' moves,
/// and (for players on their own time) moves the story on when the round is complete.
@MainActor
final class CloudHost: ObservableObject {
    @Published private(set) var name: String?            // where the table is shared ("iCloud")
    @Published private(set) var lastChecked: Date?
    @Published private(set) var problem: String?
    weak var session: GameSession?

    private var iCloud: (any TableDrop)?
    private var loop: Task<Void, Never>?
    private var writeScheduled = false
    private var checking = false
    private var sharedChapters: Set<String>?        // chapters' pages already in the table's chapters
    private var madeChapters: [Int: (mark: TableChapter, file: String)] = [:]      // the pages looked at since it was shared
    private var sharedPictures: Set<String>?        // pictures already in the table's images
    private var sharedVoices: Set<String>?          // voice clips already in the table's voices
    private var voiceShareTries = FetchTries(retryAfter: 60, maxTries: .max)   // clips that couldn't be made wait a minute
    private var chapterShareTries = FetchTries(retryAfter: 60, maxTries: .max) // and so do pages that couldn't be made or written
    private var toldUnreadable = false, toldJoiner = false

    var isConnected: Bool { iCloud != nil }
    /// How often it looks for moves; iCloud's pushes usually bring them sooner.
    private let interval: UInt64 = 6_000_000_000
    private var story: String? { session?.story.id.uuidString }

    func connect(_ iCloud: any TableDrop, name: String) {
        disconnect()
        toldUnreadable = false
        toldJoiner = false
        self.iCloud = iCloud
        self.name = name
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(nanoseconds: self?.interval ?? 6_000_000_000)
            }
        }
    }

    func disconnect() {
        loop?.cancel()
        loop = nil
        sharedPictures = nil
        sharedVoices = nil
        sharedChapters = nil
        madeChapters = [:]
        chapterShareTries.reset()
        iCloud = nil
        name = nil
    }

    func checkNow() { Task { await check() } }

    func storyChanged() {
        guard iCloud != nil, !writeScheduled else { return }
        writeScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            writeScheduled = false
            await publish()
        }
    }

    private func check() async {
        guard !checking, iCloud != nil else { return }
        checking = true
        defer { checking = false }
        await pickUpMoves()
        session?.clearStaleWriting()
        await publish()
        session?.runOwnTimeRoundIfReady()
        lastChecked = Date()
    }

    /// Each joined player's newest unread private message or answer.
    private static func unread(_ players: [PartyPlayer]) -> [NudgeRules.Unread] {
        players.compactMap { p in
            guard let phone = p.deviceID else { return nil }
            let inbox = p.inbox.map { (id: $0.id, created: $0.created, answer: $0.question != nil, read: $0.read) }
            return NudgeRules.unread(phone: phone, inbox: inbox)
        }
    }

    private func publish() async {
        guard let s = session, let iCloud, let story, !s.party.players.isEmpty,      // a host alone can be joined
              let hostKey = TableIdentity.hostKey else { return }
        var claims: [String: UUID] = [:]
        for p in s.party.players { if let d = p.deviceID { claims[d] = p.id } }
        var table = SharedTable(state: s.tableState(for: nil, taken: { id in s.party.player(id)?.deviceID != nil }),
                                claims: claims, deadline: s.party.onOwnTime.isEmpty ? nil : s.party.deadline)
        table.hostKey = hostKey
        table.removed = s.party.removedPhones.isEmpty ? nil : s.party.removedPhones
        table.chapters = sharedChapters?.sorted()
        guard let data = TableCodec.encode(table) else { return }
        // Each player's own file first: a phone that reads the new turn finds its own options for it already there.
        for p in s.party.players {
            guard let phone = p.deviceID else { continue }
            let move = s.declarations[p.id] ?? s.party.ownTimeMoves[p.id.uuidString]
            let waiting = s.waitingCorrections(by: p.id)
            if let seat = TableCodec.encode(SharedSeat(player: p, move: move, choice: s.party.choice?.visible(to: p.id),
                                                       world: WorldUpdate(full: true, cards: s.worldCards(for: p.id)),
                                                       corrections: waiting.isEmpty ? nil : waiting, latest: s.ownLatestEntry(for: p))),
               let sealed = TableIdentity.sealSeat(seat, for: phone) {
                await iCloud.write("\(story)/players/\(p.id.uuidString).json", sealed)
            }
        }
        await iCloud.write("\(story)/table.json", data)
        await CloudTables.shared.sendNudges(table, story: story)
        await CloudTables.shared.sendPrivateNudges(Self.unread(s.party.players), phones: Set(claims.keys), story: story)
        await sharePictures(table.state.pictures, iCloud: iCloud, story: story, session: s)
        await shareChapters(iCloud: iCloud, story: story, session: s)
        await shareVoices(table.state.voices?.clips ?? [], iCloud: iCloud, story: story, session: s)
        problem = nil
    }

    /// Puts the voice clips the table's voices use in iCloud, one at a time, and removes ones no longer used.
    private func shareVoices(_ clips: [String], iCloud: any TableDrop, story: String, session s: GameSession) async {
        if sharedVoices == nil {
            sharedVoices = Set(await iCloud.list("\(story)/voices").map { ($0 as NSString).deletingPathExtension })
        }
        var shared = sharedVoices ?? []
        // Two at a time; a clip that can't be made is skipped for now instead of holding up the rest.
        for id in voiceShareTries.next(from: clips.filter { !shared.contains($0) }, limit: 2) {
            guard let clip = s.tableVoiceClip(id), let data = TableCodec.encode(clip) else { continue }
            await iCloud.write("\(story)/voices/\(id).json", data)
            shared.insert(id)
            voiceShareTries.done(id)
        }
        for old in shared.subtracting(clips) {
            await iCloud.remove("\(story)/voices/\(old).json")
            shared.remove(old)
        }
        sharedVoices = shared
    }

    /// Puts the table's pictures in iCloud (a few each time, so moves keep flowing) and removes old ones.
    private func sharePictures(_ pictures: [TablePicture], iCloud: any TableDrop, story: String, session s: GameSession) async {
        if sharedPictures == nil {
            sharedPictures = Set(await iCloud.list("\(story)/images").map { GameSession.pictureID($0) })
        }
        var shared = sharedPictures ?? []
        var sent = 0
        for p in pictures where !shared.contains(p.id) && sent < 3 {
            guard let jpeg = await s.tablePictureData(p.id), let data = TableCodec.encode(SharedPicture(jpeg: jpeg)) else { continue }
            await iCloud.write("\(story)/images/\(p.id).json", data)
            shared.insert(p.id)
            sent += 1
        }
        let wanted = Set(pictures.map(\.id))
        for old in shared.subtracting(wanted) {
            await iCloud.remove("\(story)/images/\(old).json")
            shared.remove(old)
        }
        sharedPictures = shared
    }

    /// Puts the finished chapters' pages in iCloud, two at a time, and removes the ones that a page made since, or a
    /// story that stepped back, has left behind. The table is written again to name them.
    private func shareChapters(iCloud: any TableDrop, story: String, session s: GameSession) async {
        var shared = sharedChapters ?? []
        if sharedChapters == nil { shared = Set(await iCloud.list("\(story)/chapters")) }
        // Everyone at the table can read them, so they say what the whole table knows.
        let cards = s.worldCards(for: nil), marks = s.chapterMarks(cards: cards)
        var made = madeChapters.filter { marks[$0.key] == $0.value.mark }
        for due in chapterShareTries.next(from: marks.keys.filter { made[$0] == nil }.sorted().map { "\($0)" }, limit: 2) {
            guard let n = Int(due), let mark = marks[n], let page = await s.tableChapter(n, cards: cards), let data = TableCodec.encode(page) else { continue }
            let file = CloudRules.chapterFile(n, data)
            if !shared.contains(file) {
                guard await iCloud.write("\(story)/chapters/\(file)", data) else { continue }
                shared.insert(file)
            }
            made[n] = (mark, file)
            chapterShareTries.done(due)
        }
        for old in CloudRules.staleChapters(shared, finished: Set(marks.keys), made: made.mapValues { $0.file }) {
            await iCloud.remove("\(story)/chapters/\(old)")
            shared.remove(old)
        }
        guard self.iCloud != nil, story == self.story else { return }         // another story was opened meanwhile
        let changed = shared != sharedChapters ?? []
        sharedChapters = shared
        madeChapters = made
        if changed { storyChanged() }
    }

    private func pickUpMoves() async {
        guard let s = session, let iCloud, let story else { return }
        let seenKey = "drop.lastMove.\(story)"
        var seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: Double] ?? [:]
        defer { UserDefaults.standard.set(seen, forKey: seenKey) }
        var held = Set<String>()                   // phones whose move to the DM waits: their later ones wait too
        var asked = Set<String>()                  // phones asked to send something again
        for name in await iCloud.list("\(story)/moves") {
            let path = "\(story)/moves/\(name)"
            guard let data = await iCloud.read(path), let opened = TableIdentity.openMove(data, path: path) else { continue }
            guard !s.closed else { return }            // the file waits for whoever opens the story next
            // Not from the phone it says: gone without a word.
            guard opened != .forged, let at = CloudRules.moveTime(name) else { await iCloud.remove(path); continue }
            if case .otherKey(let phone) = opened {
                if s.party.removedPhones.contains(phone) { await iCloud.remove(path); continue }
                if let p = s.party.players.first(where: { $0.deviceID == phone }) {
                    // Once for each move (putting the file back doesn't repeat it), and one message for them all.
                    if at > seen[phone + "|key"] ?? 0 {
                        seen[phone + "|key"] = at
                        if asked.insert(phone).inserted { s.askToSendAgain(p.id) }
                        UserDefaults.standard.set(seen, forKey: seenKey)
                    }
                } else if !toldJoiner {
                    toldJoiner = true
                    s.notice = "Someone joining sent something that didn't arrive, because the game moved to this iPhone. Ask them to choose their character again."
                }
                await iCloud.remove(path)
                continue
            }
            guard case .move(let phone, let body) = opened, let move = TableCodec.decode(SharedMove.self, body), move.phone == phone else {
                await iCloud.remove(path)
                if !toldUnreadable {
                    toldUnreadable = true
                    s.notice = "A player's phone has a different version of Adventure Together, so what it sent didn't arrive. Everyone needs the latest build."
                }
                continue
            }
            // Moves to the DM and everything else are two lines, so a waiting move never holds up a vote.
            let toDM = TableMove(move.message).map(TableMoveRules.waitsForDM) ?? false
            if toDM && held.contains(move.phone) { continue }
            let line = toDM ? move.phone : move.phone + "|table"
            // A copy of a move already taken (iCloud can still list a file for a while after it was removed, or an
            // earlier move is put back) is dropped, not taken again. Times are to the millisecond, from the name.
            if let last = seen[line] ?? seen[move.phone], at <= last { await iCloud.remove(path); continue }
            if s.applyRemoteMove(move, live: !(move.ownTime ?? false)) {
                seen[line] = at
                UserDefaults.standard.set(seen, forKey: seenKey)   // first: closed in between, it would be taken again
                await iCloud.remove(path)
            } else {
                held.insert(move.phone)            // the DM is busy: keep it, and this phone's later moves to the DM
            }
        }
    }
}

extension GameSession {
    func setTurnHours(_ hours: Int) {
        updateParty { $0.turnHours = max(1, min(hours, 168)) }
    }

    /// A player's phone sent something sealed for the phone this story was hosted on before, so it can't be opened
    /// here and is gone. It may only have been the app saying they're there, so this doesn't say a move was lost.
    func askToSendAgain(_ player: UUID) {
        let text = "The host's game moved to another iPhone, so something you sent may not have arrived. If your last move is missing, please send it again."
        let beat = PrivateBeat(text: text)
        keepParty { $0.update(player) { $0.inbox.append(beat) } }
    }

    /// A move a player made on their own phone over iCloud. Returns false when it has to wait (the DM is
    /// busy), so it's kept and tried again.
    func applyRemoteMove(_ m: SharedMove, live: Bool, floor: Int = TableWire.oldestThatPlays) -> Bool {
        if closed || outdated { return false }
        if party.removedPhones.contains(m.phone) { return true }      // the host took this phone off the table
        let mine = party.players.first { $0.deviceID == m.phone }
        if !TableWire.canPlay(m.version, floor: floor) {
            // Not used: it may be from before either phone was updated. Leaving is as true as ever.
            guard case .leave = m.message else {
                if let mine, let words = m.message.words {
                    giveBack(words, to: mine.id, "This phone needed the newest Adventure Together, so the story doesn't have this. Send it again if it still fits:")
                } else if let mine, case .characterPhoto = m.message {
                    let beat = PrivateBeat(text: "This phone needed the newest Adventure Together, so your photo didn't arrive. Please send it again.")
                    keepParty { $0.update(mine.id) { $0.inbox.append(beat) } }
                }
                phoneTooOld(mine?.id, name: m.name, live: live)
                return true
            }
        }
        switch m.message {
        case .claim(let id):
            let elsewhere = party.player(id).map { $0.deviceID != nil && $0.deviceID != m.phone } ?? false
            guard TableMoveRules.canClaim(id, party: party, heldByAnotherPhone: elsewhere), let p = party.player(id) else { return true }
            for other in party.players where other.deviceID == m.phone && other.id != id {
                keepParty { party in party.update(other.id) { pl in pl.deviceID = nil; pl.ownTime = false } }
            }
            keepParty { party in
                party.update(id) { pl in pl.deviceID = m.phone; pl.ownTime = !live }
                if !live { party.update(id) { pl in pl.present = false } }
                party.notes.append(live ? "\(p.name) is now playing live from their own phone."
                                        : "\(p.name) now plays on their own time from their phone. Their moves arrive between turns.")
            }
            if live { setPresent(id, true) } else { stopAwaiting(id) }
            presenceArrived(id)
        case .newPlayer(let name):
            let n = name.trimmingCharacters(in: .whitespaces)
            guard mine == nil, !n.isEmpty, TableMoveRules.nameTaken(n, in: party) == nil else { return true }
            let newcomer = PartyPlayer(name: n, present: live, ownTime: !live, deviceID: m.phone)
            addPlayer(newcomer)
            presenceArrived(newcomer.id)
        case .leave:
            guard let p = mine else { return true }
            if live { setPresent(p.id, false) }
            presenceDeparted(p.id, .left)
            keepParty { party in party.update(p.id) { pl in pl.deviceID = nil; pl.ownTime = false } }
        default:
            // Everything a player does at the table follows the same rules as nearby.
            // Pictures and voices go through the table's own files in iCloud instead of requests.
            guard let move = TableMove(m.message) else { break }
            return perform(TableMoveRules.action(for: move, player: mine?.id, live: live, party: party))
        }
        return true
    }

    /// When everyone on their own time has moved, or the round's time is up and someone has, the DM resolves
    /// those moves, as long as nobody is in the middle of something on this phone.
    func runOwnTimeRoundIfReady() {
        let waiting = party.onOwnTime
        guard party.isMultiplayer, !waiting.isEmpty, phase == .idle, draft.isEmpty, privateScreen == nil,
              !story.chapterComplete, !inLobby else { return }
        let moved = party.ownTimeMovers
        guard !moved.isEmpty else { return }
        let timeUp = party.deadline.map { $0 < Date() } ?? true
        guard moved.count == waiting.count || timeUp else { return }
        sendOwnTimeRound(actors: moved.map(\.id))
    }
}

// MARK: Joining from another phone

extension TableGuest {
    /// The table's reactions on options outside a vote, with this phone's own that are still on their way.
    var optionReactions: [String: [String]] {
        var all = state?.optionReactions ?? [:]
        guard let me = state?.you?.id else { return all }
        for t in waitingTaps { all = OptionReactions.adding(all, turn: t.turn, letter: t.letter, emoji: t.emoji, by: me) }
        return all
    }

    /// This player's emoji on one of a turn's options. It's sent whether or not anyone else is here.
    func reactToOption(turn: Int, letter: String, emoji: String) {
        guard let me = state?.you?.id else { return }
        // What the host's copy already shows no longer needs holding here, nor do turns that have scrolled away.
        let host = state?.optionReactions ?? [:]
        let turns = Set(state?.entries.map(\.id) ?? [])
        waitingTaps.removeAll { t in
            !turns.contains(t.turn) || (host["\(t.turn):\(t.letter)"] ?? []).contains(me.uuidString + "|" + t.emoji)
        }
        waitingTaps.append((turn: turn, letter: letter, emoji: emoji))
        send(.reactOption(turn: turn, letter: letter, emoji: emoji))
    }

    /// The recipe a player's reaction faces are drawn from, as the host sent it.
    func faceRecipe(player: String) -> FaceRecipe? { state?.faces?[player] }

    /// Reaction faces painted by older builds, still in this phone's copy of the table's pictures, are deleted.
    func removePaintedFaces(story: UUID) {
        let old = TablePictures.saved(story).filter { $0.key?.hasPrefix("face:") == true }
        guard !old.isEmpty else { return }
        TablePictures.remove(old.map(\.id), story: story)
    }
}

/// A joined phone's moves wait in its outbox until iCloud has them (Core/CloudOutbox.swift).
extension TableGuest {
    private static func outboxKey(_ story: String) -> String { "cloud.outbox.\(story)" }

    private static func savedOutbox(_ story: String) -> (box: CloudOutbox, lost: Bool) {
        CloudOutbox.load(UserDefaults.standard.data(forKey: outboxKey(story)), phone: TableCodec.phoneID)
    }

    private static func save(_ box: CloudOutbox, _ story: String) {
        if box.items.isEmpty { forgetOutbox(story) }
        else if let d = try? JSONEncoder().encode(box) { UserDefaults.standard.set(d, forKey: outboxKey(story)) }
    }

    /// This phone has no more to say at that table: nothing it would have sent stays behind.
    static func forgetOutbox(_ story: String) { UserDefaults.standard.removeObject(forKey: outboxKey(story)) }

    /// Picks up the moves still waiting from last time.
    private func loadOutbox(_ story: String) {
        let saved = Self.savedOutbox(story)
        outbox = saved.box
        outbox.dropOldChoices(now: Date())
        if saved.lost {
            saveOutbox(story)
            notice = CloudOutbox.lostNotice
        }
    }

    /// The key moves are sealed for, from a table.json only the host can have written (CloudDrop.read). None while
    /// the host's app is too old to open sealed moves: they wait here.
    func takeHostKey(_ table: SharedTable) {
        let key = table.hostKey.flatMap { TableWire.hostOpensMoves(table.state.version) && TableSeal.isHostKey($0) ? $0 : nil }
        guard key != moveKey else { return }
        if moveKey != nil { waitingToBeAdded = false }      // the host's game moved to another phone: choose a player again
        moveKey = key
        flushOutbox()
    }

    func saveOutbox(_ story: String) { Self.save(outbox, story) }

    /// Writes the waiting moves in order, each sealed for the host now. One that iCloud won't take stops the rest
    /// (so they arrive in order) and is tried again shortly, then about once a minute, and whenever the app comes back.
    /// Leaving the table doesn't stop it: what was sent, the leaving included, still goes out from the saved outbox.
    func flushOutbox() {
        guard !flushingOutbox, let iCloud, let story = cloudStory, let keyNow = moveKey, !outbox.unwritten.isEmpty else { return }
        outbox.dropOldChoices(now: Date())          // votes that waited long for a host's update are for old rounds
        saveOutbox(story)
        flushingOutbox = true
        outboxRetry?.cancel()
        outboxRetry = nil
        Task { @MainActor in
            var failed = false, key = keyNow
            while let item = (cloudStory == story ? outbox : Self.savedOutbox(story).box).unwritten.first {
                if cloudStory == story {
                    guard let now = moveKey else { break }
                    key = now
                }
                guard let sealed = TableIdentity.sealMove(item.move, path: item.path, to: key),
                      await iCloud.write(item.path, sealed) else { failed = true; break }
                // Saved after each one, so a photo doesn't stay on this phone once iCloud has it.
                if cloudStory == story {
                    outbox.markWritten(item.path, at: Date())
                    saveOutbox(story)
                } else {
                    var box = Self.savedOutbox(story).box
                    box.markWritten(item.path, at: Date())
                    Self.save(box, story)
                }
            }
            flushingOutbox = false
            guard failed, cloudStory == story else {
                outboxAttempt = 0
                flushOutbox()                       // anything sent meanwhile
                return
            }
            let wait = CloudOutbox.retryDelay(attempt: outboxAttempt)
            outboxAttempt += 1
            outboxRetry = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.flushOutbox()
            }
        }
    }
}

extension TableGuest {
    /// Goes to a story's table shared over iCloud.
    func open(_ d: any TableDrop, live: Bool, story: String) {
        stop()
        guard !TableCodec.phoneID.isEmpty else {
            status = .ended("This iPhone couldn't read its Keychain, so it can't show the host who you are. Restart the iPhone and try again.")
            return
        }
        status = .rejoining("the table")
        // Files can take a little while to reach iCloud, so keep asking for longer than nearby.
        voiceTries = FetchTries(retryAfter: 15, maxTries: 40)
        pictureTries = FetchTries(retryAfter: 15, maxTries: 40)
        chapterTries = FetchTries(retryAfter: 15, maxTries: 40)
        iCloud = d
        cloudLive = live
        if live { StayActive.shared.hold("guest") }
        let here = visit
        Task {
            let t = TableCodec.decode(SharedTable.self, await d.read("\(story)/table.json"))
            guard here == visit else { return }          // cancelled, or another table opened meanwhile
            guard let t else { status = .ended(RejoinRules.hostClosed); return }
            guard TableWire.canPlay(t.state.version) else { leaveOldHost(t, story: story, iCloud: d); return }
            takeHostKey(t)
            join(CloudTableFound(story: story, title: t.state.title))
        }
    }

    /// The host's app is too old to play with, so this phone says so and sends nothing: what waits in the outbox stays
    /// there until they've updated. Only, at a live table, that this player isn't here, so nobody waits for them (on
    /// their own time that would mean taking a break), and not while something waits: the host reads this phone's files
    /// in the order they were made, so what waits would come after a newer one and count as a copy.
    private func leaveOldHost(_ table: SharedTable, story: String, iCloud: any TableDrop) {
        let live = cloudLive
        stop()
        status = .ended(TableWire.hostTooOld)
        guard live, Self.savedOutbox(story).box.unwritten.isEmpty, table.claims[TableCodec.phoneID] != nil, TableWire.hostOpensMoves(table.state.version),
              let key = table.hostKey, TableSeal.isHostKey(key) else { return }
        let away = SharedMove(phone: TableCodec.phoneID, name: Self.savedName.isEmpty ? "Player" : Self.savedName,
                              message: .present(false), ownTime: false, version: TableWire.version)
        let path = "\(story)/moves/\(CloudRules.moveFile(phone: away.phone, at: Date()))"
        guard let body = TableCodec.encode(away), let sealed = TableIdentity.sealMove(body, path: path, to: key) else { return }
        Task { _ = await iCloud.write(path, sealed) }
    }

    func join(_ f: CloudTableFound) {
        cloudStory = f.story
        loadOutbox(f.story)
        flushOutbox()
        status = .connected
        Self.activeStory = f.story
        CloudTables.shared.guest = self
        let every: UInt64 = cloudLive ? 5_000_000_000 : 20_000_000_000
        cloudTask = Task { @MainActor [weak self] in
            if self?.cloudLive == true { self?.send(.present(true)) }
            while !Task.isCancelled {
                await self?.refreshFromCloud()
                try? await Task.sleep(nanoseconds: every)
            }
        }
    }

    func refreshFromCloud() async {
        guard let iCloud, let story = cloudStory else { return }
        let here = visit                       // changed: this phone left, and what comes back is another table's
        let tableData = await iCloud.read("\(story)/table.json")
        guard here == visit else { return }
        guard let table = TableCodec.decode(SharedTable.self, tableData) else {
            // Complete JSON that still doesn't read was written by a different build.
            if let tableData, JSON.parse(tableData) != nil { checkVersion(nil) }
            return
        }
        if table.removed?.contains(TableCodec.phoneID) == true { wasRemoved(); return }
        guard TableWire.canPlay(table.state.version) else { leaveOldHost(table, story: story, iCloud: iCloud); return }
        takeHostKey(table)
        hostAway = cloudLive && RejoinRules.hostAway(updated: table.updated, now: Date())
        var s = table.state
        let mine = table.claims[TableCodec.phoneID]
        var seatData: Data?
        if let mine, let hostKey = table.hostKey, let sealed = await iCloud.read("\(story)/players/\(mine.uuidString).json") {
            seatData = TableIdentity.openSeat(sealed, hostKey: hostKey)
        }
        guard here == visit else { return }
        if let mine, let seat = TableCodec.decode(SharedSeat.self, seatData) {
            s.you = seat.player
            s.yourMove = seat.move ?? (state?.you?.id == mine ? state?.yourMove : nil)
            if let c = seat.choice, c.turn == s.choice?.turn { s.choice = c }
            if let w = seat.world { s.world = w }
            s.corrections = seat.corrections
            s.entries = TableEntry.overlay(seat.latest, on: s.entries)
            // This phone's own choice moves still on their way stay shown on top of the host's copy.
            if outbox.forget(hostUpdated: table.updated) { saveOutbox(story) }
            if let c = s.choice { s.choice = outbox.overlay(c, by: mine) }
            waitingToBeAdded = false
        } else if state?.you != nil {
            s.you = state?.you                 // keep showing them until the host's file catches up
            s.yourMove = state?.yourMove
            s.world = nil                      // and their own world cards
            s.corrections = state?.corrections
        }
        if !cloudLive { s.busy = false }        // moves on own time are collected, never refused
        cloudChapters = table.chapters ?? []
        applyState(s, updated: table.updated)
        // The host's voices this phone doesn't have yet, two at a time. One the host hasn't put in iCloud
        // yet is tried again later, so it never holds up the others.
        for id in voiceTries.next(from: missingVoices, limit: 2) {
            let data = await iCloud.read("\(story)/voices/\(id).json")
            guard here == visit else { return }
            if let clip = TableCodec.decode(TableVoiceClip.self, data) { keepVoice(clip) }
        }
        // Fetch a few of the pictures this phone doesn't have yet.
        for id in pictureTries.next(from: missingPictures.map(\.id), limit: 3) {
            let data = await iCloud.read("\(story)/images/\(id).json")
            guard here == visit else { return }
            if let pic = TableCodec.decode(SharedPicture.self, data) { keepPicture(id, jpeg: pic.jpeg, updated: table.updated) }
        }
        // And finished chapters' pages, so they can be read while the host is away.
        for file in chapterTries.next(from: missingChapterFiles, limit: 2) {
            let data = await iCloud.read("\(story)/chapters/\(file)")
            guard here == visit else { return }
            if let c = TableCodec.decode(TableChapter.self, data) { keepChapter(c, file: file, updated: table.updated) }
        }
    }

    /// Puts a move in this phone's outbox, where it waits until iCloud has it. False when it couldn't be written.
    func sendThroughCloud(_ m: TableMessage, iCloud: any TableDrop, story: String) -> Bool {
        var move = SharedMove(phone: TableCodec.phoneID, name: Self.savedName.isEmpty ? "Player" : Self.savedName, message: m)
        move.ownTime = !cloudLive
        move.version = TableWire.version
        guard let body = TableCodec.encode(move) else { return false }
        var choice: ChoiceAction?
        if case .choice(let a) = m { choice = a }
        outbox.add(path: "\(story)/moves/\(CloudRules.moveFile(phone: move.phone, at: Date()))", move: body, choice: choice)
        saveOutbox(story)
        flushOutbox()
        switch m {
        case .choice(let a):
            // Shown at once, and kept on top of the host's copy until the host has it (CloudOutbox.overlay).
            if var c = state?.choice, let me = state?.you?.id, c.apply(a, by: me) { state?.choice = c }
        case .claim, .newPlayer:
            waitingToBeAdded = true
            if !cloudLive {
                notice = "Sent. The host's phone adds you the next time it has the story open, usually within a minute while they're playing."
            }
        case .say(let text):
            state?.yourMove = text
            if !cloudLive { notice = "Your move is in. The story moves on when everyone has moved, or when the round's time runs out." }
        case .secret:
            if !cloudLive { notice = "Your secret move is in." }
        case .ask:
            if !cloudLive { notice = "Your question is in. The answer comes to you the next time the host's phone has the story open." }
        default:
            break
        }
        if moveKey == nil {
            switch m {
            case .present, .readInbox, .choice(.writing): break             // nothing the player sent themselves
            default: notice = "This waits on your phone until the host updates Adventure Together."
            }
        }
        return true
    }
}
