import Foundation
import MultipeerConnectivity
import UIKit

/// Same-room play on everyone's own phone. The host's phone runs the story (and talks to Claude); other
/// phones nearby join over MultipeerConnectivity (Wi-Fi or Bluetooth, no internet or accounts needed),
/// show the story, and send their player's moves. Each phone only ever receives its own player's secrets.
enum TableWire {
    static let service = "adv-table"           // also listed under NSBonjourServices in project.yml
    /// Raise when phones on different builds could misunderstand each other. Builds before this had none (1).
    static let version = 12                    // 3: planning rounds; 4: undo with objections; 6: character photos; 7: iCloud only; 8: undo asks the players it affects; 9: Party choice, Your call, arc cards; 10: reaction faces drawn from recipes; 11: a reaction face of the player themself; 12: reactions on options outside a vote
    static let mismatch = "The phones at this table have different versions of Adventure Together. Update every phone to the latest build so nothing goes missing."

    static func encode(_ m: TableMessage) -> Data? {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        return try? e.encode(m)
    }

    static func decode(_ d: Data) -> TableMessage? {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(TableMessage.self, from: d)
    }
}

struct TableOption: Codable, Hashable { var letter: String; var text: String }

/// A check-in the story is waiting on: one player's call before their character acts.
struct TableCall: Codable, Hashable {
    var player: UUID
    var name: String
    var character: String
    var text: String
    var alternatives: [TableOption]
}

struct TableEntry: Codable, Identifiable, Hashable {
    var id: Int
    var dm: Bool
    var text: String
    var options: [TableOption] = []
    var spoken: String? = nil      // the latest DM turn with its speaker tags, for reading it aloud in each voice
    var result: ChoiceResult? = nil  // a closed Party choice, shown as its options rather than as text
}

/// A place at the table, as other phones see it.
struct TableSeat: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var character: String
    var present: Bool
    var active: Bool
    var declared: Bool
    var taken: Bool              // the host or another phone is playing them
    var host: Bool? = nil        // the table's host
    var ownTime: Bool? = nil     // playing on their own time
}

/// Everything one joined phone needs to show the table. Built separately for each phone.
struct TableState: Codable {
    var storyID: UUID?
    var title: String
    var chapter: Int
    var entries: [TableEntry]
    var live: String
    var busy: Bool
    var seats: [TableSeat]
    var mode: Party.Mode
    var spotlight: UUID?
    var reaction: ReactionBeat?
    var you: PartyPlayer?        // only this phone's own player, with their private messages
    var yourMove: String?        // encounter mode: their declared move this round
    var skipVote: SkipVote?      // an open vote to skip the current moment
    var rejoinToken: String? = nil   // lets this phone come straight back after a dropped connection
    var pictures: [TablePicture] = []  // the scene pictures and reference sheets to show
    var lore: [LoreEntry]? = nil       // the story's lore glossary (nothing from the DM Vault)
    var voices: TableVoiceSet? = nil   // the host's voices, and whether players may change them
    var pronunciations: [Pronunciation]? = nil   // the story's pronunciation guide, so every phone says names the same
    var version: Int? = nil                      // the host's TableWire.version
    var notes: String? = nil                     // the story notes without the DM Vault; sent between turns only
    var planSpan: String? = nil                  // planning round: the stretch of story time it covers
    var planEnds: Date? = nil                    // planning round: when the DM gets the plans that are in
    var undo: UndoProposal? = nil                // the host wants to step back past these players' turns
    var notices: [TableNotice]? = nil            // recent joins and leaves, shown briefly on every phone
    var removed: Bool? = nil                     // the host took this phone off the table
    var choice: PartyChoice? = nil               // an open Party choice round, as this phone may see it
    var call: TableCall? = nil                   // a check-in waiting on one player
    var yourCall: Bool? = nil                    // Your call is on (check-ins and Retouch)
    var retouched: [Int]? = nil                  // entries revised by a Retouch
    var outcomeEntry: Int? = nil                 // the entry whose outcome a Retouch can still change
    var snapFor: UUID? = nil                     // a Snap: only this player answers the latest turn
    var lobby: Bool? = nil                       // waiting in the lobby for the host to start
    var interview: [InterviewLine]? = nil        // this player's private character interview, while it runs
    var interviewThinking: Bool? = nil           // the DM is writing this player's next interview question
    var creating: [UUID]? = nil                  // players still making their character
    var arcSuggestion: ArcCard? = nil            // the arc card this player's interview suggests
    var confessions: [String]? = nil             // this player's confessionals this chapter, between turns
    var clock: String? = nil                     // a split scene's story-time countdown
    var reconciling: [UUID]? = nil               // two moves clashed: only these players answer
    var tableMood: Bool? = nil                   // the host lets players react to the DM's turns
    var mood: [String: [String]]? = nil          // this turn's emoji, by player
    var crawl: [String]? = nil                   // the chapter's Crawl, once it has ended
    var style: TableStyle? = nil                 // the table style
    var styleVote: SkipVote? = nil               // an open vote on switching to `proposedStyle`
    var proposedStyle: TableStyle? = nil
    var faces: [String: FaceRecipe]? = nil       // how each player's reaction faces are drawn, by player
    var reactTurn: Int? = nil                    // the turn whose options can be reacted to outside a vote (the whole party's options)
    var optionReactions: [String: [String]]? = nil   // emoji left on turns' options outside a vote: "<turn>:<letter>" -> "<player>|<emoji>" taps
    var voteLimit: Int? = nil                    // the host's time limit for votes, in minutes (nil: wait for everyone)
    var hiddenVotes: Bool? = nil                 // votes stay hidden until everyone has voted
    var ceiling: [String: Int]? = nil            // the host's content limits for the whole table
    var canPaint: Bool? = nil                    // the host's phone paints pictures by itself, so a player can ask for one
    var takeBack: Bool? = nil                    // this player has a move they can take back now
}

enum TableMessage: Codable {
    // host -> phone
    case state(TableState)
    case notice(String)
    case picture(id: String, jpeg: Data)
    case voiceClip(TableVoiceClip)
    // phone -> host
    case claim(UUID)
    case newPlayer(String)
    case say(String)
    case secret(String)
    case react(String)
    case skip
    case skipVote(Bool)
    case wantPictures([String])
    case wantVoices([String])
    case ask(question: String, term: String?)   // a question for the DM (or a lore look-up), answered privately
    case readInbox
    case present(Bool)
    case limits(dials: [String: Int], hardLines: String, autopilot: String)
    case objectUndo                              // don't step the story back
    case agreeUndo                               // yes, step the story back past my turn
    case characterPhoto(Data)                    // a photo (JPEG, about 1 MP) to draw this player's character from
    case characterLook(String, changed: Bool)    // how their character looks now: changed in the story, or a fix
    case choice(ChoiceAction)                    // Party choice: a vote, reaction, added option, stance or Meanwhile move
    case retouch(entry: Int, fix: String, outcome: Bool)   // "that's not what my character would do"
    case arc(ArcCard?)                           // this player's arc card (nil: skipped for now)
    case confess(String)                         // a Confessional: what their character really thinks, for the DM alone
    case interview(String)                       // an answer in their private character interview
    case mood(String)                            // an emoji on the DM's latest turn (table mood)
    case reactOption(turn: Int, letter: String, emoji: String)   // an emoji on one of a turn's options
    case proposeStyle(String)                    // a table style to vote on
    case styleVote(Bool)                         // a vote on the proposed table style
    case face(FaceRecipe?)                       // how my reaction faces are drawn; nil goes back to the automatic one
    case faceSource(ofPlayer: Bool, about: String)   // my reactions show me or my character, and how I describe myself
    case takeBack                                // take back my last move
    case wantPicture(Int)                        // please paint this turn
    case pronounce(String)                       // how my character's name is said
    case leave
}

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
        let adv = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["story": String(s.story.title.prefix(60))],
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
        guard isOpen, !phones.isEmpty, !pushScheduled else { return }
        pushScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            pushScheduled = false
            pushAll()
        }
    }

    private func pushAll() {
        for p in phones { push(to: p) }
    }

    private func push(to phone: Phone) {
        guard let s = session else { return }
        let others = phones.filter { $0.peer != phone.peer }.compactMap(\.playerID)
        var state = s.tableState(for: phone.playerID, taken: { others.contains($0) })
        state.rejoinToken = phone.playerID.map { token(for: $0) }
        send(.state(state), to: phone.peer)
    }

    private func send(_ m: TableMessage, to peer: MCPeerID) {
        guard let mc, let data = TableWire.encode(m) else { return }
        try? mc.send(data, toPeers: [peer], with: .reliable)
    }

    /// The streaming reply as the player sees it: no speaker tags, options or scene line.
    nonisolated static func liveView(_ raw: String) -> String {
        var s = raw.components(separatedBy: "[[")[0]
        if let open = s.lastIndex(of: "{"), !s[open...].contains("}") { s = String(s[..<open]) }
        return TurnParser.parse(s).body
    }

    // MARK: Messages from phones

    private func received(_ m: TableMessage, from peer: MCPeerID) {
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
                s.presenceArrived(p.id)
            }
        case .leave:
            if let pid { s.setPresent(pid, false); s.presenceDeparted(pid, .left) }
            phones[i].playerID = nil
        case .wantPictures(let ids):
            // Pictures go only to a phone at the table, and only ones this table shows.
            for id in ids.prefix(6) {
                if let data = s.tablePictureData(id) { send(.picture(id: id, jpeg: data), to: peer) }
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
                tell(action.isSecret ? "The DM is still busy. Try your secret move again in a moment." : "The DM is still busy. Try again in a moment.")
            }
            if case .ask = action { return }       // the answer comes later, in their private messages
        }
        push(to: phones[i])
        storyChanged()
    }

    private func connected(_ peer: MCPeerID) {
        if !phones.contains(where: { $0.peer == peer }) { phones.append(Phone(peer: peer)) }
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
        for r in requests where r.peer == peer { JoinAlerts.shared.clear(r.id) }
        requests.removeAll { $0.peer == peer }
        session?.objectWillChange.send()
    }
}

extension TableHost: MCNearbyServiceAdvertiserDelegate, MCSessionDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let token = context.flatMap { String(data: $0, encoding: .utf8) }
        Task { @MainActor in
            guard let mc = self.mc else { invitationHandler(false, nil); return }
            if let token, let id = self.tokens[token] {
                self.rejoining[peerID] = id          // a phone that was already seated, coming back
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
                guard !self.toldMismatch.contains(peerID) else { return }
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
        var id: String { peer.displayName + "\(peer.hash)" }
    }
    enum Status: Equatable { case idle, browsing, asking(String), rejoining(String), connected, ended(String) }

    @Published private(set) var found: [Found] = []
    @Published var status: Status = .idle
    @Published var state: TableState?
    /// This phone's reactions on options that the host doesn't have yet (it may not be open): shown here meanwhile.
    @Published var waitingTaps: [(turn: Int, letter: String, emoji: String)] = []
    @Published private(set) var notes = ""               // the story notes, kept from the last state that had them
    @Published var notice: String?
    // Playing over iCloud instead (see CloudHost.swift)
    var iCloud: CloudDrop?
    var cloudStory: String?
    var cloudLive = false
    var cloudTask: Task<Void, Never>?
    var outbox = CloudOutbox()                                  // moves not yet in iCloud (GuestOutbox in CloudHost.swift)
    var outboxRetry: Task<Void, Never>?
    var outboxAttempt = 0
    var flushingOutbox = false
    @Published var waitingToBeAdded = false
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
    /// The host's name and this phone's token, to come straight back after a dropped connection.
    private var rejoin: (host: String, token: String)?
    private var rejoinDeadline: Task<Void, Never>?
    @Published private(set) var reconnecting = false
    @Published private(set) var pictureTick = 0          // bumps when a shared picture arrives
    var pictureTries = FetchTries()                       // pictures asked of the host and not in yet
    let narrator = Narrator()                             // reads the story aloud on this phone
    let talk = TalkInput()                                // the mic, held replies and hands-free (GuestTalk.swift)
    @Published var draft = ""                             // the text box
    var askedAloudAfter: UUID?                            // a question asked aloud: the newest answer before it
    var voiceTries = FetchTries()                         // voice clips asked of the host and not in yet
    var lastRead: String?                                 // "chapter:entry" of the last DM turn read aloud
    private var foreground: NSObjectProtocol?
    private var lastAlerted = 0
    private var repeats = RepeatGuard()      // a move tapped once goes once
    private var toldVersion = false

    /// Tells the player once when the host's app is a different version (nil: a message this app couldn't read).
    func checkVersion(_ hostVersion: Int?) {
        guard !toldVersion, hostVersion != TableWire.version else { return }
        toldVersion = true
        if let v = hostVersion, v < TableWire.version {
            notice = "The host's app is older than yours. Ask them to update to the latest build so everything works."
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
        host = peer
        browser.invitePeer(peer, to: mc, withContext: Data(rejoin.token.utf8), timeout: 30)
    }

    /// Shows a new table state, with a banner when the DM answered while this app was in the background.
    func applyState(_ incoming: TableState) {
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
            if let story = s.storyID { Self.saveSeat(story, host: h.displayName, token: t) }
        }
        if let last = s.entries.last, last.dm, last.id > lastAlerted, state != nil {
            let body = last.text.split(separator: "\n").first.map(String.init) ?? last.text
            StayActive.alert(s.title, body, id: "table-turn", link: s.storyID.map { RejoinLink(table: $0, mode: rejoinMode).url })
        }
        lastAlerted = s.entries.last?.id ?? lastAlerted
        if s.storyID != state?.storyID { notes = "" }       // another table's notes never stay
        if let story = s.storyID, story != state?.storyID { removePaintedFaces(story: story) }
        if let n = s.notes, n != notes { notes = n }
        state = s
        showNotices(s)
        refreshActivity()
        if !usesCloud { askForPictures(); askForVoices() }
        readNewTurn(s)
        readAnswerIfAsked(s)
    }

    /// The table's pictures this phone doesn't have yet.
    var missingPictures: [TablePicture] {
        guard let s = state, let story = s.storyID else { return [] }
        return s.pictures.filter { !TablePictures.has($0.id, story: story) }
    }

    private func askForPictures() {
        let ids = pictureTries.next(from: missingPictures.map(\.id), limit: 4)
        guard !ids.isEmpty else { return }
        send(.wantPictures(Array(ids)))
    }

    /// Keeps a picture from the host in this phone's copy of the story's pictures.
    func keepPicture(_ id: String, jpeg: Data) {
        guard let s = state, let story = s.storyID, let p = s.pictures.first(where: { $0.id == id }) else { return }
        let caption = p.entry.flatMap { e in s.entries.first { $0.id == e }?.text }.map { String($0.prefix(160)) }
        TablePictures.save(jpeg, for: p, caption: caption, story: story)
        pictureTries.done(id)
        pictureTick += 1
        if !usesCloud { askForPictures() }
    }

    func browse(as name: String) {
        stop()
        Self.savedName = name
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
        guard let mc, let browser else { return }
        host = f.peer
        status = .asking(f.peer.displayName)
        // A phone that has had a seat at this host's table comes straight in, without asking again.
        let token = Self.savedToken(forHost: f.peer.displayName)
        browser.invitePeer(f.peer, to: mc, withContext: token.map { Data($0.utf8) }, timeout: 90)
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
        cloudTask?.cancel()
        cloudTask = nil
        rejoin = nil
        rejoinDeadline?.cancel()
        reconnecting = false
        lastRejoin = nil
        state = nil
        status = .ended(RejoinRules.removed)
        browser?.stopBrowsingForPeers()
        mc?.disconnect()
    }

    func send(_ m: TableMessage) {
        switch m {
        case .say(let t): guard repeats.allow(RepeatGuard.key("say", player: nil, t)) else { return }
        case .secret(let t): guard repeats.allow(RepeatGuard.key("secret", player: nil, t)) else { return }
        case .ask(let q, let term): guard repeats.allow(RepeatGuard.key("ask", player: nil, q + (term ?? ""))) else { return }
        default: break
        }
        if let iCloud, let cloudStory { sendThroughCloud(m, iCloud: iCloud, story: cloudStory); return }
        guard let mc, let host, let data = TableWire.encode(m) else { return }
        do { try mc.send(data, toPeers: [host], with: .reliable) }
        catch { notice = "Couldn't reach the host's phone." }
    }

    /// Leaves a nearby table. Over iCloud they keep their seat, so they can come back any time.
    func leave() {
        if let story = state?.storyID { TableVoices.forget(story) }   // the host's voices stay with the table
        if !usesCloud { send(.leave) }
        else if cloudLive { send(.present(false)) }       // keeps their seat; their character goes on autopilot
        stop()
    }

    func stop() {
        cloudTask?.cancel()
        cloudTask = nil
        outboxRetry?.cancel()
        outboxRetry = nil
        iCloud = nil
        cloudStory = nil
        cloudLive = false
        waitingToBeAdded = false
        browser?.stopBrowsingForPeers()
        browser = nil
        mc?.disconnect()
        mc = nil
        host = nil
        found = []
        state = nil
        status = .idle
        rejoin = nil
        pictureTries = FetchTries()
        voiceTries = FetchTries()
        lastRead = nil
        narrator.stop()
        talk.stop()
        talk.cancelPendingSend()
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
        let story = info?["story"] ?? ""
        Task { @MainActor in
            if !self.found.contains(where: { $0.peer == peerID }) { self.found.append(Found(peer: peerID, story: story)) }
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
            case .notice(let n): self.notice = n
            case .picture(let id, let jpeg): self.keepPicture(id, jpeg: jpeg)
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
    func tableState(for playerID: UUID?, taken: (UUID) -> Bool) -> TableState {
        let latest = latestDMTurn?.id
        let keys = party.player(playerID)?.optionKeys ?? []      // this phone's player's own options, when there are some
        let shown = entries.suffix(40).map { e in
            TableEntry(id: e.id, dm: e.role == .dm, text: e.role == .dm ? (e.parsed?.body ?? e.text) : e.text,
                       options: e.id == latest ? (e.parsed?.options(for: keys) ?? []).map { TableOption(letter: $0.letter, text: $0.text) } : [],
                       spoken: e.id == latest ? e.text : nil, result: e.result)
        }
        let seats = party.players.map { p in
            TableSeat(id: p.id, name: p.name, character: p.character, present: p.present || p.ownTime,
                      active: p.id == party.active?.id,
                      declared: declarations[p.id] != nil || party.ownTimeMoves[p.id.uuidString] != nil,
                      taken: p.id == party.hostID || taken(p.id), host: p.id == party.hostID, ownTime: p.ownTime)
        }
        var state = TableState(storyID: story.id, title: story.title, chapter: story.chapter, entries: shown,
                          live: TableHost.liveView(liveText), busy: phase == .thinking, seats: seats,
                          mode: party.mode, spotlight: party.spotlightID, reaction: party.reaction,
                          you: party.player(playerID),
                          yourMove: playerID.flatMap { declarations[$0] ?? party.ownTimeMoves[$0.uuidString] },
                          skipVote: party.skipVote)
        state.pictures = tablePictures(for: Array(entries.suffix(40)))
        state.lore = lore.isEmpty ? nil : lore
        state.voices = tableVoices
        state.pronunciations = pronunciations.isEmpty ? nil : Pronunciation.effective(pronunciations)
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
        let revised = entries.suffix(40).filter(isRetouched).map(\.id)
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
        state.canPaint = settings.backendKind.isAutomatic && settings.backend != nil
        state.takeBack = playerID.map { canUndo && lastMove(by: $0) != nil }
        state.mood = party.tableMood && !party.mood.isEmpty ? party.mood : nil
        if story.chapterComplete, phase != .thinking { state.crawl = crawlAwards }
        state.reconciling = pendingReconcile?.players.map(\.id)
        if let id = playerID, let i = party.interviews[id.uuidString] {
            state.interview = i.lines.map { InterviewLine(dm: $0.dm, text: $0.dm ? LobbyRules.visible($0.text) : $0.text) }
            state.interviewThinking = interviewThinking.contains(id)
            state.arcSuggestion = i.character?.arc
        }
        let creating = party.interviews.filter { !$0.value.done }.compactMap { UUID(uuidString: $0.key) }
        state.creating = creating.isEmpty ? nil : creating
        // The notes can be long, so they go between turns rather than with every streamed word.
        if phase != .thinking && liveText.isEmpty {
            if let id = playerID {
                let mine = confessionals(by: id)
                state.confessions = mine.isEmpty ? nil : mine
            }
            state.notes = StoryStore.playerView(of: StoryStore.shared.bible(for: story)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return state
    }
}
