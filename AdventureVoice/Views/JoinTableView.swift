import SwiftUI

/// On a friend's phone: find a story table nearby, pick who you play, and play along.
struct JoinTableView: View {
    /// From a join link: look nearby, accept an iCloud invite, or (from a turn notice) go straight back to this phone's seat.
    var invite: Invite? = nil
    @StateObject private var guest = TableGuest()
    @Environment(\.dismiss) private var dismiss
    @State private var name = TableGuest.savedName
    @State private var choosingCloud: String?          // an iCloud table picked, before choosing live or own time
    @State private var pasted = ""                     // "Paste a link"
    @State private var openingLink = false             // asking iCloud about an invite
    @State private var linkProblem: String?
    @AppStorage("table.joinAsScreen") private var joinAsScreen = false   // this device is the room's shared screen

    var body: some View {
        NavigationStack {
            Group {
                switch guest.status {
                case .connected:
                    if let state = guest.state {
                        if guest.asScreen && !guest.usesCloud {
                            // The shared screen: no player to pick, just the story for the room.
                            if state.display == true {
                                let shown = ThemeChoice.sharedScreen(state.theme)
                                SharedScreenView(guest: guest, state: state)
                                    .themed(shown.theme)                  // the table's theme: the screen has no player
                                    .environment(\.colorScheme, shown.dark ? .dark : .light)
                            }
                            else { ProgressView("Setting up the shared screen...") }
                        } else if state.you == nil && guest.waitingToBeAdded {
                            VStack(spacing: 12) {
                                ProgressView()
                                Text("Waiting for the host's phone to add you. It does this the next time it has the story open.")
                                    .multilineTextAlignment(.center)
                            }
                            .padding()
                        } else if state.you == nil { SeatPicker(guest: guest, state: state, name: name) }
                        else { GuestPlayView(guest: guest, state: state).storyThemed(story: state.storyID, table: state.theme) }
                    } else {
                        ProgressView(guest.usesCloud ? "Reading the table from iCloud..." : "Joining...")
                    }
                case .asking(let host):
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Waiting for \(host) to let you in...")
                        Button("Cancel") { guest.stop() }
                    }
                case .rejoining(let table):
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Going back to your seat at \(table)...").multilineTextAlignment(.center)
                        Button("Cancel") { guest.stop() }
                    }
                    .padding()
                case .ended(let why):
                    VStack(spacing: 12) {
                        Text(why).multilineTextAlignment(.center)
                        if let again = guest.lastRejoin {
                            Button("Try again") { guest.rejoinTable(again) }.pill(prominent: true)
                            Button("Look for other tables") { guest.stop() }
                        } else {
                            Button("Look again") { guest.stop() }.pill(prominent: true)
                        }
                    }
                    .padding()
                case .idle, .browsing:
                    finder
                }
            }
            .safeAreaInset(edge: .top) { tableBanner }
            .navigationTitle(guest.state?.title ?? "Join a friend's game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(guest.status == .connected ? "Leave" : "Close") { guest.leave(); dismiss() }
                }
            }
        }
        // On the root (WindowHost): the screens inside come and go with the connection.
        // At the table, notices show in the status strip; before that (finding a game), as an alert.
        .alert("From the host", isPresented: Binding(get: { guest.notice != nil && !atTable }, set: { if !$0 { guest.notice = nil } })) {
            Button("OK") { guest.notice = nil }
        } message: { Text(guest.notice ?? "") }
        .confirmationDialog("How will you play?", isPresented: Binding(get: { choosingCloud != nil }, set: { if !$0 { choosingCloud = nil } }),
                            titleVisibility: .visible) {
            Button("Live, with the others") { openCloud(ownTime: false) }
            Button("On my own time") { openCloud(ownTime: true) }
            Button("Cancel", role: .cancel) { choosingCloud = nil }
        } message: {
            Text("Live, your moves go to the story as you make them. On your own time, they're collected and the story moves on when everyone has moved.")
        }
        .onDisappear { guest.leave() }
        .onAppear { guest.asScreen = joinAsScreen; findAutomatically() }
        // A link opened while this screen was already open (a turn alert tapped, an iCloud invite accepted).
        .onChange(of: invite) { _, new in
            if let new { follow(new.target) }
        }
    }

    /// Playing at a table, where the status strip shows notices.
    private var atTable: Bool { guest.status == .connected && guest.state?.you != nil }

    /// One "Find a game" screen: it looks nearby by itself, or follows the link it was opened with.
    private func findAutomatically() {
        if let target = invite?.target, target != .nearby, guest.status == .idle { follow(target); return }
        lookNearby()
    }

    private func lookNearby() {
        if joinAsScreen {
            guard guest.status == .idle else { return }
            guest.browse(as: Self.screenName, remember: false)
            return
        }
        let n = name.trimmingCharacters(in: .whitespaces)
        guard guest.status == .idle, !n.isEmpty else { return }
        TableGuest.savedName = n
        guest.browse(as: n)
    }

    /// What the host sees asking to join, for a shared screen.
    static let screenName = "Shared screen"

    /// Switching between joining as a player and as the shared screen starts the search again under the right name.
    private func setJoinAsScreen(_ on: Bool) {
        joinAsScreen = on
        guest.asScreen = on
        guest.stop()
        lookNearby()
    }

    /// Joins and leaves at the table, and a word when the host's app isn't open over iCloud.
    @ViewBuilder private var tableBanner: some View {
        if guest.status == .connected, guest.hostAway || guest.tableNotice != nil {
            VStack(spacing: 4) {
                if let n = guest.tableNotice {
                    Label(n, systemImage: "person.2").font(.subheadline)
                }
                if guest.hostAway {
                    Label("\(RejoinRules.hostClosed) Your moves wait until it is.", systemImage: "moon.zzz")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(.thinMaterial)
            .accessibilityElement(children: .combine)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.default, value: guest.tableNotice)
        }
    }

    /// In the order a player thinks: their name, tables nearby (already searching), then an iCloud invite.
    private var finder: some View {
        Form {
            Section {
                Toggle("Join as the shared screen", isOn: Binding(get: { joinAsScreen }, set: setJoinAsScreen))
            } footer: {
                Text(joinAsScreen
                     ? "This device shows the story to the whole room, on its own or mirrored to a TV with AirPlay. Nobody plays on it and nothing private shows here; everyone plays on their own phone."
                     : "For an iPad or iPhone that shows the story to the whole room, with no character of its own.")
            }
            if !joinAsScreen {
                Section {
                    TextField("Your name", text: $name)
                        .onSubmit { findAutomatically() }
                } footer: {
                    Text("Friends at the table see this name.")
                }
            }
            Section {
                if guest.status == .browsing {
                    if guest.found.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Looking for tables nearby...").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(guest.found) { f in
                        Button { guest.join(f) } label: {
                            VStack(alignment: .leading) {
                                Text(f.peer.displayName).font(.headline)
                                if !f.story.isEmpty { Text(f.story).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                } else if joinAsScreen {
                    Button("Look for tables nearby") { lookNearby() }
                } else {
                    Button("Look for tables nearby") { guest.browse(as: name.trimmingCharacters(in: .whitespaces)) }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Tables nearby")
            } footer: {
                Text(guest.status == .browsing && guest.found.isEmpty
                     ? "The host opens their story, taps Invite, then Let phones nearby join. Not showing up? On both phones, check Wi-Fi and Bluetooth are on, and iPhone Settings > Privacy & Security > Local Network > Adventure Together."
                     : "The host opens their story, taps Invite, then Let phones nearby join.")
            }
            if !joinAsScreen { inviteSection }
        }
    }

    /// An invite link or a table shared over iCloud. A shared screen joins only in the same room, so it has none.
    private var inviteSection: some View {
        Section {
            TextField("Paste a link", text: $pasted)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .onSubmit(openPasted)
            Button(openingLink ? "Opening..." : "Open link", systemImage: "link") { openPasted() }
                .disabled(openingLink || pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let linkProblem { Text(linkProblem).font(.caption).foregroundStyle(.theme(.alert)) }
            Button("Tables shared with me", systemImage: "icloud") { guest.findCloudTables() }
            ForEach(guest.cloudTables) { f in
                Button(f.title) { choosingCloud = f.story }
            }
        } header: {
            Text("Have an invite link?")
        } footer: {
            Text("Tap the host's invite link on this iPhone, or paste it here; the table opens by itself. Your phone tells you when the story needs you, even with the app closed.")
        }
    }

    /// Where a join link leads: tables nearby, an iCloud invite to accept, or back to this phone's seat.
    private func follow(_ target: JoinTarget) {
        linkProblem = nil
        if case .rejoin = target {} else { PhoneStats.used(.linkJoin) }     // an invite, not a way back to a seat
        if target != .nearby, joinAsScreen {
            // A seat to go back to, or an iCloud invite, is a player's: a shared screen joins nearby only.
            joinAsScreen = false
            guest.asScreen = false
        }
        switch target {
        case .nearby:
            if guest.status == .idle { lookNearby() }
        case .rejoin(let link):
            guest.rejoinTable(link)
        case .cloud(let cloudInvite):
            // Once accepted, iCloud's table opens through its rejoin link (see CloudTables.accept).
            openingLink = true
            Task {
                linkProblem = await CloudTables.shared.open(cloudInvite)
                openingLink = false
            }
        }
    }

    /// "Paste a link": the link on its own or the whole message it came in.
    private func openPasted() {
        guard let target = JoinLink.parse(pasted: pasted, address: .current) else {
            linkProblem = "That isn't an Adventure Together invite link."
            return
        }
        pasted = ""
        follow(target)
        if target == .nearby && guest.status == .idle {
            linkProblem = "Type your name above to look for the host's table nearby."
        }
    }

    private func openCloud(ownTime: Bool) {
        guard let id = choosingCloud.flatMap(UUID.init(uuidString:)) else { return }
        choosingCloud = nil
        TableGuest.cloudOwnTime = ownTime
        guest.rejoinTable(RejoinLink(table: id, mode: .cloud))
    }
}

/// "Who are you playing?"
private struct SeatPicker: View {
    @ObservedObject var guest: TableGuest
    let state: TableState
    @State var name: String

    var body: some View {
        List {
            Section("Who are you playing?") {
                ForEach(state.seats.filter { !$0.taken }) { seat in
                    Button {
                        guest.send(.claim(seat.id))
                    } label: {
                        VStack(alignment: .leading) {
                            Text(seat.name).font(.headline)
                            if !seat.character.isEmpty { Text(seat.character).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                // Coming from an invite link, the name may not have been asked yet.
                if TableGuest.savedName.isEmpty { TextField("Your name", text: $name) }
                Button("I'm new: join as \(name)", systemImage: "person.badge.plus") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    TableGuest.savedName = n
                    guest.send(.newPlayer(n))
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

/// The story on a joined phone: the shared text, this player's options and moves, and their private messages.
private struct GuestPlayView: View {
    @ObservedObject var guest: TableGuest
    let state: TableState
    @ObservedObject private var talk: TalkInput
    @State private var showInbox = false
    @State private var showSecret = false
    @State private var showPlayers = false
    @State private var showRules = false
    @State private var showTableRules = false
    @State private var showTheme = false
    @State private var showMyCharacter = false
    @State private var confirmTakeBack = false
    @Environment(\.windows) private var windows
    @State private var showCommands = false
    @AccessibilityFocusState private var focusedTurn: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showPictures = false
    @State private var asking: AskRequest?
    @State private var showVoices = false
    @State private var showGuide = false
    @State private var showStorySoFar = false
    @State private var statsAsked = false
    @State private var loreShown: PlayView.LoreLink?
    @State private var atBottom = true
    @State private var followingTurn = false       // a turn started streaming while the reader was at the latest
    @State private var lastWhenLeft = 0
    @State private var lastSeen: Int?          // the last entry they saw, for "new since you last looked"
    @FocusState private var typing: Bool
    @State private var showSettings = false
    @State private var showArc = false
    @State private var showConfess = false
    @State private var arcSent = false           // answered the arc card offer; the table's copy follows shortly
    @State private var retouching: RetouchTarget?
    @EnvironmentObject private var settings: AppSettings

    private var me: PartyPlayer? { state.you }
    private var seatNames: [UUID: String] { Dictionary(state.seats.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) }
    private var myCharacter: String { me.map { $0.character.isEmpty ? $0.name : $0.character } ?? "your character" }
    struct RetouchTarget: Identifiable { let id: Int }
    /// Their character is made and they haven't seen the arc card yet.
    private var offerArc: Bool { me.map { !$0.character.isEmpty && !$0.arcOffered && $0.arc == nil } ?? false }

    init(guest: TableGuest, state: TableState) {
        self._guest = ObservedObject(wrappedValue: guest)
        self.state = state
        self._talk = ObservedObject(wrappedValue: guest.talk)
    }

    var body: some View {
        VStack(spacing: 0) {
            TableDownloadsBar(guest: guest)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if state.lobby == true {
                            LobbyCard(players: state.seats.map { (name: $0.name, here: $0.present, ownPhone: $0.taken && $0.host != true) })
                        }
                        ForEach(state.entries) { e in
                            if let seen = lastSeen, e.id == seen + 1 {
                                Label("New since you last looked", systemImage: "sparkles")
                                    .font(.caption).foregroundStyle(.theme(.accent))
                                    .frame(maxWidth: .infinity)
                                    .id("new")
                            }
                            if e.dm {
                                VStack(alignment: .leading, spacing: 8) {
                                    if let url = pictureURL(for: e.id) {
                                        StoredImage(url: url, fit: true, viewable: true, description: "Picture of this scene").frame(height: 240)
                                    }
                                    ReadingText(text: e.text, links: WorldWire.nameLinks(guest.world), narrator: guest.narrator,
                                                active: e.id == state.entries.last(where: \.dm)?.id)
                                        // Exempt from row actions (RowActionRulesTests): the visible TurnActionsMenu carries the same actions.
                                        .contextMenu {
                                            Button("Ask about this", systemImage: "questionmark.bubble") { asking = AskRequest(about: e.text) }
                                            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = e.text }
                                            if state.canPaint == true, pictureURL(for: e.id) == nil {
                                                Button("Ask for a picture", systemImage: "paintbrush") { guest.send(.wantPicture(e.id)) }
                                            }
                                            if state.yourCall == true, me != nil {
                                                Button("That's not what \(myCharacter) would do", systemImage: "pencil.line") {
                                                    retouching = RetouchTarget(id: e.id)
                                                }
                                            }
                                        }
                                    DMNoteLines(notes: e.notes ?? [])
                                    if !(e.id == lastDM && !state.live.isEmpty) { turnMenu(e) }
                                    if state.retouched?.contains(e.id) == true {
                                        Label("Revised", systemImage: "pencil.line").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    if state.tableMood == true, e.id == state.entries.last?.id, state.live.isEmpty {
                                        MoodRow(mood: state.mood ?? [:], me: me?.id,
                                                names: Dictionary(state.seats.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                                                face: { guest.faceRecipe(player: $0) }) { guest.send(.mood($0)) }
                                    }
                                    if let clock = state.clock, e.id == state.entries.last?.id {
                                        Label(clock, systemImage: "hourglass").font(.caption).foregroundStyle(.theme(.accent))
                                    }
                                    if let rc = state.reconciling, e.id == state.entries.last?.id {
                                        let names = rc.compactMap { id in state.seats.first { $0.id == id }?.name }
                                        Label(rc.contains(where: { $0 == me?.id }) ? "Your move settles a clash" : "Settling a clash: " + names.joined(separator: " and ") + " answer",
                                              systemImage: "arrow.triangle.merge").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let s = state.snapFor, e.id == state.entries.last?.id {
                                        SnapBadge(name: state.seats.first { $0.id == s }?.name ?? "One player", mine: s == me?.id)
                                    }
                                    if e.id == lastDM { guestVotes }
                                    if let call = state.call, e.id == state.entries.last?.id {
                                        YourCallCard(character: call.character.isEmpty ? call.name : call.character, player: call.name,
                                                     text: call.text, alternatives: call.alternatives.map { TurnOption(letter: $0.letter, text: $0.text) },
                                                     mine: call.player == me?.id, busy: state.busy, answer: { guest.say($0) })
                                    } else if let c = state.choice, c.turn == e.id {
                                        // On their own time a player answers with their move for the round, not a vote.
                                        PartyChoiceCard(choice: c, me: guest.votesLive ? me?.id : nil,
                                                        names: Dictionary(state.seats.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                                                        busy: state.busy, face: { guest.faceRecipe(player: $0) }, send: { guest.send(.choice($0)) })
                                            .tourSpot(.options)
                                    } else if e.id == lastDM {
                                        // Reactions don't need anyone else here: they wait with the turn.
                                        let reactor = state.reactTurn == e.id ? me?.id : nil
                                        VStack(alignment: .leading, spacing: 8) {      // the turn's own spacing, outlined as one
                                            ForEach(e.options, id: \.letter) { o in
                                                ReactableOption(option: TurnOption(letter: o.letter, text: o.text), disabled: state.busy,
                                                                reactions: OptionReactions.by(guest.optionReactions, turn: e.id, letter: o.letter),
                                                                names: seatNames, face: { guest.faceRecipe(player: $0) }, me: reactor,
                                                                pick: { guest.say("\(o.letter)) \(o.text)") },
                                                                react: { guest.reactToOption(turn: e.id, letter: o.letter, emoji: $0) })
                                            }
                                        }
                                        .tourSpot(.options)
                                    } else {
                                        if let picked = picked(after: e) {
                                            // Older turns keep only what was picked, as one line.
                                            Label("\(picked.letter)) \(picked.text)", systemImage: "checkmark")
                                                .font(.callout).foregroundStyle(.secondary)
                                        }
                                        PastOptionReactions(all: guest.optionReactions, turn: e.id, names: seatNames,
                                                            face: { guest.faceRecipe(player: $0) })
                                    }
                                }
                                .id(e.id)
                                .accessibilityFocused($focusedTurn, equals: e.id)
                            } else {
                                VStack(alignment: .trailing, spacing: 4) {
                                    if let result = e.result {
                                        ChoiceResultCard(result: result)
                                    } else {
                                        Text(e.text)
                                            .padding(10)
                                            .background(.theme(.accent, 0.18), in: RoundedRectangle(cornerRadius: 12))
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                    }
                                    // The fate check the host's phone drew for this move, as the host sees it.
                                    if let fate = e.fate {
                                        Text(FateCheck.shown(fate))
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                    }
                                }
                                .id(e.id)
                            }
                        }
                        if let crawl = state.crawl { CrawlCard(chapter: state.chapter, awards: crawl) }
                        if !state.live.isEmpty { Text(state.live).id("live") }
                        else if state.busy { ProgressView("The DM is thinking...").id("live") }
                        Color.clear.frame(height: 1).id("bottom")
                            .onAppear { atBottom = true }
                            .onDisappear { atBottom = false; lastWhenLeft = state.entries.last?.id ?? 0 }
                    }
                    .padding()
                }
                .environment(\.openURL, OpenURLAction { url in
                    guard let id = GameSession.loreID(url) else { return .systemAction }
                    loreShown = PlayView.LoreLink(id: id)
                    return .handled
                })
                .overlay(alignment: .bottomTrailing) {
                    if !atBottom {
                        JumpToLatestButton(newCount: state.entries.filter { $0.id > lastWhenLeft }.count) {
                            // The start of the DM's latest turn, so it reads from the top.
                            withAnimation(reduceMotion ? nil : .default) {
                                if let id = state.entries.last(where: \.dm)?.id { proxy.scrollTo(id, anchor: .top) }
                                else { proxy.scrollTo("bottom", anchor: .bottom) }
                            }
                        }
                    }
                }
                .task {
                    // Joining or coming back opens at the latest part; the "new since you last looked"
                    // marker is still there when scrolling up.
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    if let id = state.entries.last(where: \.dm)?.id { proxy.scrollTo(id, anchor: .top) }
                    else { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: state.entries.last?.id) { _, id in
                    // VoiceOver hears that a turn arrived and moves to it.
                    if UIAccessibility.isVoiceOverRunning, let last = state.entries.last, last.dm {
                        UIAccessibility.post(notification: .announcement, argument: "New turn")
                        focusedTurn = last.id
                    }
                    guard atBottom || followingTurn, let last = state.entries.last else { return }
                    if last.dm { followingTurn = false }
                    // A new DM turn opens at its start. A player's message just keeps the bottom in view:
                    // putting it at the top would leave the screen empty while the DM thinks.
                    withAnimation(reduceMotion ? nil : .default) {
                        if last.dm { proxy.scrollTo(last.id, anchor: .top) } else { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                // A turn streaming in shows from its start; the reader scrolls on from there.
                .onChange(of: state.live.isEmpty) { _, empty in
                    if !empty && atBottom { followingTurn = true; withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo("live", anchor: .top) } }
                }
            }
            if let lines = state.interview, let me {
                let creating = (state.creating ?? []).compactMap { id in state.seats.first { $0.id == id }?.name }
                InterviewPanel(player: me.name, lines: lines, thinking: state.interviewThinking == true,
                               done: !(state.creating ?? []).contains(me.id), creating: creating,
                               send: { guest.send(.interview($0)) })
                    .padding(.horizontal).padding(.top, 4)
            }
            controls
        }
        .tourCard()                                    // a guided tour's step, above the story (TourViews)
        .toolbar {
            // Built only from the few values it shows, so narration moving on doesn't rebuild it while it's open.
            GuestStoryMenu(chapter: state.chapter, unread: me?.unread.count ?? 0, handsFree: settings.handsFree, canTakeBack: state.takeBack == true,
                           setHandsFree: { settings.handsFree = $0; if !$0 { talk.cancelAutoListen() } },
                           ask: { asking = AskRequest() }, guide: { showGuide = true }, pictures: { showPictures = true },
                           takeBack: { confirmTakeBack = true }, players: { showPlayers = true }, rules: { showRules = true },
                           tableRules: { showTableRules = true },
                           myCharacter: { showMyCharacter = true }, inbox: { showInbox = true }, secret: { showSecret = true },
                           confess: { showConfess = true }, skip: { windows.ask(SkipConfirmation.question { guest.send(.skip) }) }, commands: { showCommands = true },
                           voices: { showVoices = true }, settings: { showSettings = true }, storySoFar: { PhoneStats.used(.storySoFar); showStorySoFar = true },
                           theme: { showTheme = true })
                .equatable()
                .tourSpot(.storyMenu)
        }
        .window(isPresented: $showInbox) { GuestInbox(guest: guest, player: me) }
        .window(isPresented: $showSecret) { SecretMove(guest: guest) }
        .window(item: $asking) { GuestAskView(guest: guest, request: $0) }
        .window(isPresented: $showVoices) { GuestVoicesView(guest: guest) }
        .window(isPresented: $showSettings) { SettingsView(inStory: true, joined: true).environmentObject(settings) }
        .window(isPresented: $showGuide) { GuestStoryGuide(guest: guest) }
        .window(isPresented: $showStorySoFar) { GuestStorySoFarView(guest: guest) }
        .window(item: $loreShown) { GuestLoreView(guest: guest, open: $0.id) }
        .window(isPresented: $showPlayers) { GuestPlayersView(seats: state.seats, me: me?.id) }
        .window(isPresented: $showRules) {
            GuestTableRulesView(state: state, inRoom: Binding(get: { guest.inRoomWithScreen }, set: { guest.inRoomWithScreen = $0 })) {
                guest.send(.proposeStyle($0.rawValue))
            }
        }
        .window(isPresented: $showTableRules) { GuestStoryRulesView(rules: state.tableRules) }
        .window(isPresented: $showTheme) { GuestThemeView(storyID: state.storyID, table: state.theme) }
        .window(isPresented: $showMyCharacter) { GuestMyCharacterView(guest: guest) }
        .confirmationDialog("Take back your last move?", isPresented: $confirmTakeBack, titleVisibility: .visible) {
            Button("Take it back", role: .destructive) { guest.send(.takeBack) }
        } message: {
            Text("The host, and anyone whose turn it would undo, are asked first.")
        }
        // Offered from the status strip, never opened by itself.
        .window(isPresented: $showArc) {
            if let me {
                ArcCardEditor(character: myCharacter,
                              others: state.seats.filter { $0.id != me.id }.map { (id: $0.id, name: $0.character.isEmpty ? $0.name : $0.character) },
                              card: me.arc ?? (me.arcOffered ? ArcCard() : nil), suggested: state.arcSuggestion) { arcSent = true; guest.send(.arc($0)) }
            }
        }
        .window(isPresented: $showConfess) {
            ConfessionalSheet(character: myCharacter, earlier: state.confessions ?? []) {
                guest.send(.confess($0))
                guest.notice = "The DM has it. Only the DM knows."
            }
        }
        .window(item: $retouching) { t in
            RetouchSheet(character: myCharacter, canChangeOutcome: state.outcomeEntry == t.id) { fix, outcome in
                guest.send(.retouch(entry: t.id, fix: fix, outcome: outcome))
            }
        }
        .window(isPresented: $showPictures) {
            if let story = state.storyID { GuestPicturesView(story: story, tick: guest.pictureTick) }
        }
        .window(isPresented: $showCommands) { CommandsSheet(showHost: false) }
        // A chime and a tap when something new waits on this player (felt in a pocket, hands-free).
        .onChange(of: state.waiting(on: me?.id)) { old, new in
            if WaitingCue.shouldCue(before: old, now: new) { TableCue.play(reading: guest.narrator.isSpeaking, quiet: guest.narrator.quiet) }
        }
        // A joined phone is asked about anonymous stats for itself, once, after its player's first chapter ends.
        .onChange(of: state.crawl != nil) { _, ended in if ended { askAboutStats() } }
        .task(id: guest.notice) {
            // A notice is announced for VoiceOver, and left up longer while it's on.
            guard let notice = guest.notice else { return }
            UIAccessibility.post(notification: .announcement, argument: notice)
            try? await Task.sleep(nanoseconds: UIAccessibility.isVoiceOverRunning ? 20_000_000_000 : 8_000_000_000)
            if guest.notice == notice { guest.notice = nil }
        }
        .onAppear {
            TourGuide.shared.trigger(.joinedTable)       // the player's tour, the first time this phone joins a table
            if state.crawl != nil { askAboutStats() }
            if let id = state.storyID, let seen = UserDefaults.standard.object(forKey: "table.seen.\(id)") as? Int,
               seen < (state.entries.last?.id ?? 0) {
                lastSeen = seen
            }
        }
        .onDisappear {
            TourGuide.shared.leave(.player)
            talk.stop()
            if let id = state.storyID, let last = guest.state?.entries.last?.id {
                UserDefaults.standard.set(last, forKey: "table.seen.\(id)")
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            GuestStatus(narrator: guest.narrator, lines: statusLines)
            TalkStatus(talk: talk, edit: { guest.draft = $0; typing = true })
            HStack(spacing: 10) {
                TextField(placeholder, text: $guest.draft.turnLimited, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .focused($typing)
                    .onSubmit(sendDraft)
                    .tourSpot(.typeBox)
                    .onChange(of: typing) { _, on in
                        guard on else { return }
                        if let held = talk.editPendingSend() { guest.draft = held }
                        talk.stop()
                    }
                if !guest.draft.isEmpty {
                    Button(action: sendDraft) { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(TypedText.isOverLimit(guest.draft))
                        .accessibilityLabel("Send")
                }
                GuestMic(talk: talk, narrator: guest.narrator, handsFree: settings.handsFree,
                         setHandsFree: { settings.handsFree = $0; if !$0 { talk.cancelAutoListen() } })
            }
            .waitingGlow(!state.waiting(on: me?.id).isDisjoint(with: [.turn, .move]), cornerRadius: 10)
            TurnLimitCounter(text: guest.draft)
        }
        .padding()
        .background(.bar)
    }

    private var placeholder: String {
        if let me, state.interview != nil, (state.creating ?? []).contains(me.id) { return "Your answer to the DM" }
        switch state.mode {
        case .montage: return "One line: what does your character do?"
        case .plan: return "What will you do?"
        case .encounter: return "Your move"
        default: return "Type anything, or tap the mic"
        }
    }

    /// The id of the DM's latest turn, under which every table decision sits.
    private var lastDM: Int? { state.entries.last(where: \.dm)?.id }

    /// The option the next move after an older turn picked, if it was one of its options.
    /// The one-time question about anonymous stats, if this phone hasn't answered yet.
    private func askAboutStats() {
        guard !statsAsked, PhoneStats.model.consent == .notAsked else { return }
        statsAsked = true
        windows.show { StatsQuestionView(model: PhoneStats.model) }
    }

    private func picked(after e: TableEntry) -> TurnOption? {
        guard let reply = state.entries.first(where: { !$0.dm && $0.id > e.id }),
              reply.result == nil else { return nil }        // a vote's own card already shows what went ahead
        return TurnOption.picked(e.options.map { TurnOption(letter: $0.letter, text: $0.text) }, reply: reply.text)
    }

    private func turnMenu(_ e: TableEntry) -> some View {
        let latest = e.id == lastDM
        var revise: (title: String, run: () -> Void)? = nil
        if state.yourCall == true && me != nil {
            revise = (title: "That's not what \(myCharacter) would do", run: { retouching = RetouchTarget(id: e.id) })
        }
        var picture: (() -> Void)? = nil
        if state.canPaint == true && pictureURL(for: e.id) == nil { picture = { guest.send(.wantPicture(e.id)) } }
        var stop: (() -> Void)? = nil
        if latest && guest.narrator.isSpeaking { stop = { guest.narrator.stop() } }
        var skip: (() -> Void)? = nil
        if latest && state.skipVote == nil { skip = { windows.ask(SkipConfirmation.question { guest.send(.skip) }) } }
        return TurnActionsMenu(ask: { asking = AskRequest(about: e.text) }, copy: { UIPasteboard.general.string = e.text },
                               revise: revise, picture: picture,
                               readAgain: { guest.prepareNarrator(); guest.narrator.speakAll(e.spoken ?? e.text) },
                               stopReading: stop, skip: skip, report: e.text)
    }

    /// Under the DM's latest turn: the table-style and skip votes, and the plan to react to.
    @ViewBuilder private var guestVotes: some View {
        if let v = state.styleVote, let s = state.proposedStyle {
            StyleVoteCard(style: s, vote: v, me: me?.id, send: { guest.send(.styleVote($0)) })
        }
        if let v = state.skipVote {
            VStack(alignment: .leading, spacing: 6) {
                Text("Someone wants to skip this moment").font(.callout).bold()
                Text("\(v.yes) to skip, \(v.no) to keep going, \(v.voters.count - v.votes.count) still to vote")
                    .font(.caption).foregroundStyle(.secondary)
                if let me, v.voters.contains(me.id) {
                    let mine = v.votes[me.id.uuidString]
                    ButtonRow {
                        // The vote shows by a tick as well as by colour.
                        Button(mine == true ? "Skip ✓" : "Skip") { guest.send(.skipVote(true)) }
                            .tint(mine == true ? ThemeStyle.theme(.accent) : ThemeStyle.theme(.quietText))
                            .accessibilityValue(mine == true ? "Your vote" : "")
                        Button(mine == false ? "Keep going ✓" : "Keep going") { guest.send(.skipVote(false)) }
                            .tint(mine == false ? ThemeStyle.theme(.accent) : ThemeStyle.theme(.quietText))
                            .accessibilityValue(mine == false ? "Your vote" : "")
                    }
                    .pill()
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.theme(.quietText, 0.1), in: RoundedRectangle(cornerRadius: 10))
        }
        if let r = state.reaction, let me, r.players.contains(me.id) {
            VStack(alignment: .leading, spacing: 6) {
                Text("The plan: \(r.proposal)").font(.callout).bold()
                ButtonRow {
                    ForEach(0..<3, id: \.self) { i in
                        let answer = GameSession.reactionAnswers[i]
                        Button(["Go along", "Object", "Something else"][i]) { guest.send(.react(answer)) }
                            .pill()
                            .tint(r.answers[me.id.uuidString] == answer ? ThemeStyle.theme(.accent) : ThemeStyle.theme(.quietText))
                    }
                }
            }
            .padding(10)
            .background(.theme(.quietText, 0.1), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    /// Everything that used to stack above the text box, as status lines: one shows at a time.
    private var statusLines: [StatusLine] {
        var out: [StatusLine] = []
        if guest.reconnecting {
            out.append(StatusLine(id: "reconnect", rank: .connection, icon: "antenna.radiowaves.left.and.right",
                                  text: "Reconnecting to the host's phone...", progress: -1))
        }
        if let n = guest.notice {
            out.append(StatusLine(id: "notice", rank: .notice, icon: "info.circle", text: n, close: { guest.notice = nil }))
        }
        if let me, !me.unread.isEmpty {
            let n = me.unread.count
            out.append(StatusLine(id: "inbox", rank: .privateMessage, icon: "lock.fill",
                                  text: n == 1 ? "1 private message" : "\(n) private messages",
                                  actions: [.init(title: "Open") { showInbox = true }]))
        }
        if offerArc && !arcSent {
            out.append(StatusLine(id: "arc", rank: .needsYou, icon: "sparkles", text: "Your character's arc card is ready",
                                  detail: "What they want, and who they're tied to.",
                                  actions: [.init(title: "Open", prominent: true) { showArc = true }]))
        }
        if let u = state.undo { out.append(undoLine(u)) }
        if let round = roundLine { out.append(round) }
        if guest.narrator.quiet {
            // Why this phone is silent, and the way out for a player who isn't in the room after all.
            out.append(StatusLine(id: "screen-sound", rank: .narration, icon: "tv", text: "The screen plays the sound",
                                  detail: "This phone stays quiet.",
                                  actions: [.init(title: "Not in the room") { guest.inRoomWithScreen = false }]))
        }
        return out
    }

    private func undoLine(_ u: UndoProposal) -> StatusLine {
        let asked = me.map { u.waitingOn.contains($0.id) } ?? false
        let waiting = u.waitingOn.compactMap { id in state.seats.first { $0.id == id }?.name }
        let mine = u.by != nil && u.by == me?.id
        let text = mine ? "Asking to take back your last move" : asked ? (u.redo ? "The host wants a new DM reply that undoes your turn" : "The host wants to step back past your turn")
                         : (u.redo ? "The host is asking the DM for a new reply" : "The host is stepping the story back")
        let detail = u.label + (asked || waiting.isEmpty ? "" : ". Waiting for \(TableActivityStatus.names(waiting)).")
        let actions: [StatusLine.Action] = asked
            ? [.init(title: "Allow", prominent: true) { guest.send(.agreeUndo) }, .init(title: "Keep my turn") { guest.send(.objectUndo) }]
            : []
        return StatusLine(id: "undo", rank: asked ? .needsYou : .round, icon: "arrow.uturn.backward", text: text, detail: detail, actions: actions)
    }

    /// The round in play: a plan or montage, an encounter, or whose spotlight it is.
    private var roundLine: StatusLine? {
        let waiting = state.seats.filter { $0.present && !$0.declared }.map(\.name)
        let detail = waiting.isEmpty ? nil : "Waiting for: " + waiting.joined(separator: ", ")
        if state.mode.isOneShot {
            let title = oneShotTitle(move: state.yourMove, montage: state.mode == .montage, span: state.planSpan)
            return StatusLine(id: "round", rank: .round, icon: "person.3.sequence", text: title, detail: detail, ends: state.planEnds)
        }
        if state.mode == .encounter {
            let title = state.yourMove.map { "Your move: \($0)" } ?? "Encounter: declare your move"
            return StatusLine(id: "round", rank: .round, icon: "person.3.sequence", text: title, detail: detail)
        }
        if state.mode == .spotlight, let s = state.seats.first(where: { $0.id == state.spotlight }) {
            return StatusLine(id: "round", rank: .round, icon: "light.overhead.right",
                              text: s.id == me?.id ? "The spotlight is on you" : "Spotlight on \(s.name)")
        }
        return nil
    }

    /// The scene's picture, once it has arrived from the host's phone.
    private func pictureURL(for entry: Int) -> URL? {
        _ = guest.pictureTick
        guard let story = state.storyID, let p = state.pictures.first(where: { $0.entry == entry }),
              TablePictures.has(p.id, story: story) else { return nil }
        return TablePictures.url(p.id, story: story)
    }

    private func sendDraft() {
        let t = guest.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !TypedText.isOverLimit(t) else { return }      // too long: it stays in the box to shorten
        guest.draft = ""
        guest.say(t)
    }
}

/// A joined phone's status strip, with narration being prepared (watched here, so only the strip redraws).
private struct GuestStatus: View {
    @ObservedObject var narrator: Narrator
    let lines: [StatusLine]

    var body: some View {
        var all = lines
        if let p = narrator.preparing {
            all.append(StatusLine(id: "narration", rank: .narration, icon: "waveform", text: NarrationPrep.caption(p),
                                  progress: p.textDone ? Double(p.ready) / Double(max(p.total, 1)) : -1))
        }
        return StatusStrip(lines: all)
    }
}

/// A joined phone's talk button: the same one as the host's.
private struct GuestMic: View {
    @ObservedObject var talk: TalkInput
    @ObservedObject var narrator: Narrator
    let handsFree: Bool
    let setHandsFree: (Bool) -> Void

    var body: some View {
        let mode: MicButton.Mode = talk.listening ? .listening : narrator.isSpeaking ? .reading : .idle
        // A tap while it reads only stops the reading; the mic opens on the next tap.
        MicButton(state: mode, handsFree: handsFree, tap: {
            if talk.listening { talk.finish() } else if narrator.isSpeaking { narrator.stop() } else { talk.listen() }
        }, setHandsFree: setHandsFree)
    }
}

/// While listening: what's heard, with Cancel and Send. A spoken reply waiting a moment before it goes:
/// Cancel, Edit and Send now. Listening about to start by itself: Not now. The same on every phone.
struct TalkStatus: View {
    @ObservedObject var talk: TalkInput
    var edit: (String) -> Void

    var body: some View {
        if talk.listening {
            HStack(alignment: .top) {
                Text(talk.transcript.isEmpty ? "Listening..." : talk.transcript)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Cancel", role: .cancel) { PhoneStats.used(.listenCancelled); talk.stop() }
                    .pill()
                if !talk.transcript.isEmpty {
                    Button("Send") { talk.finish() }
                        .pill(prominent: true)
                }
            }
            .font(.footnote)
        } else if let heard = talk.pendingSend {
            VStack(alignment: .leading, spacing: 6) {
                Text("Sending in \(talk.pendingSecondsLeft)...").font(.caption).foregroundStyle(.secondary)
                Text(heard).font(.callout).lineLimit(3)
                HStack {
                    Button("Cancel", role: .destructive) { talk.cancelPendingSend() }
                    Button("Edit") { if let t = talk.editPendingSend() { edit(t) } }
                    Spacer()
                    Button("Send now") { talk.sendPendingNow() }.pill(prominent: true)
                }
                .pill()
                .font(.footnote)
            }
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        } else if talk.listenSoon {
            HStack {
                Text("Listening in a moment...").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Not now") { talk.cancelAutoListen() }.pill()
            }
            .font(.footnote)
        }
    }
}

private struct GuestInbox: View {
    @ObservedObject var guest: TableGuest
    let player: PartyPlayer?
    @Environment(\.dismiss) private var dismiss
    @State private var reply = ""

    var body: some View {
        NavigationStack {
            Form {
                let inbox = guest.state?.you?.privateBeats ?? player?.privateBeats ?? []
                if inbox.isEmpty { Text("Nothing private yet. When something is for you alone, it shows up here.").foregroundStyle(.secondary) }
                ForEach(inbox.reversed()) { beat in
                    Section(beat.read ? "Earlier" : "New") {
                        Text(beat.text)
                        if beat.id == inbox.last?.id {
                            ForEach(beat.options, id: \.self) { o in
                                Button(o) { guest.send(.secret(o)); dismiss() }
                            }
                        }
                    }
                }
                Section {
                    TextField("Reply in secret (optional)", text: $reply, axis: .vertical).lineLimit(2...5)
                    Button("Send secret move", systemImage: "eye.slash") {
                        guest.send(.secret(reply.trimmingCharacters(in: .whitespacesAndNewlines)))
                        dismiss()
                    }
                    .disabled(reply.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("Private messages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { guest.send(.readInbox) }
        }
    }
}

private struct SecretMove: View {
    @ObservedObject var guest: TableGuest
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("What do you do, in secret?", text: $text.turnLimited, axis: .vertical).lineLimit(2...6)
                TurnLimitCounter(text: text)
                Text("The others only see that you did something in secret, plus whatever their characters could notice.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .navigationTitle("Secret move")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { guest.send(.secret(text)); dismiss() }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || TypedText.isOverLimit(text))
                }
            }
        }
    }
}

/// The player's own character's look: a photo the host's phone draws them from (sent once, not kept here),
/// and changes over the story (older, injured, a new outfit) or fixes, which the DM writes into the looks.
struct GuestLookView: View {
    @ObservedObject var guest: TableGuest
    let character: String
    @State private var sentPhoto = false
    @State private var picked: Data?                 // a photo chosen and not yet sent: the player is asked first
    @State private var change = ""
    @State private var inStory = true
    @State private var sentChange = false

    private var who: String { character.isEmpty ? "Your character" : character }

    var body: some View {
            Form {
                Section {
                    CharacterPhotoButtons(hasPhoto: sentPhoto) { jpeg in picked = jpeg }
                    if sentPhoto { Label("Sent to the host", systemImage: "checkmark.circle").foregroundStyle(.theme(.success)) }
                } header: {
                    Text("Painted from a photo")
                } footer: {
                    Text(CharacterPhotoRules.toHostFooter(who: who))
                }
                // The host's phone works the face out and sends it back: `you` and the table's faces follow.
                let you = guest.state?.you
                FaceEditorSection(face: (you?.id).flatMap { guest.faceRecipe(player: $0.uuidString) },
                                  isOwn: you.map { $0.faceOfPlayer && $0.myFace != nil || !$0.faceOfPlayer && $0.face != nil } ?? false,
                                  ofPlayer: you?.faceOfPlayer ?? false, about: you?.aboutMe ?? "",
                                  choose: { guest.send(.faceSource(ofPlayer: $0, about: $1)) },
                                  save: { guest.send(.face($0)) })
                Section {
                    TextField("e.g. cut her hair short, lost his left arm, five years older", text: $change, axis: .vertical)
                        .lineLimit(2...4)
                    QuickTipRows(text: change, field: .lookChange)
                    Picker("This is", selection: $inStory) {
                        Text("A change in the story").tag(true)
                        Text("A fix for the whole story").tag(false)
                    }
                    Button("Send to the DM", systemImage: "paperplane") {
                        guest.send(.characterLook(change, changed: inStory))
                        change = ""
                        sentChange = true
                    }
                    .disabled(change.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if sentChange { Label("The DM adds it with the next turn", systemImage: "checkmark.circle").foregroundStyle(.theme(.success)) }
                } header: {
                    Text(character.isEmpty ? "How your character looks now" : "How \(character) looks now")
                } footer: {
                    Text("A change in the story keeps the old look for earlier pictures. After a fix, the host can paint the old pictures again.")
                }
            }
            .navigationTitle("Look and photo")
            .navigationBarTitleDisplayMode(.inline)
            // Nothing leaves this phone until the player has read who gets the photo and said yes.
            .alert(CharacterPhotoRules.toHostTitle, isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
                Button("Send to the host") {
                    if let jpeg = picked { guest.send(.characterPhoto(jpeg)); sentPhoto = true }
                    picked = nil
                }
                Button("Cancel", role: .cancel) { picked = nil }
            } message: {
                Text(CharacterPhotoRules.toHostMessage)
            }
    }
}

struct GuestLimits: View {
    @ObservedObject var guest: TableGuest
    @State var player: PartyPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
            Form {
                Section {
                    ForEach(ContentDial.allCases) { d in
                        Picker(d.label, selection: $player.dials[d.rawValue]) {
                            Text("Story default").tag(Int?.none)
                            ForEach(ContentDial.levels.indices, id: \.self) { i in Text(ContentDial.levels[i].capitalized).tag(Int?.some(i)) }
                        }
                    }
                    TextField("Leave out entirely", text: $player.hardLines, axis: .vertical).lineLimit(1...3)
                } header: { Text("My limits") } footer: {
                    Text("While you're here, the story stays within the strictest limits of everyone at the table.")
                }
                Section {
                    TextField("e.g. stays close to the group, avoids fights", text: $player.autopilot, axis: .vertical).lineLimit(1...4)
                } header: { Text("While I'm away, my character...") } footer: {
                    Text("Your character can't die or make a big personal choice while you're away. Those wait for you.")
                }
            }
            .navigationTitle("Limits and autopilot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guest.send(.limits(dials: player.dials, hardLines: player.hardLines, autopilot: player.autopilot))
                        dismiss()
                    }
                }
            }
    }
}

/// The pictures from a table on this phone: the cast's reference sheets and every scene so far.
private struct GuestPicturesView: View {
    let story: UUID
    let tick: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let all = TablePictures.saved(story)
        let sheets = all.filter { $0.key != nil }
        let scenes = all.filter { $0.key == nil }.sorted { $0.saved > $1.saved }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if all.isEmpty { Text("Pictures from the host's phone collect here as you play.").foregroundStyle(.secondary) }
                    if !sheets.isEmpty {
                        Text("Characters and places").font(.title3.bold())
                        ForEach(sheets) { p in
                            VStack(alignment: .leading, spacing: 4) {
                                StoredImage(url: TablePictures.url(p.id, story: story), fit: true, viewable: true, description: p.name).frame(height: 200)
                                if let n = p.name { Text(n).font(.headline) }
                            }
                        }
                    }
                    if !scenes.isEmpty {
                        Text("Scenes").font(.title3.bold())
                        ForEach(scenes) { p in
                            VStack(alignment: .leading, spacing: 4) {
                                StoredImage(url: TablePictures.url(p.id, story: story), fit: true, viewable: true, description: p.caption).frame(height: 240)
                                if let c = p.caption { Text(c).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Pictures")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// The host's voices and pictures arriving on this phone, with how far along they are. Play never waits:
/// lines in a voice that isn't in yet are skipped, and pictures fill in as they come.
struct TableDownloadsBar: View {
    @ObservedObject var guest: TableGuest
    @State private var hidden = false

    var body: some View {
        let v = guest.voiceProgress
        let pics = guest.state?.pictures.count ?? 0
        let picsHave = pics - guest.missingPictures.count
        let picsComing = guest.missingPictures.contains { !guest.pictureTries.gaveUp($0.id) }
        let voicesComing = v.have + v.failed < v.total
        if !hidden && (voicesComing || picsComing) {
            VStack(alignment: .leading, spacing: 6) {
                if voicesComing {
                    ProgressView(value: Double(v.have), total: Double(max(v.total, 1))) {
                        Text("Host's voices: \(v.have) of \(v.total)").font(.caption)
                    }
                    Text("Lines in a voice that hasn't arrived yet are skipped.").font(.caption2).foregroundStyle(.secondary)
                }
                if picsComing {
                    ProgressView(value: Double(picsHave), total: Double(max(pics, 1))) {
                        Text("Pictures: \(picsHave) of \(pics)").font(.caption)
                    }
                }
                Button("Play now, finish in the background") { hidden = true }
                    .pill()
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(.bar)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A joined phone's "..." menu, with the same sections and items as the host's (anything host-only is left
/// out, never moved): Talk, Story, Table, This story. Equal when what it shows is the same, so an open menu isn't
/// rebuilt mid-scroll as the story moves on.
private struct GuestStoryMenu: View, Equatable {
    let chapter: Int
    let unread: Int
    let handsFree: Bool
    let canTakeBack: Bool
    let setHandsFree: (Bool) -> Void
    let ask, guide, pictures, takeBack, players, rules, tableRules, myCharacter, inbox, secret: () -> Void
    let confess, skip, commands, voices, settings, storySoFar, theme: () -> Void

    static func == (a: GuestStoryMenu, b: GuestStoryMenu) -> Bool {
        a.chapter == b.chapter && a.unread == b.unread && a.handsFree == b.handsFree && a.canTakeBack == b.canTakeBack
    }

    var body: some View {
        Menu {
            Text("Chapter \(chapter)")
            Section("Talk") {
                Button("Ask the DM", systemImage: "questionmark.bubble", action: ask)
                Toggle("Hands-free", systemImage: "ear", isOn: Binding(get: { handsFree }, set: setHandsFree))
                Button("Confessional", systemImage: "bubble.left.and.text.bubble.right", action: confess)
                Button("Skip this moment...", systemImage: "forward", action: skip)
                Button("Voice commands", systemImage: "waveform.and.mic", action: commands)
            }
            Section("Story") {
                Button("Story so far", systemImage: "text.book.closed", action: storySoFar)
                Button("Story guide", systemImage: "book", action: guide)
                Button("Pictures", systemImage: "photo.stack", action: pictures)
                Button("Take back my last move", systemImage: "arrow.uturn.backward", action: takeBack).disabled(!canTakeBack)
            }
            Section("Table") {
                Button("Players", systemImage: "person.3", action: players)
                Button("Turns and votes", systemImage: "list.bullet.rectangle", action: rules)
                Button("Table rules", systemImage: "slider.horizontal.below.rectangle", action: tableRules)
                Button("My character", systemImage: "person.crop.square", action: myCharacter)
                Button(unread > 0 ? "Private messages (\(unread))" : "Private messages", systemImage: "lock", action: inbox)
                Button("Secret move", systemImage: "eye.slash", action: secret)
            }
            Section("This story") {
                Button("Voices", systemImage: "person.wave.2", action: voices)
                Button("Theme", systemImage: "swatchpalette", action: theme)
                Button("App settings", systemImage: "gearshape", action: settings)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .overlay(alignment: .topTrailing) {
                    if unread > 0 { Circle().fill(.theme(.accent)).frame(width: 9, height: 9).offset(x: 3, y: -3) }
                }
                .accessibilityLabel(unread > 0 ? "Story menu, private messages waiting" : "Story menu")
        }
    }
}

/// The heading of a planning or montage round on a joined phone, split out so the compiler checks it quickly.
private func oneShotTitle(move: String?, montage: Bool, span: String?) -> String {
    if let move { return montage ? "Your line: \(move)" : "Your plan: \(move)" }
    if montage { return "Montage" + (span.map { ": one line, what does your character do over \($0)?" } ?? ": one line, what does your character do?") }
    return "Plan together" + (span.map { ": what will you do over \($0)?" } ?? ": what will you do next?")
}