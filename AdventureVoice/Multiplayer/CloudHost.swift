import Foundation

/// Playing when not in the same room, through the table's zone in iCloud (CloudDrop.swift). The host's phone
/// still runs the story. Each story's files in the zone:
///   <story id>/table.json              written by the host: the shared story and who plays from which phone
///   <story id>/players/<id>.json       written by the host: one player's record, with their private messages,
///                                      sealed so only that player's phone can open it (TableCrypto.swift)
///   <story id>/moves/<phone>-<n>.json  written by players' phones, signed, read and removed by the host
///   <story id>/images, <story id>/voices  the table's pictures and voice clips, put there by the host

struct SharedTable: Codable {
    var state: TableState
    var claims: [String: UUID]          // phone id -> player id
    var deadline: Date?
    var updated = Date()
    var hostKey: String? = nil          // the host phone's public key, to open this phone's sealed player file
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
}

struct SharedMove: Codable {
    var phone: String
    var name: String
    var message: TableMessage
    var created = Date()
    var ownTime: Bool? = nil            // the player chose to play on their own time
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
    private var sharedPictures: Set<String>?        // pictures already in the table's images
    private var sharedVoices: Set<String>?          // voice clips already in the table's voices
    private var voiceShareTries = FetchTries(retryAfter: 60, maxTries: .max)   // clips that couldn't be made wait a minute
    private var toldUnsigned = false

    var isConnected: Bool { iCloud != nil }
    /// How often it looks for moves; iCloud's pushes usually bring them sooner.
    private let interval: UInt64 = 6_000_000_000
    private var story: String? { session?.story.id.uuidString }

    func connect(_ iCloud: any TableDrop, name: String) {
        disconnect()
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
        guard let s = session, let iCloud, let story, !s.party.players.isEmpty else { return }      // a host alone can be joined
        var claims: [String: UUID] = [:]
        for p in s.party.players { if let d = p.deviceID { claims[d] = p.id } }
        var table = SharedTable(state: s.tableState(for: nil, taken: { id in s.party.player(id)?.deviceID != nil }),
                                claims: claims, deadline: s.party.onOwnTime.isEmpty ? nil : s.party.deadline)
        table.hostKey = TableIdentity.hostKey
        table.removed = s.party.removedPhones.isEmpty ? nil : s.party.removedPhones
        guard let data = TableCodec.encode(table) else { return }
        await iCloud.write("\(story)/table.json", data)
        await CloudTables.shared.sendNudges(table, story: story)
        await CloudTables.shared.sendPrivateNudges(Self.unread(s.party.players), phones: Set(claims.keys), story: story)
        for p in s.party.players {
            guard let phone = p.deviceID else { continue }
            let move = s.declarations[p.id] ?? s.party.ownTimeMoves[p.id.uuidString]
            let waiting = s.waitingCorrections(by: p.id)
            if let seat = TableCodec.encode(SharedSeat(player: p, move: move, choice: s.party.choice?.visible(to: p.id),
                                                       world: WorldUpdate(full: true, cards: s.worldCards(for: p.id)),
                                                       corrections: waiting.isEmpty ? nil : waiting)),
               let sealed = TableIdentity.seal(seat, for: phone) {
                await iCloud.write("\(story)/players/\(p.id.uuidString).json", sealed)
            }
        }
        await sharePictures(table.state.pictures, iCloud: iCloud, story: story, session: s)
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
            guard let jpeg = s.tablePictureData(p.id), let data = TableCodec.encode(SharedPicture(jpeg: jpeg)) else { continue }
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

    private func pickUpMoves() async {
        guard let s = session, let iCloud, let story else { return }
        let seenKey = "drop.lastMove.\(story)"
        var seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: Double] ?? [:]
        defer { UserDefaults.standard.set(seen, forKey: seenKey) }
        var held = Set<String>()                   // phones whose move to the DM waits: their later ones wait too
        for name in await iCloud.list("\(story)/moves") {
            let path = "\(story)/moves/\(name)"
            let data = await iCloud.read(path)
            guard let move = TableIdentity.verify(data) else {
                // Not fully synced yet, or not signed by the phone it claims to be from.
                if let data, JSON.parse(data) != nil {
                    await iCloud.remove(path)
                    if TableCodec.decode(SharedMove.self, data) != nil, !toldUnsigned {
                        toldUnsigned = true
                        s.notice = "A player's phone has an older version of Adventure Together. They need the latest build to play."
                    }
                }
                continue
            }
            // Moves to the DM and everything else are two lines, so a waiting move never holds up a vote.
            let toDM = TableMove(move.message).map(TableMoveRules.waitsForDM) ?? false
            if toDM && held.contains(move.phone) { continue }
            let line = toDM ? move.phone : move.phone + "|table"
            // A copy of a move already taken (iCloud can still list a file for a while after it was removed, or an
            // earlier move is put back) is dropped, not taken again. Times are to the millisecond, from the name.
            let at = CloudRules.moveTime(name) ?? move.created.timeIntervalSince1970
            if let last = seen[line] ?? seen[move.phone], at <= last { await iCloud.remove(path); continue }
            if s.applyRemoteMove(move, live: !(move.ownTime ?? false)) {
                seen[line] = at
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

    /// A move a player made on their own phone over iCloud. Returns false when it has to wait (the DM is
    /// busy), so it's kept and tried again.
    func applyRemoteMove(_ m: SharedMove, live: Bool) -> Bool {
        if party.removedPhones.contains(m.phone) { return true }      // the host took this phone off the table
        let mine = party.players.first { $0.deviceID == m.phone }
        switch m.message {
        case .claim(let id):
            let elsewhere = party.player(id).map { $0.deviceID != nil && $0.deviceID != m.phone } ?? false
            guard TableMoveRules.canClaim(id, party: party, heldByAnotherPhone: elsewhere), let p = party.player(id) else { return true }
            for other in party.players where other.deviceID == m.phone && other.id != id {
                updateParty { party in party.update(other.id) { pl in pl.deviceID = nil; pl.ownTime = false } }
            }
            updateParty { party in
                party.update(id) { pl in pl.deviceID = m.phone; pl.ownTime = !live }
                if !live { party.update(id) { pl in pl.present = false } }
                party.notes.append(live ? "\(p.name) is now playing live from their own phone."
                                        : "\(p.name) now plays on their own time from their phone. Their moves arrive between turns.")
            }
            if live { setPresent(id, true) }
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
            updateParty { party in party.update(p.id) { pl in pl.deviceID = nil; pl.ownTime = false } }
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
              !story.chapterComplete else { return }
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

    static func savedOutbox(_ story: String) -> CloudOutbox {
        UserDefaults.standard.data(forKey: outboxKey(story)).flatMap { try? JSONDecoder().decode(CloudOutbox.self, from: $0) }
            ?? CloudOutbox()
    }

    func saveOutbox(_ story: String) {
        if outbox.items.isEmpty { UserDefaults.standard.removeObject(forKey: Self.outboxKey(story)); return }
        if let d = try? JSONEncoder().encode(outbox) { UserDefaults.standard.set(d, forKey: Self.outboxKey(story)) }
    }

    /// Writes the waiting moves in order. One that iCloud won't take stops the rest (so they arrive in order)
    /// and is tried again shortly, then about once a minute, and whenever the app comes back.
    func flushOutbox() {
        guard !flushingOutbox, let iCloud, let story = cloudStory, !outbox.unwritten.isEmpty else { return }
        flushingOutbox = true
        outboxRetry?.cancel()
        outboxRetry = nil
        Task { @MainActor in
            var failed = false
            for item in outbox.unwritten {
                guard cloudStory == story else { break }
                if await iCloud.write(item.path, item.data) {
                    outbox.markWritten(item.path, at: Date())
                } else {
                    failed = true
                    break
                }
            }
            if cloudStory == story { saveOutbox(story) }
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
        status = .rejoining("the table")
        // Files can take a little while to reach iCloud, so keep asking for longer than nearby.
        voiceTries = FetchTries(retryAfter: 15, maxTries: 40)
        pictureTries = FetchTries(retryAfter: 15, maxTries: 40)
        iCloud = d
        cloudLive = live
        if live { StayActive.shared.hold("guest") }
        Task {
            let t = TableCodec.decode(SharedTable.self, await d.read("\(story)/table.json"))
            guard case .rejoining = status else { return }          // cancelled meanwhile
            guard let t else { status = .ended(RejoinRules.hostClosed); return }
            join(CloudTableFound(story: story, title: t.state.title))
        }
    }

    func join(_ f: CloudTableFound) {
        cloudStory = f.story
        outbox = Self.savedOutbox(f.story)
        outbox.dropOldChoices(now: Date())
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
        let tableData = await iCloud.read("\(story)/table.json")
        guard let table = TableCodec.decode(SharedTable.self, tableData) else {
            // Complete JSON that still doesn't read was written by a different build (a half-synced file isn't JSON).
            if let tableData, JSON.parse(tableData) != nil { checkVersion(nil) }
            return
        }
        if table.removed?.contains(TableCodec.phoneID) == true { wasRemoved(); return }
        hostAway = cloudLive && RejoinRules.hostAway(updated: table.updated, now: Date())
        var s = table.state
        let mine = table.claims[TableCodec.phoneID]
        var seatData: Data?
        if let mine, let hostKey = table.hostKey {
            seatData = TableIdentity.open(await iCloud.read("\(story)/players/\(mine.uuidString).json"), hostKey: hostKey)
        }
        if let mine, let seat = TableCodec.decode(SharedSeat.self, seatData) {
            s.you = seat.player
            s.yourMove = seat.move ?? (state?.you?.id == mine ? state?.yourMove : nil)
            if let c = seat.choice, c.turn == s.choice?.turn { s.choice = c }
            if let w = seat.world { s.world = w }
            s.corrections = seat.corrections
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
        applyState(s)
        // The host's voices this phone doesn't have yet, two at a time. One the host hasn't put in iCloud
        // yet is tried again later, so it never holds up the others.
        for id in voiceTries.next(from: missingVoices, limit: 2) {
            let data = await iCloud.read("\(story)/voices/\(id).json")
            if let clip = TableCodec.decode(TableVoiceClip.self, data) { keepVoice(clip) }
        }
        // Fetch a few of the pictures this phone doesn't have yet.
        for id in pictureTries.next(from: missingPictures.map(\.id), limit: 3) {
            let data = await iCloud.read("\(story)/images/\(id).json")
            if let pic = TableCodec.decode(SharedPicture.self, data) { keepPicture(id, jpeg: pic.jpeg) }
        }
    }

    func sendThroughCloud(_ m: TableMessage, iCloud: any TableDrop, story: String) {
        var move = SharedMove(phone: TableCodec.phoneID, name: Self.savedName.isEmpty ? "Player" : Self.savedName, message: m)
        move.ownTime = !cloudLive
        let file = "\(TableCodec.phoneID)-\(Int(Date().timeIntervalSince1970 * 1000)).json"
        guard let body = TableCodec.encode(move), let data = TableIdentity.sign(body) else { return }
        var choice: ChoiceAction?
        if case .choice(let a) = m { choice = a }
        outbox.add(path: "\(story)/moves/\(file)", data: data, choice: choice)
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
    }
}
