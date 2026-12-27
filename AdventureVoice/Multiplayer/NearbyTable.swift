import Foundation
import MultipeerConnectivity
import UIKit

/// Same-room play over MultipeerConnectivity. What the phones say to each other is in Core/TableWire.swift.

// MARK: Host

/// Runs on the host's phone while a story is open: lets nearby phones join and keeps them up to date.
@MainActor
final class TableHost: NSObject, ObservableObject {
    struct Request: Identifiable {
        let id = UUID()
        let peer: MCPeerID
        let answer: (Bool) -> Void
    }
    struct Phone: Identifiable {
        let peer: MCPeerID
        var playerID: UUID?
        var display = false              // the room's shared screen: no player, the table's public view only
        var id: String { peer.displayName + "\(peer.hash)" }
    }

    @Published private(set) var isOpen = false
    @Published private(set) var problem: String?
    @Published private(set) var requests: [Request] = []
    @Published private(set) var phones: [Phone] = []

    weak var session: GameSession?
    private var mc: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var pushScheduled = false
    /// Each seated phone gets a secret token, so after switching apps or a dropped connection it rejoins
    /// without the host having to let it in again.
    private var tokens: [String: UUID] = [:]
    private var rejoining: [MCPeerID: UUID] = [:]
    private var awayTimers: [UUID: Task<Void, Never>] = [:]
    private var foreground: NSObjectProtocol?
    fileprivate var toldMismatch: Set<MCPeerID> = []
    /// Phones too old for this table: let in once, only to be told so.
    fileprivate var tooOld: Set<MCPeerID> = []
    /// The world cards each phone has (id -> revision), so a state carries only the cards that changed.
    private var worldSent: [MCPeerID: [String: Int]] = [:]
    /// Each shared screen's token, so it comes straight back after a dropped connection (kept while the table is
    /// open: a screen has no seat to keep with the story).
    private var screenTokens: Set<String> = []
    private var screenTokenByPhone: [String: String] = [:]
    private var rejoiningScreens: Set<MCPeerID> = []

    override init() {
        super.init()
        foreground = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.resume() }
        }
    }

    /// iOS can stop advertising while the app is in the background; start again on the way back.
    func resume() {
        guard isOpen, let advertiser else { return }
        advertiser.stopAdvertisingPeer()
        advertiser.startAdvertisingPeer()
    }

    private func token(for id: UUID) -> String {
        if let t = tokens.first(where: { $0.value == id })?.key { return t }
        let t = UUID().uuidString + UUID().uuidString
        tokens[t] = id
        saveTokens()
        return t
    }

    /// A shared screen's token: the same one each time it's sent, made when the screen first needs one.
    private func screenToken(for phone: Phone) -> String {
        let key = phone.id
        if let t = screenTokenByPhone[key] { return t }
        let t = "screen-" + UUID().uuidString + UUID().uuidString
        screenTokenByPhone[key] = t
        screenTokens.insert(t)
        return t
    }

    /// Tokens are kept with the story, so a phone that has had a seat is let straight back in any time,
    /// even after either app was closed, until the host removes it.
    private static func tokensKey(_ story: UUID) -> String { "table.tokens.\(story.uuidString)" }

    static func savedTokens(_ story: UUID) -> [String: UUID] {
        (UserDefaults.standard.dictionary(forKey: tokensKey(story)) as? [String: String] ?? [:]).compactMapValues(UUID.init(uuidString:))
    }

    private func saveTokens() {
        guard let story = session?.story.id else { return }
        UserDefaults.standard.set(tokens.mapValues(\.uuidString), forKey: Self.tokensKey(story))
    }

    func hasPhone(_ playerID: UUID) -> Bool { phones.contains { $0.playerID == playerID } }

    /// A shared screen is at the table now (SharedScreen).
    var hasScreen: Bool { phones.contains(where: \.display) }

    /// Takes a shared screen off the table: it's told, then disconnected, and has to ask to join again.
    func removeScreen(_ phoneID: String) {
        guard let s = session, let phone = phones.first(where: { $0.id == phoneID && $0.display }) else { return }
        var state = TableWire.forDisplay(s.tableState(for: nil, taken: { _ in true }), world: nil)
        state.removed = true
        send(.state(state), to: phone.peer)
        if let i = phones.firstIndex(where: { $0.id == phoneID }) { phones[i].display = false }
        let peer = phone.peer
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.mc?.cancelConnectPeer(peer)
        }
        updateSound()
    }

    /// Takes a player's phone off the table: its token stops working and its connection is dropped.
    func remove(_ id: UUID) {
        tokens = tokens.filter { $0.value != id }
        saveTokens()
        awayTimers.removeValue(forKey: id)?.cancel()
        guard let s = session else { return }
        for i in phones.indices where phones[i].playerID == id {
            let peer = phones[i].peer
            var state = s.tableState(for: nil, taken: { _ in true })
            state.removed = true
            state.world = nil
            send(.state(state), to: peer)
            phones[i].playerID = nil
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self?.mc?.cancelConnectPeer(peer)
            }
        }
    }

    func open() {
        guard !isOpen, let s = session else { return }
        tokens = Self.savedTokens(s.story.id)
        let host = s.party.players.first?.name ?? "Host"
        let me = MCPeerID(displayName: String("\(host)'s table".prefix(60)))
        let mc = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        mc.delegate = self
        let adv = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["story": String(s.story.title.prefix(60)),
                                                                          TableWire.versionKey: String(TableWire.version)],
                                            serviceType: TableWire.service)
        adv.delegate = self
        adv.startAdvertisingPeer()
        self.mc = mc
        advertiser = adv
        isOpen = true
        problem = nil
        StayActive.shared.hold("host")
    }

    func close() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        for r in requests { r.answer(false) }
        requests = []
        mc?.disconnect()
        mc = nil
        for p in phones { if let id = p.playerID { session?.setPresent(id, false) } }
        session?.presenceTableClosed()
        phones = []
        isOpen = false
        for t in awayTimers.values { t.cancel() }
        awayTimers = [:]
        rejoining = [:]
        screenTokens = []
        screenTokenByPhone = [:]
        rejoiningScreens = []
        tooOld = []
        updateSound()
        StayActive.shared.release("host")
    }

    func answer(_ r: Request, allow: Bool) {
        guard requests.contains(where: { $0.id == r.id }) else { return }     // answered already (banner or notification)
        requests.removeAll { $0.id == r.id }
        JoinAlerts.shared.clear(r.id)
        r.answer(allow)
    }

    /// Called whenever the story changes. Sends are bunched up so a streaming reply doesn't flood the phones.
    func storyChanged() {
        updateSound()
        guard isOpen, !phones.isEmpty, !pushScheduled else { return }
        pushScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            pushScheduled = false
            pushAll()
        }
    }

    private func pushAll() {
        guard let s = session else { return }
        let names = s.tableSpeakers              // the same for every phone
        for p in phones { push(to: p, speakers: names) }
    }

    private func push(to phone: Phone, speakers: [String: String]? = nil) {
        guard let s = session else { return }
        let others = phones.filter { $0.peer != phone.peer }.compactMap(\.playerID)
        var state: TableState
        if phone.display {
            let base = s.tableState(for: nil, speakers: speakers, taken: { others.contains($0) })
            state = TableWire.forDisplay(base, world: base.world)
            state.rejoinToken = screenToken(for: phone)      // the screen's own way back, not a seat
        } else {
            state = s.tableState(for: phone.playerID, speakers: speakers, taken: { others.contains($0) })
            state.rejoinToken = phone.playerID.map { token(for: $0) }
        }
        // Only the world cards this phone doesn't have yet, or that changed, and the ones it may no longer see.
        let (world, sent) = WorldWire.update(state.world?.cards ?? [], since: worldSent[phone.peer])
        state.world = world
        worldSent[phone.peer] = sent
        send(.state(state), to: phone.peer)
    }

    private func send(_ m: TableMessage, to peer: MCPeerID) {
        guard let mc, let data = TableWire.encode(m) else { return }
        try? mc.send(data, toPeers: [peer], with: .reliable)
    }

    // MARK: Messages from phones

    private func received(_ m: TableMessage, from peer: MCPeerID) {
        if tooOld.contains(peer) {
            // Its own screen puts the words back in the box on these texts.
            switch m {
            case .say: send(.notice(TableMoveRules.busy), to: peer)
            case .secret: send(.notice(TableMoveRules.secretBusy), to: peer)
            default: break
            }
            return
        }
        guard let s = session, let i = phones.firstIndex(where: { $0.peer == peer }) else { return }
        let pid = phones[i].playerID
        func tell(_ text: String) { send(.notice(text), to: peer) }
        switch m {
        case .claim(let id):
            let elsewhere = phones.contains { $0.playerID == id && $0.peer != peer }
            if !TableMoveRules.canClaim(id, party: s.party, heldByAnotherPhone: elsewhere) {
                tell("Someone else is already playing them.")
            } else {
                phones[i].playerID = id
                phones[i].display = false
                s.setPresent(id, true)
                s.presenceArrived(id)
            }
        case .newPlayer(let name):
            let n = name.trimmingCharacters(in: .whitespaces)
            guard !n.isEmpty else { break }
            if let existing = TableMoveRules.nameTaken(n, in: s.party) {
                tell("There's already a player called \(existing.name). If that's you, pick them from the list.")
            } else {
                let p = PartyPlayer(name: n)
                s.addPlayer(p)
                phones[i].playerID = p.id
                phones[i].display = false
                s.presenceArrived(p.id)
            }
        case .leave:
            if let pid { s.setPresent(pid, false); s.presenceDeparted(pid, .left) }
            phones[i].playerID = nil
        case .display:
            // The room's shared screen: it gives up any seat and plays no one.
            if let pid { s.setPresent(pid, false); s.presenceDeparted(pid, .left) }
            phones[i].playerID = nil
            phones[i].display = true
            updateSound()
        case .wantPictures(let ids):
            // Pictures go only to a phone at the table, and only ones that phone may see: finished chapters' to a player.
            var theirs = Set(s.tablePictures(for: Array(s.entries.suffix(GameSession.tableEntryCount)), cards: s.worldCards(for: pid)).map(\.id))
            if pid != nil { theirs.formUnion(s.chapterPictures) }
            let wanted = ids.prefix(6).filter(theirs.contains)
            Task { @MainActor in
                for id in wanted {
                    guard let data = await s.tablePictureData(id) else { continue }
                    guard self.session === s, self.phones.contains(where: { $0.peer == peer && (pid == nil || $0.playerID == pid) }) else { return }
                    self.send(.picture(id: id, jpeg: data), to: peer)
                }
            }
            return
        case .wantChapter(let number):
            guard let pid else { return }
            Task { @MainActor in
                guard let c = await s.tableChapter(number, cards: s.worldCards(for: pid)), self.session === s,
                      self.phones.contains(where: { $0.peer == peer && $0.playerID == pid }) else { return }
                self.send(.chapter(c), to: peer)
            }
            return
        case .wantVoices(let ids):
            for id in ids.prefix(3) {
                if let c = s.tableVoiceClip(id) { send(.voiceClip(c), to: peer) }
            }
            return
        default:
            // Everything a player does at the table follows the same rules as over iCloud.
            guard let move = TableMove(m) else { break }
            let action = TableMoveRules.action(for: move, player: pid, live: true, party: s.party)
            if !s.perform(action) {
                tell(action.isSecret ? TableMoveRules.secretBusy : TableMoveRules.busy)
            }
            if case .tooLong = action { tell(TypedText.tooLong) }
            if case .ask = action { return }       // the answer comes later, in their private messages
        }
        push(to: phones[i])
        storyChanged()
    }

    /// A phone below the floor gets one notice and no seat. When it asks again it's turned down at once.
    fileprivate func turnDown(_ peer: MCPeerID, token: String?, answer: (Bool, MCSession?) -> Void) {
        let first = tooOld.insert(peer).inserted
        if first, let s = session {
            let id = token.flatMap { tokens[$0] }
            s.phoneTooOld(id, name: peer.displayName, live: s.party.player(id)?.ownTime != true)
        }
        answer(first, first ? mc : nil)
    }

    private func connected(_ peer: MCPeerID) {
        if tooOld.contains(peer) {
            send(.notice(TableWire.phoneTooOld), to: peer)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self?.mc?.cancelConnectPeer(peer)
            }
            return
        }
        if !phones.contains(where: { $0.peer == peer }) { phones.append(Phone(peer: peer)) }
        worldSent[peer] = nil                      // a phone (re)joining gets every card
        if rejoiningScreens.remove(peer) != nil, let i = phones.firstIndex(where: { $0.peer == peer }) {
            phones[i].display = true               // a shared screen coming back
            updateSound()
        }
        if let id = rejoining.removeValue(forKey: peer), let i = phones.firstIndex(where: { $0.peer == peer }),
           !phones.contains(where: { $0.playerID == id }) {
            phones[i].playerID = id
            awayTimers.removeValue(forKey: id)?.cancel()
            session?.setPresent(id, true)
            session?.presenceArrived(id)
        }
        session?.objectWillChange.send()
        if let p = phones.first(where: { $0.peer == peer }) { push(to: p) }
    }

    private func disconnected(_ peer: MCPeerID) {
        // Give them two minutes to come back (an app switch, a locked phone) before their character goes on autopilot.
        if let p = phones.first(where: { $0.peer == peer }), let id = p.playerID {
            awayTimers[id]?.cancel()
            awayTimers[id] = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                guard let self, !Task.isCancelled, !self.hasPhone(id) else { return }
                self.awayTimers[id] = nil
                self.session?.setPresent(id, false)
            }
        }
        phones.removeAll { $0.peer == peer }
        worldSent[peer] = nil
        updateSound()
        for r in requests where r.peer == peer { JoinAlerts.shared.clear(r.id) }
        requests.removeAll { $0.peer == peer }
        session?.objectWillChange.send()
    }
}

extension TableHost: MCNearbyServiceAdvertiserDelegate, MCSessionDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let (version, token) = TableWire.readJoinContext(context)
        Task { @MainActor in
            guard let mc = self.mc else { invitationHandler(false, nil); return }
            guard TableWire.canPlay(version) else {
                self.turnDown(peerID, token: token, answer: invitationHandler)
                return
            }
            if let token, let id = self.tokens[token] {
                self.rejoining[peerID] = id          // a phone that was already seated, coming back
                invitationHandler(true, mc)
                return
            }
            if let token, self.screenTokens.contains(token) {
                self.rejoiningScreens.insert(peerID) // a shared screen coming back
                invitationHandler(true, mc)
                return
            }
            let request = Request(peer: peerID) { ok in invitationHandler(ok, ok ? mc : nil) }
            self.requests.append(request)
            JoinAlerts.shared.post(name: peerID.displayName, request: request.id, table: self)
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        let text = error.localizedDescription
        Task { @MainActor in
            self.problem = "Other phones can't see this table: \(text). Allow Local Network for Adventure Together in iPhone Settings > Privacy & Security > Local Network, then turn this off and on."
            self.close()
        }
    }

    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            switch state {
            case .connected: self.connected(peerID)
            case .notConnected: self.disconnected(peerID)
            default: break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let m = TableWire.decode(data) else {
            // A phone on another build sent something this one can't read: tell that phone once.
            Task { @MainActor in
                guard !self.toldMismatch.contains(peerID), !self.tooOld.contains(peerID) else { return }
                self.toldMismatch.insert(peerID)
                self.send(.notice(TableWire.mismatch), to: peerID)
            }
            return
        }
        Task { @MainActor in self.received(m, from: peerID) }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

// MARK: Joining from another phone

/// Runs on a joining phone: finds tables nearby, joins one, and sends this player's moves to the host.
@MainActor
final class TableGuest: NSObject, ObservableObject {
    struct Found: Identifiable, Hashable {
        let peer: MCPeerID
        let story: String
        let version: Int?                // the host's TableWire.version (nil: from before hosts told it)
        var hostTooOld: Bool { !TableWire.canPlay(version) }
        var id: String { peer.displayName + "\(peer.hash)" }
    }
    enum Status: Equatable { case idle, browsing, asking(String), rejoining(String), connected, ended(String) }

    @Published private(set) var found: [Found] = []
    @Published var status: Status = .idle
    @Published var state: TableState?
    /// This phone's reactions on options that the host doesn't have yet (it may not be open): shown here meanwhile.
    @Published var waitingTaps: [(turn: Int, letter: String, emoji: String)] = []
    @Published private(set) var storySoFar: StorySoFar.Page?   // the Story so far page, kept from the last state that had it
    @Published private(set) var world: [WorldCard] = []  // the world as this player knows it, kept between updates
    @Published var notice: String?
    // Playing over iCloud instead (see CloudHost.swift)
    var iCloud: (any TableDrop)?
    var cloudStory: String?
    var cloudLive = false
    var cloudTask: Task<Void, Never>?
    var outbox = CloudOutbox()                                  // moves not yet in iCloud (GuestOutbox in CloudHost.swift)
    var visit = 0                                              // goes up whenever this phone leaves a table
    var moveKey: String?                                       // the host key moves are sealed for (takeHostKey); none: they wait
    var outboxRetry: Task<Void, Never>?
    var outboxAttempt = 0
    var flushingOutbox = false
    @Published var waitingToBeAdded = false
    /// This device joins as the room's shared screen (SharedScreen): no player, the table's public view only.
    @Published var asScreen = false
    var screenAsked = false
    // Coming back from a turn alert, and the joins and leaves the host tells every phone (GuestRejoin.swift)
    @Published var tableNotice: String?
    @Published var hostAway = false                       // over iCloud: the host's app has stopped updating the table
    var seenNotices: Set<UUID> = []
    var lastRejoin: RejoinLink?
    @Published var cloudTables: [CloudTableFound] = []         // tables shared with this phone over iCloud
    var pendingVoiceTakeBack = false                           // "undo that" said aloud: waits for a yes

    var usesCloud: Bool { cloudStory != nil }
    /// Party choice is for the players here live: nearby, or live over iCloud (not on their own time).
    var votesLive: Bool { cloudStory == nil || cloudLive }

    static var savedName: String {
        get { UserDefaults.standard.string(forKey: "table.myName") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "table.myName") }
    }

    private var me: MCPeerID?
    private var mc: MCSession?
    private var browser: MCNearbyServiceBrowser?
    private var host: MCPeerID?
    private var hostVersions: [MCPeerID: Int] = [:]      // as each found table tells it, kept while it's out of sight
    /// The host's name and this phone's token, to come straight back after a dropped connection.
    private var rejoin: (host: String, token: String)?
    private var rejoinDeadline: Task<Void, Never>?
    @Published private(set) var reconnecting = false
    @Published var pictureTick = 0                       // bumps when a shared picture arrives or goes
    var pictureTries = FetchTries()                       // pictures asked of the host and not in yet
    @Published var pages: [Int: TableChapter] = [:]       // the finished chapters opened here (GuestChapters.swift)
    var readingChapter: Int?                              // the one opened last: nearby, its pictures are asked for too
    var chapterOpened = Date.distantPast                  // when that was
    var chapterTries = FetchTries()                       // chapters' pages asked for and not in yet, by file name
    var cloudChapters: [String] = []                      // the pages the host has in iCloud, by file name
    var settledFor: TableMarks?                           // what the kept pictures and pages were last settled for
    let narrator = Narrator()                             // reads the story aloud on this phone
    let talk = TalkInput()                                // the mic, held replies and hands-free (GuestTalk.swift)
    @Published var draft = ""                             // the text box
    var askedAloudAfter: UUID?                            // a question asked aloud: the newest answer before it
    var voiceTries = FetchTries()                         // voice clips asked of the host and not in yet
    var lastRead: String?                                 // "chapter:entry" of the last DM turn read aloud
    private var foreground: NSObjectProtocol?
    private var lastAlerted = 0
    @Published var secretDraft = ""                       // the secret move being written
    @Published var confessDraft = ""                      // the confessional being written
    private var draftStory: UUID?                         // the story those two were written for
    private var repeats = RepeatGuard()      // a move tapped once goes once
    private var sentMoves: [(text: String, secret: Bool)] = []      // the latest few: one comes back when the host's phone refuses it
    private var toldVersion = false

    /// Tells the player once when the host's app is a different version (nil: a message this app couldn't read).
    func checkVersion(_ hostVersion: Int?) {
        guard !toldVersion, hostVersion != TableWire.version else { return }
        toldVersion = true
        if let v = hostVersion, v < TableWire.version {
            notice = usesCloud && !TableWire.hostOpensMoves(v)
                ? "The host's app is older than yours. Ask them to update it. Until then, what you send waits on this phone."
                : "The host's app is older than yours. Ask them to update to the latest build so everything works."
        } else {
            notice = "The host has a newer version of Adventure Together. Update this app to the latest build so everything works."
        }
    }

    override init() {
        super.init()
        foreground = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.cameBack() }
        }
        setUpTalk()
    }

    /// A phone already at a table, for the sample screens (LayoutGallery).
    convenience init(sample state: TableState, world: [WorldCard]) {
        self.init()
        self.state = state
        self.world = world
    }

    /// Back from another app: if the host's phone dropped meanwhile, find it again.
    private func cameBack() {
        if usesCloud { flushOutbox(); Task { await refreshFromCloud() } }
        guard status == .connected, !usesCloud, let mc else { return }
        if mc.connectedPeers.isEmpty { reconnect() }
    }

    private func reconnect() {
        guard let rejoin, let me else { return }
        reconnecting = true
        browser?.stopBrowsingForPeers()
        let b = MCNearbyServiceBrowser(peer: me, serviceType: TableWire.service)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
        rejoinDeadline?.cancel()
        rejoinDeadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000_000)
            guard let self, !Task.isCancelled, self.reconnecting else { return }
            self.reconnecting = false
            self.status = .ended("Couldn't find \(rejoin.host) again. Look for the table to rejoin.")
            self.state = nil
        }
    }

    fileprivate func foundAgain(_ peer: MCPeerID) {
        guard reconnecting, let rejoin, peer.displayName == rejoin.host, let mc, let browser else { return }
        guard TableWire.canPlay(hostVersions[peer]) else { endForVersion(TableWire.hostTooOld); return }
        host = peer
        browser.invitePeer(peer, to: mc, withContext: TableWire.joinContext(token: rejoin.token, host: hostVersions[peer]), timeout: 30)
    }

    /// This phone and the host's can't play together until one of them is updated: it stops looking and says which.
    private func endForVersion(_ why: String) {
        keepHeard(talk.takeWords())           // while the table's state still says what they were for
        talk.stop()
        narrator.stop()
        rejoin = nil
        rejoinDeadline?.cancel()
        reconnecting = false
        state = nil
        status = .ended(why)
        browser?.stopBrowsingForPeers()
        mc?.disconnect()
    }

    /// Shows a new table state, with a banner when the DM answered while this app was in the background.
    /// `updated`: when the host wrote it, over iCloud.
    func applyState(_ incoming: TableState, updated: Date? = nil) {
        // The host sends the latest 40 turns. Keep the earlier ones already here, so the story doesn't
        // shift up under the reader each time a turn is added.
        if case .ended = status { return }
        if incoming.removed == true { wasRemoved(); return }
        var s = incoming
        checkVersion(incoming.version ?? 1)
        if let old = state, old.storyID == s.storyID, old.chapter == s.chapter, let first = s.entries.first?.id {
            let earlier = old.entries.filter { $0.id < first }.map { e -> TableEntry in
                var e = e; e.options = []; e.spoken = nil; return e
            }
            s.entries = Array((earlier + s.entries).suffix(400))
            let kept = Set(s.entries.map(\.id))
            s.pictures += old.pictures.filter { p in p.entry.map { $0 < first && kept.contains($0) } ?? false }
        }
        if let t = s.rejoinToken, let h = host {
            rejoin = (h.displayName, t)
            // A screen's token only brings it back while the table stays open: it's no seat to keep.
            if let story = s.storyID, s.display != true { Self.saveSeat(story, host: h.displayName, token: t) }
        }
        if asScreen && s.display != true && !screenAsked && !usesCloud {
            screenAsked = true
            send(.display)
        }
        if let last = s.entries.last, last.dm, last.id > lastAlerted, state != nil, s.display != true {
            let body = last.text.split(separator: "\n").first.map(String.init) ?? last.text
            StayActive.alert(s.title, body, id: "table-turn", link: s.storyID.map { RejoinLink(table: $0, mode: rejoinMode).url })
        }
        lastAlerted = s.entries.last?.id ?? lastAlerted
        if let story = s.storyID, story != draftStory {           // private words were for another table's DM
            if draftStory != nil { secretDraft = ""; confessDraft = "" }
            draftStory = story
        }
        if s.storyID != state?.storyID { storySoFar = nil; world = []; forgetChapters() }    // another table's story so far and world never stay
        if let w = s.world { world = WorldWire.merge(w, into: world) }
        if let story = s.storyID, story != state?.storyID { removePaintedFaces(story: story) }
        if let p = s.storySoFar, p != storySoFar { storySoFar = p }
        settleChapters(incoming, updated: updated)
        state = s
        updateQuiet()
        showNotices(s)
        refreshActivity()
        if !usesCloud { askForPictures(); askForVoices(); askForChapter() }
        readNewTurn(s)
        readAnswerIfAsked(s)
    }

    /// The table's pictures this phone doesn't have yet.
    var missingPictures: [TablePicture] {
        guard let s = state, let story = s.storyID else { return [] }
        return s.pictures.filter { !TablePictures.has($0.id, story: story) }
    }

    func askForPictures() {
        let ids = pictureTries.next(from: (missingPictures + missingChapterPictures).map(\.id), limit: 4)
        guard !ids.isEmpty else { return }
        send(.wantPictures(Array(ids)))
    }

    /// Asks again for a picture this phone gave up on.
    func retryPicture(_ id: String) {
        pictureTries.done(id)
        pictureTick += 1                         // the stage says it's on its way again
        if !usesCloud { askForPictures() }       // over iCloud the next look fetches it
    }

    /// Keeps a picture from the host in this phone's copy of the story's pictures.
    /// `updated`: as in applyState.
    func keepPicture(_ id: String, jpeg: Data, updated: Date? = nil) {
        guard let s = state, let story = s.storyID,
              let p = s.pictures.first(where: { $0.id == id }) ?? missingChapterPictures.first(where: { $0.id == id }) else { return }
        let caption = p.entry.flatMap { e in s.entries.first { $0.id == e }?.text }.map { String($0.prefix(KeptPictures.captionLength)) }
        TablePictures.save(jpeg, for: p, caption: caption, at: updated ?? Date(), story: story)
        pictureTries.done(id)
        pictureTick += 1
        if !usesCloud { askForPictures() }
    }

    /// Looks for tables nearby, shown to the host as `name`. `remember`: it's this player's name, kept for next
    /// time (a shared screen's isn't).
    func browse(as name: String, remember: Bool = true) {
        stop()
        if remember { Self.savedName = name }
        let me = MCPeerID(displayName: String(name.prefix(60)))
        let mc = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        mc.delegate = self
        let b = MCNearbyServiceBrowser(peer: me, serviceType: TableWire.service)
        b.delegate = self
        b.startBrowsingForPeers()
        self.me = me
        self.mc = mc
        browser = b
        status = .browsing
    }

    func join(_ f: Found) {
        guard let mc, let browser, !f.hostTooOld else { return }
        host = f.peer
        status = .asking(f.peer.displayName)
        // A phone that has had a seat at this host's table comes straight in, without asking again.
        let token = Self.savedToken(forHost: f.peer.displayName)
        browser.invitePeer(f.peer, to: mc, withContext: TableWire.joinContext(token: token, host: f.version), timeout: 90)
    }

    /// From a turn alert: looks for the host's table nearby and takes this phone's seat again with its token.
    func startNearbyRejoin(host name: String, token: String) {
        browse(as: Self.savedName.isEmpty ? "Player" : Self.savedName)
        rejoin = (name, token)
        reconnecting = true
        status = .rejoining(name)
        rejoinDeadline?.cancel()
        rejoinDeadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(RejoinRules.nearbyWait * 1_000_000_000))
            guard let self, !Task.isCancelled, self.reconnecting, case .rejoining = self.status else { return }
            self.browser?.stopBrowsingForPeers()
            self.reconnecting = false
            self.status = .ended(RejoinRules.hostClosed)
        }
    }

    /// The host took this phone off the table: forget its seat and stop.
    func wasRemoved() {
        if let story = state?.storyID ?? cloudStory.flatMap(UUID.init(uuidString:)) {
            Self.forgetSeat(story)
            CloudTables.forgetZone(story)
        }
        if let cloudStory { Self.forgetOutbox(cloudStory) }
        outbox = CloudOutbox()
        cloudStory = nil
        moveKey = nil
        visit += 1
        cloudTask?.cancel()
        cloudTask = nil
        rejoin = nil
        rejoinDeadline?.cancel()
        reconnecting = false
        lastRejoin = nil
        state = nil
        world = []
        forgetChapters()
        status = .ended(RejoinRules.removed)
        browser?.stopBrowsingForPeers()
        mc?.disconnect()
    }

    /// Sends something to the host's phone. False when it couldn't go: whoever wrote it keeps their words.
    @discardableResult
    func send(_ m: TableMessage) -> Bool {
        var key: String?
        switch m {
        case .say(let t): key = RepeatGuard.key("say", player: nil, t)
        case .secret(let t): key = RepeatGuard.key("secret", player: nil, t)
        case .ask(let q, let term): key = RepeatGuard.key("ask", player: nil, q + (term ?? ""))
        default: break
        }
        let hasWords: Bool                       // then a failure is said out loud, not only for the DM's moves
        switch m {
        case .confess, .interview, .retouch, .arc, .pronounce, .correct, .choice(.add), .choice(.meanwhile), .choice(.assist): hasWords = true
        default: hasWords = key != nil
        }
        if let key, repeats.isRepeat(key) { return true }        // it's on its way already
        if let iCloud, let cloudStory {
            guard sendThroughCloud(m, iCloud: iCloud, story: cloudStory) else { return false }
        } else {
            guard let mc, let host, let data = TableWire.encode(m) else {
                if hasWords { notice = Self.unreachable }
                return false
            }
            do { try mc.send(data, toPeers: [host], with: .reliable) }
            catch { notice = Self.unreachable; return false }
        }
        if let key { repeats.note(key) }
        switch m {
        case .say(let t): sentMoves.append((t, false))
        case .secret(let t): sentMoves.append((t, true))
        default: break
        }
        sentMoves = Array(sentMoves.suffix(6))
        return true
    }

    private static let unreachable = "Couldn't reach the host's phone."

    /// Something the host's phone says. When it's that the DM was busy, the move it refused comes back to be sent
    /// again: to the text box, or to the Secret move screen.
    private func hostSays(_ text: String) {
        if text == TableWire.phoneTooOld { endForVersion(text); return }
        notice = text
        guard text == TableMoveRules.secretBusy || text == TableMoveRules.busy,
              let i = sentMoves.lastIndex(where: { $0.secret == (text == TableMoveRules.secretBusy) }) else { return }
        let last = sentMoves.remove(at: i)
        repeats = RepeatGuard()
        if last.secret {
            secretDraft = TypedText.adding(secretDraft, to: last.text)
            notice = text + " Your words are kept in Secret move."
        } else {
            draft = TypedText.adding(draft, to: last.text)
        }
    }

    /// Leaves a nearby table. Over iCloud they keep their seat, so they can come back any time.
    func leave() {
        if let story = state?.storyID { TableVoices.forget(story) }   // the host's voices stay with the table
        if !usesCloud { send(.leave) }
        else if cloudLive { send(.present(false)) }       // keeps their seat; their character goes on autopilot
        stop()
    }

    func stop() {
        visit += 1
        keepHeard(talk.takeWords())           // while the table's state still says what they were for
        cloudTask?.cancel()
        cloudTask = nil
        outboxRetry?.cancel()
        outboxRetry = nil
        iCloud = nil
        cloudStory = nil
        moveKey = nil
        cloudLive = false
        waitingToBeAdded = false
        screenAsked = false
        browser?.stopBrowsingForPeers()
        browser = nil
        mc?.disconnect()
        mc = nil
        host = nil
        found = []
        hostVersions = [:]
        state = nil
        world = []
        status = .idle
        rejoin = nil
        pictureTries = FetchTries()
        voiceTries = FetchTries()
        chapterTries = FetchTries()
        forgetChapters()
        lastRead = nil
        narrator.stop()
        talk.stop()
        sentMoves = []
        askedAloudAfter = nil
        TableVoices.purgeLeftovers()          // the host's voices stay with the table
        rejoinDeadline?.cancel()
        reconnecting = false
        lastAlerted = 0
        hostAway = false
        tableNotice = nil
        lastRejoin = nil
        Self.activeStory = nil
        TableActivityController.shared.end()
        StayActive.shared.release("guest")
    }

    fileprivate func lost(_ peer: MCPeerID) {
        found.removeAll { $0.peer == peer }
    }
}

extension TableGuest: MCNearbyServiceBrowserDelegate, MCSessionDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let story = info?["story"] ?? "", version = info?[TableWire.versionKey].flatMap { Int($0) }
        Task { @MainActor in
            self.hostVersions[peerID] = version
            let table = Found(peer: peerID, story: story, version: version)
            if let i = self.found.firstIndex(where: { $0.peer == peerID }) { self.found[i] = table } else { self.found.append(table) }
            self.foundAgain(peerID)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in self.lost(peerID) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in
            self.status = .ended("Couldn't look for tables nearby. Allow Local Network for Adventure Together in iPhone Settings > Privacy & Security.")
        }
    }

    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            guard peerID == self.host else { return }
            switch state {
            case .connected:
                self.status = .connected
                self.reconnecting = false
                self.rejoinDeadline?.cancel()
                self.browser?.stopBrowsingForPeers()
                StayActive.shared.hold("guest")
            case .notConnected:
                if self.status == .connected, self.rejoin != nil {
                    self.reconnect()               // keep the table on screen while it finds the host again
                    return
                } else if self.reconnecting {
                    // A rejoin attempt that didn't take: try again shortly while there's time left.
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        self.foundAgain(peerID)
                    }
                    return
                } else if self.status == .connected {
                    self.status = .ended("The connection to the host's phone dropped. Look for the table again to rejoin.")
                } else if case .asking = self.status {
                    self.status = .ended("The host didn't let you in, or their table closed.")
                }
                self.state = nil
            default: break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let m = TableWire.decode(data) else {
            Task { @MainActor in self.checkVersion(nil) }
            return
        }
        Task { @MainActor in
            switch m {
            case .state(let s): self.applyState(s)
            case .notice(let n): self.hostSays(n)
            case .picture(let id, let jpeg): self.keepPicture(id, jpeg: jpeg)
            case .chapter(let c): self.keepChapter(c, file: "\(c.page.chapter).json")
            case .voiceClip(let c): self.keepVoice(c)
            default: break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension GameSession {
    /// The table as another phone sees it. `you` is filled in only for that phone's own player.
    /// `speakers`: `tableSpeakers`, when it's already worked out.
    func tableState(for playerID: UUID?, speakers: [String: String]? = nil, taken: (UUID) -> Bool) -> TableState {
        let latest = latestDMTurn?.id
        let keys = party.player(playerID)?.optionKeys ?? []      // this phone's player's own options, when there are some
        let names = speakers ?? tableSpeakers
        let shown = Self.tableEntries(entries, latest: latest, keys: keys, speakers: names, story: story.id)
        let live = TurnParser.live(liveText)
        let seats = party.players.map { p in
            TableSeat(id: p.id, name: p.name, character: p.character, present: p.present || p.ownTime,
                      active: p.id == party.active?.id,
                      declared: declarations[p.id] != nil || party.ownTimeMoves[p.id.uuidString] != nil,
                      taken: p.id == party.hostID || taken(p.id), host: p.id == party.hostID, ownTime: p.ownTime)
        }
        var state = TableState(storyID: story.id, title: story.title, chapter: story.chapter, entries: shown,
                          live: live.body, busy: isBusy, seats: seats,
                          mode: party.mode, spotlight: party.spotlightID, reaction: party.reaction,
                          you: party.player(playerID),
                          yourMove: playerID.flatMap { declarations[$0] ?? party.ownTimeMoves[$0.uuidString] },
                          skipVote: party.skipVote)
        state.liveSpeech = Self.tableSpeech(live, speakers: names)
        let heard = Set((entries.compactMap(\.parsed) + [live]).flatMap { $0.speech.map(\.key) })
        state.speakers = names.filter { heard.contains($0.key) }
        let cards = worldCards(for: playerID)          // nil: what the whole table knows
        state.world = WorldUpdate(full: true, cards: cards)   // TableHost sends only the changes
        state.pictures = tablePictures(for: Array(entries.suffix(Self.tableEntryCount)), cards: cards)
        state.turn = entries.last { $0.role == .dm && $0.dmTurn != nil }?.dmTurn ?? -1
        state.chapters = tableChapters
        state.tableRules = tableRules
        state.theme = tableTheme
        let waiting = waitingCorrections(by: playerID)
        state.corrections = waiting.isEmpty ? nil : waiting
        let told = toldTexts(), withheld = withheldNames(for: cards)
        state.voices = tableVoices(for: cards, told: told, withheld: withheld, speakers: names)
        state.screenPlaysSound = SharedScreen.soundFlag(hostWants: party.screenSound, screenAtTable: phoneTable.hasScreen)
        state.pronunciations = tablePronunciations(told: told, withheld: withheld)
        state.version = TableWire.version
        state.planSpan = party.planSpan
        state.planEnds = planEnds
        state.undo = undoProposal
        state.notices = tableNotices
        state.choice = party.choice?.visible(to: playerID)
        state.yourCall = party.yourCall
        state.call = pendingCall.map { c in
            TableCall(player: c.player.id, name: c.player.name, character: c.player.character, text: c.check.text,
                      alternatives: c.check.alternatives.map { TableOption(letter: $0.letter, text: $0.text) })
        }
        let revised = entries.suffix(Self.tableEntryCount).filter(isRetouched).map(\.id)
        state.retouched = revised.isEmpty ? nil : revised
        state.outcomeEntry = latestDMTurn.flatMap { canChangeOutcome($0) ? $0.id : nil }
        state.snapFor = snapPlayer
        state.lobby = inLobby ? true : nil
        state.clock = latestDMTurn?.parsed?.clock
        state.tableMood = party.tableMood ? true : nil
        state.style = party.style
        state.styleVote = party.styleVote
        state.proposedStyle = party.proposedStyle
        state.faces = party.isMultiplayer ? faceRecipes : nil
        state.optionReactions = optionReactions.isEmpty ? nil : optionReactions
        state.reactTurn = party.isMultiplayer ? latestDMTurn.flatMap { t in
            t.parsed.map { !$0.options.isEmpty && $0.playerOptions.isEmpty } == true ? t.id : nil
        } : nil
        state.voteLimit = party.voteLimit
        state.hiddenVotes = party.hiddenVotes
        state.ceiling = party.ceiling.isEmpty ? nil : party.ceiling
        // A host phone that doesn't paint (Settings > On this phone) doesn't offer friends a Paint button that does nothing.
        state.canPaint = settings.backendKind.isAutomatic && settings.hasBackend && !phoneHoldsPictures
        state.settingUp = sessionZero.isRunning ? true : nil
        state.picturesOn = settings.autoIllustrate && settings.backendKind.isAutomatic
        state.takeBack = playerID.map { canUndo && lastMove(by: $0) != nil }
        state.mood = party.tableMood && !party.mood.isEmpty ? party.mood : nil
        if awaitingNextChapter, !turnRunning { state.crawl = chapterHighlights }
        state.reconciling = pendingReconcile?.players.map(\.id)
        if let id = playerID, let i = party.interviews[id.uuidString] {
            state.interview = i.lines.map { InterviewLine(dm: $0.dm, text: $0.dm ? LobbyRules.visible($0.text) : $0.text) }
            state.interviewThinking = interviewThinking.contains(id)
            state.arcSuggestion = i.character?.arc
        }
        let creating = party.interviews.filter { !$0.value.done }.compactMap { UUID(uuidString: $0.key) }
        state.creating = creating.isEmpty ? nil : creating
        // The Story so far page can be long, so it goes between turns rather than with every streamed word.
        if phase != .thinking && liveText.isEmpty {
            if let id = playerID {
                let mine = confessionals(by: id)
                state.confessions = mine.isEmpty ? nil : mine
            }
            state.storySoFar = StorySoFar.page(notes: StoryStore.shared.bible(for: story))
        }
        return state
    }
}
