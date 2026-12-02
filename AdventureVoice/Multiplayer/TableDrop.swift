import Foundation

/// A place both the host's phone and players' phones can reach, used to play when not in the same room:
/// a shared iCloud Drive folder (players on their own time) or the relay on the host's computer (live).
/// The host's phone still runs the story. Each story has its own folder inside:
///   <story id>/table.json              written by the host: the shared story and who plays from which phone
///   <story id>/players/<id>.json       written by the host: one player's record, with their private messages,
///                                      sealed so only that player's phone can open it (TableCrypto.swift)
///   <story id>/moves/<phone>-<n>.json  written by players' phones, signed, read and removed by the host
protocol TableDrop: Sendable {
    func read(_ path: String) async -> Data?
    func write(_ path: String, _ data: Data) async
    func remove(_ path: String) async
    /// Names of the .json files in a folder.
    func list(_ dir: String) async -> [String]
    /// The story folders at the top.
    func stories() async -> [String]
}

struct FolderTable: Codable {
    var state: TableState
    var claims: [String: UUID]          // phone id -> player id
    var deadline: Date?
    var updated = Date()
    var hostKey: String? = nil          // the host phone's public key, to open this phone's sealed player file
    var removed: [String]? = nil        // phones the host took off the table
}

struct FolderSeat: Codable {
    var player: PartyPlayer
    var move: String?
}

struct FolderMove: Codable {
    var phone: String
    var name: String
    var message: TableMessage
    var created = Date()
    var ownTime: Bool? = nil            // over iCloud: the player chose to play on their own time
}

struct DropFound: Identifiable, Hashable {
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

// MARK: Shared iCloud Drive folder

struct FolderDrop: TableDrop {
    let root: URL

    static func bookmark(_ url: URL) -> Data? {
        try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Opens a saved folder and starts security-scoped access to it.
    static func resolve(_ data: Data) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        return url
    }

    private func url(_ path: String) -> URL { root.appendingPathComponent(path) }

    func read(_ path: String) async -> Data? {
        let u = url(path)
        try? FileManager.default.startDownloadingUbiquitousItem(at: u)
        var out: Data?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { out = try? Data(contentsOf: $0) }
        return out
    }

    func write(_ path: String, _ data: Data) async {
        let u = url(path)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: u, options: .forReplacing, error: &err) { try? data.write(to: $0, options: .atomic) }
    }

    func remove(_ path: String) async {
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url(path), options: .forDeleting, error: &err) { try? FileManager.default.removeItem(at: $0) }
    }

    func list(_ dir: String) async -> [String] {
        let d = url(dir)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var out: [String] = []
        for u in (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [] {
            let name = u.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {          // a file iCloud hasn't downloaded yet
                try? FileManager.default.startDownloadingUbiquitousItem(at: d.appendingPathComponent(String(name.dropFirst().dropLast(7))))
            } else if name.hasSuffix(".json") {
                out.append(name)
            }
        }
        return out.sorted()
    }

    func stories() async -> [String] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .map(\.lastPathComponent)
    }
}

// MARK: Host

/// Runs on the host's phone while a story is open: publishes the story to a drop, picks up players' moves,
/// and (for players on their own time) moves the story on when the round is complete.
@MainActor
final class DropHost: ObservableObject {
    enum Kind { case folder, relay, cloud }
    let kind: Kind
    @Published private(set) var name: String?            // the folder's name, or the relay's address
    @Published private(set) var lastChecked: Date?
    @Published private(set) var problem: String?
    weak var session: GameSession?

    private var drop: TableDrop?
    private var release: (() -> Void)?
    private var loop: Task<Void, Never>?
    private var touchLoop: Task<Void, Never>?
    private var writeScheduled = false
    private var checking = false
    private var sharedPictures: Set<String>?        // pictures already in the drop's images folder
    private var sharedVoices: Set<String>?          // voice clips already in the drop's voices folder
    private var voiceShareTries = FetchTries(retryAfter: 60, maxTries: .max)   // clips that couldn't be made wait a minute
    private var toldUnsigned = false

    init(kind: Kind) { self.kind = kind }

    var isConnected: Bool { drop != nil }
    /// Live play (moves go to the DM as they come). Over iCloud each player chooses, move by move.
    private var live: Bool { kind != .folder }
    private var interval: UInt64 {
        switch kind {
        case .relay: return 2_500_000_000
        case .cloud: return 6_000_000_000          // iCloud's pushes bring moves sooner
        case .folder: return 20_000_000_000
        }
    }
    private var story: String? { session?.story.id.uuidString }

    func connect(_ drop: TableDrop, name: String, release: (() -> Void)? = nil) {
        disconnect()
        self.drop = drop
        self.name = name
        self.release = release
        if kind == .relay {
            StayActive.shared.hold("relay-host")
            // Keep the PC helper from stopping the relay while the table is open.
            if let base = (drop as? RelayDrop)?.base {
                touchLoop = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 300_000_000_000)
                        if Task.isCancelled { break }
                        await PCHelper.touch("relay", near: base)
                    }
                }
            }
        }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(nanoseconds: self?.interval ?? 20_000_000_000)
            }
        }
    }

    func disconnect() {
        loop?.cancel()
        loop = nil
        sharedPictures = nil
        sharedVoices = nil
        drop = nil
        release?()
        release = nil
        name = nil
        touchLoop?.cancel()
        touchLoop = nil
        if kind == .relay { StayActive.shared.release("relay-host") }
    }

    func checkNow() { Task { await check() } }

    func storyChanged() {
        guard drop != nil, !writeScheduled else { return }
        writeScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: kind == .relay ? 600_000_000 : kind == .cloud ? 1_500_000_000 : 2_000_000_000)
            writeScheduled = false
            await publish()
        }
    }

    private func check() async {
        guard !checking, drop != nil else { return }
        checking = true
        defer { checking = false }
        await pickUpMoves()
        await publish()
        if kind != .relay { session?.runOwnTimeRoundIfReady() }
        lastChecked = Date()
    }

    private func publish() async {
        guard let s = session, let drop, let story, !s.party.players.isEmpty else { return }      // a host alone can be joined
        var claims: [String: UUID] = [:]
        for p in s.party.players { if let d = p.deviceID { claims[d] = p.id } }
        var table = FolderTable(state: s.tableState(for: nil, taken: { id in s.party.player(id)?.deviceID != nil }),
                                claims: claims, deadline: s.party.onOwnTime.isEmpty ? nil : s.party.deadline)
        table.hostKey = TableIdentity.hostKey
        table.removed = s.party.removedPhones.isEmpty ? nil : s.party.removedPhones
        guard let data = TableCodec.encode(table) else { return }
        await drop.write("\(story)/table.json", data)
        if kind == .cloud { await CloudTables.shared.sendNudges(table, story: story) }
        for p in s.party.players {
            guard let phone = p.deviceID else { continue }
            if let seat = TableCodec.encode(FolderSeat(player: p, move: s.declarations[p.id] ?? s.party.ownTimeMoves[p.id.uuidString])),
               let sealed = TableIdentity.seal(seat, for: phone) {
                await drop.write("\(story)/players/\(p.id.uuidString).json", sealed)
            }
        }
        await sharePictures(table.state.pictures, drop: drop, story: story, session: s)
        await shareVoices(table.state.voices?.clips ?? [], drop: drop, story: story, session: s)
        problem = nil
    }

    /// Puts the voice clips the table's voices use in the drop, one at a time, and removes ones no longer used.
    private func shareVoices(_ clips: [String], drop: TableDrop, story: String, session s: GameSession) async {
        if sharedVoices == nil {
            sharedVoices = Set(await drop.list("\(story)/voices").map { ($0 as NSString).deletingPathExtension })
        }
        var shared = sharedVoices ?? []
        // Two at a time; a clip that can't be made is skipped for now instead of holding up the rest.
        for id in voiceShareTries.next(from: clips.filter { !shared.contains($0) }, limit: 2) {
            guard let clip = s.tableVoiceClip(id), let data = TableCodec.encode(clip) else { continue }
            await drop.write("\(story)/voices/\(id).json", data)
            shared.insert(id)
            voiceShareTries.done(id)
        }
        for old in shared.subtracting(clips) {
            await drop.remove("\(story)/voices/\(old).json")
            shared.remove(old)
        }
        sharedVoices = shared
    }

    /// Puts the table's pictures in the drop (a few each time, so moves keep flowing) and removes old ones.
    private func sharePictures(_ pictures: [TablePicture], drop: TableDrop, story: String, session s: GameSession) async {
        if sharedPictures == nil {
            sharedPictures = Set(await drop.list("\(story)/images").map { GameSession.pictureID($0) })
        }
        var shared = sharedPictures ?? []
        var sent = 0
        for p in pictures where !shared.contains(p.id) && sent < 3 {
            guard let jpeg = s.tablePictureData(p.id), let data = TableCodec.encode(FolderPicture(jpeg: jpeg)) else { continue }
            await drop.write("\(story)/images/\(p.id).json", data)
            shared.insert(p.id)
            sent += 1
        }
        let wanted = Set(pictures.map(\.id))
        for old in shared.subtracting(wanted) {
            await drop.remove("\(story)/images/\(old).json")
            shared.remove(old)
        }
        sharedPictures = shared
    }

    private func pickUpMoves() async {
        guard let s = session, let drop, let story else { return }
        let seenKey = "drop.lastMove.\(story)"
        var seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: Double] ?? [:]
        defer { UserDefaults.standard.set(seen, forKey: seenKey) }
        for name in await drop.list("\(story)/moves") {
            let path = "\(story)/moves/\(name)"
            let data = await drop.read(path)
            guard let move = TableIdentity.verify(data) else {
                // Not fully synced yet, or not signed by the phone it claims to be from.
                if let data, JSON.parse(data) != nil {
                    await drop.remove(path)
                    if TableCodec.decode(FolderMove.self, data) != nil, !toldUnsigned {
                        toldUnsigned = true
                        s.notice = "A player's phone has an older version of Adventure Together. They need the latest build to play."
                    }
                }
                continue
            }
            // A copy of an earlier move put back in the folder is ignored.
            let at = move.created.timeIntervalSince1970
            if let last = seen[move.phone], at < last { await drop.remove(path); continue }
            let moveLive = kind == .cloud ? !(move.ownTime ?? false) : live
            if s.applyRemoteMove(move, live: moveLive) {
                seen[move.phone] = at
                await drop.remove(path)
            } else { break }                       // the DM is busy: keep this and later moves, in order, for next time
        }
    }
}

extension GameSession {
    func setFolder(_ bookmark: Data?) {
        updateParty { $0.folderBookmark = bookmark }
    }

    func setTurnHours(_ hours: Int) {
        updateParty { $0.turnHours = max(1, min(hours, 168)) }
    }

    /// Starts sharing this story through a folder the host just picked.
    func useFolder(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() || FileManager.default.isReadableFile(atPath: url.path),
              let data = FolderDrop.bookmark(url) else {
            notice = "Couldn't use that folder. Pick a folder in iCloud Drive."
            return
        }
        setFolder(data)
        folder.connect(FolderDrop(root: url), name: url.lastPathComponent) { url.stopAccessingSecurityScopedResource() }
    }

    func forgetFolder() {
        folder.disconnect()
        setFolder(nil)
    }

    /// Picks the saved folder (and relay) back up when the story opens.
    func resumeDrops() {
        // Seats taken before moves were signed are freed once, so their players claim them again from the new build.
        if party.players.contains(where: { $0.deviceID.map { !TableIdentity.isSigned($0) } ?? false }) {
            updateParty { party in
                for p in party.players where p.deviceID.map({ !TableIdentity.isSigned($0) }) ?? false {
                    party.update(p.id) { $0.deviceID = nil }
                }
            }
            notice = "Players on their own phones over the folder or relay pick their character again once they have the latest build."
        }
        if !folder.isConnected, let data = party.folderBookmark, let url = FolderDrop.resolve(data) {
            folder.connect(FolderDrop(root: url), name: url.lastPathComponent) { url.stopAccessingSecurityScopedResource() }
        }
        resumeRelay()
        resumeCloud()
    }

    func closeDrops() {
        folder.disconnect()
        relay.disconnect()
        cloud.disconnect()
    }

    /// A move a player made on their own phone, through the folder or the relay. Returns false when it has to
    /// wait (the DM is busy), so it's kept and tried again.
    func applyRemoteMove(_ m: FolderMove, live: Bool) -> Bool {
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
            // Pictures and voices go through the drop's own folders instead of requests.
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
    static var savedFolder: Data? {
        get { UserDefaults.standard.data(forKey: "table.folderBookmark") }
        set { UserDefaults.standard.set(newValue, forKey: "table.folderBookmark") }
    }

    /// Looks for stories in a shared folder the player picked (or the one picked last time).
    func openFolder(_ picked: URL? = nil, rejoining story: String? = nil) {
        var url = picked
        if let picked {
            _ = picked.startAccessingSecurityScopedResource()
            Self.savedFolder = FolderDrop.bookmark(picked)
        } else if let data = Self.savedFolder {
            url = FolderDrop.resolve(data)
        }
        guard let url else { return }
        open(FolderDrop(root: url), live: false, rejoining: story) { url.stopAccessingSecurityScopedResource() }
    }

    /// Lists the stories in a drop. `rejoining`: a story to go straight back into (from a turn alert).
    func open(_ d: TableDrop, live: Bool, rejoining: String? = nil, release: (() -> Void)? = nil) {
        stop()
        if rejoining != nil { status = .rejoining("the table") }
        // Through a shared folder files can take minutes to sync, so keep asking for longer than nearby.
        voiceTries = FetchTries(retryAfter: 15, maxTries: 40)
        pictureTries = FetchTries(retryAfter: 15, maxTries: 40)
        drop = d
        dropLive = live
        dropRelease = release
        if live { StayActive.shared.hold("guest") }
        Task {
            var found: [DropFound] = []
            for story in await d.stories() {
                let data = await d.read("\(story)/table.json")
                if let t = TableCodec.decode(FolderTable.self, data) {
                    found.append(DropFound(story: story, title: t.state.title))
                }
            }
            dropTables = found
            if let rejoining {
                guard case .rejoining = status else { return }          // cancelled meanwhile
                if let f = found.first(where: { $0.story == rejoining }) { join(f) }
                else {
                    status = .ended(live ? RejoinRules.hostClosed
                                         : "That story isn't in the shared folder on this phone yet. Give iCloud a minute and try again.")
                }
                return
            }
            if found.isEmpty {
                notice = live
                    ? "No stories on the host's relay yet. The host opens the story with the relay switched on. Check the address and table code too."
                    : "No stories in that folder yet. The host picks the same folder in Table > Over days, with the story open. If they just did, give iCloud a minute and try again."
            }
        }
    }

    func join(_ f: DropFound) {
        dropStory = f.story
        status = .connected
        Self.activeStory = f.story
        let cloud = drop is CloudDrop
        if cloud { CloudTables.shared.guest = self }
        let every: UInt64 = cloud ? (dropLive ? 5_000_000_000 : 20_000_000_000) : (dropLive ? 2_500_000_000 : 10_000_000_000)
        dropTask = Task { @MainActor [weak self] in
            if self?.dropLive == true { self?.send(.present(true)) }
            while !Task.isCancelled {
                await self?.refreshFromDrop()
                try? await Task.sleep(nanoseconds: every)
            }
        }
    }

    func refreshFromDrop() async {
        guard let drop, let story = dropStory else { return }
        let tableData = await drop.read("\(story)/table.json")
        guard let table = TableCodec.decode(FolderTable.self, tableData) else {
            // Complete JSON that still doesn't read was written by a different build (a half-synced file isn't JSON).
            if let tableData, JSON.parse(tableData) != nil { checkVersion(nil) }
            return
        }
        if table.removed?.contains(TableCodec.phoneID) == true { wasRemoved(); return }
        hostAway = dropLive && RejoinRules.hostAway(updated: table.updated, now: Date())
        var s = table.state
        let mine = table.claims[TableCodec.phoneID]
        var seatData: Data?
        if let mine, let hostKey = table.hostKey {
            seatData = TableIdentity.open(await drop.read("\(story)/players/\(mine.uuidString).json"), hostKey: hostKey)
        }
        if let mine, let seat = TableCodec.decode(FolderSeat.self, seatData) {
            s.you = seat.player
            s.yourMove = seat.move ?? (state?.you?.id == mine ? state?.yourMove : nil)
            waitingToBeAdded = false
        } else if state?.you != nil {
            s.you = state?.you                 // keep showing them until the host's file catches up
            s.yourMove = state?.yourMove
        }
        if !dropLive { s.busy = false }        // moves on own time are collected, never refused
        applyState(s)
        // The host's voices this phone doesn't have yet, two at a time. One the host hasn't put in the drop
        // yet is tried again later, so it never holds up the others.
        for id in voiceTries.next(from: missingVoices, limit: 2) {
            let data = await drop.read("\(story)/voices/\(id).json")
            if let clip = TableCodec.decode(TableVoiceClip.self, data) { keepVoice(clip) }
        }
        // Fetch a few of the pictures this phone doesn't have yet.
        for id in pictureTries.next(from: missingPictures.map(\.id), limit: 3) {
            let data = await drop.read("\(story)/images/\(id).json")
            if let pic = TableCodec.decode(FolderPicture.self, data) { keepPicture(id, jpeg: pic.jpeg) }
        }
    }

    func sendThroughDrop(_ m: TableMessage, drop: TableDrop, story: String) {
        var move = FolderMove(phone: TableCodec.phoneID, name: Self.savedName.isEmpty ? "Player" : Self.savedName, message: m)
        if drop is CloudDrop { move.ownTime = !dropLive }
        let file = "\(TableCodec.phoneID)-\(Int(Date().timeIntervalSince1970 * 1000)).json"
        guard let body = TableCodec.encode(move), let data = TableIdentity.sign(body) else { return }
        Task { await drop.write("\(story)/moves/\(file)", data) }
        switch m {
        case .claim, .newPlayer:
            waitingToBeAdded = true
            if !dropLive {
                notice = "Sent. The host's phone adds you the next time it has the story open, usually within a minute while they're playing."
            }
        case .say(let text):
            state?.yourMove = text
            if !dropLive { notice = "Your move is in. The story moves on when everyone has moved, or when the round's time runs out." }
        case .secret:
            if !dropLive { notice = "Your secret move is in." }
        case .ask:
            if !dropLive { notice = "Your question is in. The answer comes to you the next time the host's phone has the story open." }
        default:
            break
        }
    }
}
