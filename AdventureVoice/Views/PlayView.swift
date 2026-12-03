import SwiftUI
import ImagePlayground

struct PlayView: View {
    @StateObject var session: GameSession
    @State private var atBottom = true
    @State private var followingTurn = false       // a turn started streaming while the reader was at the latest
    @State private var showPaintQueue = false
    @State private var countWhenLeft = 0
    @State private var showVisuals = false
    @State private var showMemories = false
    @State private var showVoices = false
    @State private var showParty = false
    @State private var showInvite = false
    @State private var showTableRules = false
    @State private var showMyCharacter = false
    @State private var showStoryRules = false
    @State private var asking: AskRequest?
    @State private var guideTab: StoryGuideView.Tab?
    @State private var showSettings = false
    @EnvironmentObject private var settings: AppSettings
    @State private var loreShown: LoreLink?
    @FocusState private var typing: Bool
    @State private var confirmLeave = false
    @State private var showRewind = false
    @State private var confirmLast: (redo: Bool, entry: RewindEntry)?
    @State private var undoReason = ""
    @State private var retouching: GameSession.Entry?
    @State private var showConfess = false
    @State private var interviewing: UUID?           // on a shared phone: whose interview is shown
    @Environment(\.dismiss) private var dismiss

    /// Other phones are at this story's table (nearby, or over iCloud).
    private var tableOpen: Bool { session.table.isOpen || session.cloud.isConnected }

    struct LoreLink: Identifiable { let id: UUID }

    var body: some View {
        VStack(spacing: 0) {
            JoinRequestBanner(table: session.table)
            RedrawCard(session: session)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if session.inLobby {
                            LobbyCard(players: session.party.players.map { (name: $0.name, here: $0.present, ownPhone: !session.playsHere($0.id)) },
                                      invite: { showInvite = true }, start: { session.startFromLobby() })
                        }
                        ForEach(session.entries) { entry in
                            EntryView(entry: entry, session: session,
                                      isLatest: entry.id == session.latestDMTurn?.id,
                                      ask: { asking = AskRequest(about: $0) },
                                      retouch: { retouching = $0 })
                                .id(entry.id)
                        }
                        if session.streaming {
                            LiveTurnText(live: session.live, narrator: session.narrator).id("live")
                        } else if session.phase == .thinking {
                            ProgressView("The DM is thinking...").id("live")
                        }
                        if session.awaitingNextChapter && session.phase != .thinking && session.party.isMultiplayer {
                            CrawlCard(chapter: session.story.chapter, awards: session.crawlAwards)
                        }
                        if session.awaitingNextChapter && session.phase == .idle {
                            Button("Begin Chapter \(session.story.chapter + 1)") { session.beginNextChapter() }
                                .buttonStyle(.borderedProminent)
                                .frame(maxWidth: .infinity)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                            .onAppear { if !atBottom { atBottom = true } }
                            .onDisappear { if atBottom { atBottom = false; countWhenLeft = session.entries.count } }
                    }
                    .padding()
                }
                // Lore terms in the story are links that open their entry.
                .environment(\.openURL, OpenURLAction { url in
                    guard let id = GameSession.loreID(url) else { return .systemAction }
                    loreShown = LoreLink(id: id)
                    return .handled
                })
                .overlay(alignment: .bottomTrailing) {
                    if !atBottom {
                        JumpToLatestButton(newCount: max(0, session.entries.count - countWhenLeft)) {
                            // The start of the DM's latest turn, so it reads from the top.
                            withAnimation {
                                if let id = session.latestDMTurn?.id { proxy.scrollTo(id, anchor: .top) }
                                else { proxy.scrollTo("bottom", anchor: .bottom) }
                            }
                        }
                    }
                }
                .task {
                    // Open at the latest part of the story.
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    if let id = session.latestDMTurn?.id { proxy.scrollTo(id, anchor: .top) }
                    else { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                // Follow the story only while the player is at the bottom, so reading back isn't interrupted.
                .onChange(of: session.entries.count) { before, now in
                    if now < before {
                        // The story stepped back. An animated jump while the lazy list is still re-measuring the
                        // turns that went can leave it laying itself out forever, freezing the screen. Wait for
                        // it to settle, then jump once without animation.
                        followingTurn = false
                        countWhenLeft = min(countWhenLeft, now)
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 300_000_000)
                            var t = Transaction()
                            t.disablesAnimations = true
                            withTransaction(t) { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                        return
                    }
                    guard atBottom || followingTurn, let last = session.entries.last else { return }
                    if last.role == .dm { followingTurn = false }
                    // A new DM turn opens at its start; a player's message just keeps the bottom in view.
                    withAnimation {
                        if last.role == .dm { proxy.scrollTo(last.id, anchor: .top) } else { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                // A turn streaming in shows from its start; the reader scrolls on from there.
                .onChange(of: session.streaming) { _, streaming in
                    if streaming && atBottom { followingTurn = true; withAnimation { proxy.scrollTo("live", anchor: .top) } }
                }
            }

            interviewPanel
            VoiceDownloadBars().padding(.horizontal).padding(.top, 4)
            if let notice = session.notice {
                Label(notice, systemImage: "waveform").font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal).padding(.top, 4)
                    .onTapGesture { session.notice = nil }
                    .task(id: notice) {
                        // Announced for VoiceOver, and left up longer while it's on.
                        UIAccessibility.post(notification: .announcement, argument: notice)
                        try? await Task.sleep(nanoseconds: UIAccessibility.isVoiceOverRunning ? 20_000_000_000 : 8_000_000_000)
                        if session.notice == notice { session.notice = nil }
                    }
            }
            if let error = session.error {
                Text(error).font(.footnote).foregroundStyle(.red).padding(.horizontal)
                    .onTapGesture { session.error = nil }
            }
            controls
        }
        .navigationTitle("\(session.story.title) · Ch. \(session.story.chapter)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Built only from the few values it shows, so narration moving on doesn't rebuild it while it's open.
            StoryMenu(handsFree: session.handsFreeActive, canStepBack: session.rewindList.last != nil, canUndo: session.canUndo,
                      me: session.party.isMultiplayer ? session.party.active?.id : nil, canAskFirst: session.party.mode != .plan,
                      multiplayer: session.party.isMultiplayer,
                      setHandsFree: { session.handsFreeActive = $0 },
                      ask: { asking = AskRequest() }, guide: { guideTab = .notes }, pictures: { showMemories = true },
                      undoLast: { if let last = session.rewindList.last { confirmLast = (false, last) } },
                      redoLast: { if let last = session.rewindList.last { confirmLast = (true, last) } },
                      stepBack: { showRewind = true }, players: { showParty = true },
                      invite: { showInvite = true }, tableRules: { showTableRules = true },
                      privateMessages: { id in session.privateScreen = GameSession.PrivateScreen(playerID: id) },
                      secret: { id in session.openSecret(for: id) }, askFirst: { session.askEveryoneFirst() },
                      confess: { showConfess = true }, myCharacter: { showMyCharacter = true },
                      voices: { showVoices = true }, looks: { showVisuals = true }, storyRules: { showStoryRules = true },
                      settings: { showSettings = true })
                .equatable()
        }
        // Leaving the story closes a table other phones are playing at, so ask first.
        .navigationBarBackButtonHidden(tableOpen)
        .toolbar {
            if tableOpen {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Library", systemImage: "chevron.left") { confirmLeave = true }
                }
            }
            // Asking friends in is one tap away while the table is gathering or playing together.
            if session.inLobby || session.party.isMultiplayer {
                ToolbarItem(placement: .primaryAction) {
                    Button("Invite", systemImage: "person.crop.circle.badge.plus") { showInvite = true }
                }
            }
        }
        .sheet(isPresented: $showRewind) { RewindListView(session: session) }
        .alert(confirmLast?.redo == true ? "Ask the DM for a new reply?" : "Undo the last turn?",
               isPresented: Binding(get: { confirmLast != nil }, set: { if !$0 { confirmLast = nil } })) {
            TextField("Why? (optional, helps the DM)", text: $undoReason)
            if let c = confirmLast {
                Button(c.redo ? "New reply" : "Undo", role: .destructive) {
                    // Let the alert finish closing before the story is rebuilt.
                    let id = c.entry.id, redo = c.redo, reason = undoReason
                    undoReason = ""
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        session.requestUndo(to: id, redo: redo, reason: reason)
                    }
                }
            }
            Button("Cancel", role: .cancel) { undoReason = "" }
        } message: {
            if let c = confirmLast {
                Text(c.redo ? "The DM's reply to \u{201C}\(c.entry.label)\u{201D} is replaced with a new one. There's no going back to the old one."
                            : "Goes back to before \u{201C}\(c.entry.label)\u{201D}, with your words back in the text box. There's no redo.")
            }
        }
        .confirmationDialog("Leave the story?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave and close the table", role: .destructive) { dismiss() }
            Button("Stay", role: .cancel) {}
        } message: {
            Text("Players on other phones are connected. Leaving closes the table for them until you open the story again.")
        }
        .sheet(item: $asking) { AskDMView(session: session, request: $0) }
        .sheet(item: $guideTab) { StoryGuideView(session: session, tab: $0) }
        .sheet(isPresented: $showSettings, onDismiss: session.settingsChanged) { SettingsView().environmentObject(settings) }
        .sheet(item: $loreShown) { LoreSheet(session: session, id: $0.id) }
        .sheet(isPresented: $showVisuals) { VisualGuideView(session: session) }
        .sheet(isPresented: $showPaintQueue) { PaintQueueView(session: session) }
        .sheet(isPresented: $showMemories) { MemoriesView(session: session) }
        .sheet(isPresented: $showVoices) { CastVoicesView(session: session) }
        .sheet(isPresented: $showParty, onDismiss: reofferPrivateScreen) { PartyView(session: session) }
        .sheet(isPresented: $showMyCharacter) { MyCharacterSheet(session: session) }
        .sheet(isPresented: $showStoryRules) { StoryRulesView(session: session) }
        .sheet(isPresented: $showInvite) { InviteSheet(session: session) }
        .sheet(isPresented: $showTableRules) { TableRulesView(session: session) }
        .sheet(item: $session.privateScreen) { PrivateScreenView(session: session, screen: $0).presentationDetents([.large]) }
        .sheet(isPresented: $showConfess) {
            ConfessionalSheet(character: session.retoucher.map { $0.character.isEmpty ? $0.name : $0.character } ?? "your character") {
                session.confess($0, by: session.retoucher?.id)
            }
        }
        .sheet(item: $retouching) { e in
            RetouchSheet(character: session.retoucher.map { $0.character.isEmpty ? $0.name : $0.character } ?? "your character",
                         canChangeOutcome: session.canChangeOutcome(e)) { fix, outcome in
                session.retouch(e.id, fix: fix, outcome: outcome, by: session.retoucher?.id)
            }
        }
        .sheet(item: Binding(get: { session.privateScreen == nil ? session.arcToOffer : nil }, set: { _ in })) { p in
            ArcCardEditor(character: p.character, others: session.arcOthers(for: p.id), card: p.arc,
                          suggested: session.suggestedArc(for: p.id)) { session.setArc($0, for: p.id) }
        }
        .modifier(AppleImageSheet(session: session))
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true   // keep the screen on while playing
            StorySync.openStory = session.story.id
            session.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            session.stopAll()
            session.table.close()
            session.cloud.disconnect()
            TableActivityController.shared.end()
            StorySync.openStory = nil
            Task { await StorySync.shared.sync() }
        }
    }


    /// A private character interview for a player on this phone, while one runs.
    @ViewBuilder
    private var interviewPanel: some View {
        let party = session.party
        let local = party.players.filter { party.interviews[$0.id.uuidString] != nil && session.playsHere($0.id) }
        if let p = local.first(where: { $0.id == interviewing }) ?? local.first, let i = party.interviews[p.id.uuidString] {
            let creating = party.players.filter { party.interviews[$0.id.uuidString]?.done == false }.map(\.name)
            InterviewPanel(player: p.name, lines: i.lines.map { InterviewLine(dm: $0.dm, text: $0.dm ? LobbyRules.visible($0.text) : $0.text) },
                           thinking: session.interviewThinking.contains(p.id), done: i.done, creating: creating,
                           choosePlayer: local.count > 1 ? AnyView(Menu("Switch") {
                               ForEach(local) { q in Button(q.name) { interviewing = q.id } }
                           }.font(.caption)) : nil,
                           send: { session.interviewAnswer($0, by: p.id) })
                .padding(.horizontal).padding(.top, 4)
            if session.party.interviewsStart && session.interviewsRunning {
                Button("Go on without them", systemImage: "forward.end") { session.finishInterviews(force: true) }
                    .font(.caption).buttonStyle(.bordered).padding(.horizontal)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if !session.artJobs.isEmpty {
                Button { showPaintQueue = true } label: {
                    Label(session.artJobs.count == 1 ? "1 picture painting" : "\(session.artJobs.count) pictures painting",
                          systemImage: "paintbrush")
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            NarrationPrep(narrator: session.narrator)
            UndoWaitBanner(session: session)
            if session.party.isMultiplayer { PartyBar(session: session) }
            if session.phase == .listening {
                HStack(alignment: .top) {
                    Text(session.listener.transcript.isEmpty ? "Listening..." : session.listener.transcript)
                        .font(.callout).foregroundStyle(.secondary).lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Cancel", role: .cancel) { session.stopListening() }
                        .buttonStyle(.bordered)
                    if !session.listener.transcript.isEmpty {
                        Button("Send") { session.listener.finish() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .font(.footnote)
            } else if let heard = session.pendingSend {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sending in \(session.pendingSecondsLeft)...").font(.caption).foregroundStyle(.secondary)
                    Text(heard).font(.callout).lineLimit(3)
                    HStack {
                        Button("Cancel", role: .destructive) { session.cancelPendingSend() }
                        Button("Edit") { session.editPendingSend(); typing = true }
                        Spacer()
                        Button("Send now") { session.sendPendingNow() }.buttonStyle(.borderedProminent)
                    }
                    .buttonStyle(.bordered)
                    .font(.footnote)
                }
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
            } else if session.listenSoon {
                HStack {
                    Text("Listening in a moment...").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Not now") { session.cancelAutoListen() }.buttonStyle(.bordered)
                }
                .font(.footnote)
            }
            HStack(spacing: 10) {
                TextField(placeholder, text: $session.draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .focused($typing)
                    .onSubmit(session.sendDraft)
                    .onChange(of: typing) { _, on in
                        guard on else { return }
                        if session.pendingSend != nil { session.editPendingSend() }
                        session.stopListening()
                    }
                if !session.draft.isEmpty {
                    Button { session.sendDraft() } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(session.phase == .thinking)
                        .accessibilityLabel("Send")
                }
                micButton
            }
            HStack {
                Button("Repeat", systemImage: "arrow.counterclockwise") { session.repeatLast() }
                    .accessibilityHint("Reads the DM's last turn again")
                Spacer()
                if session.turnRunning {
                    Button("Cancel turn", systemImage: "xmark.circle", role: .destructive) { session.cancelTurn() }
                }
                if session.phase == .speaking {
                    Button("Stop reading", systemImage: "forward.end") { session.interrupt() }
                }
            }
            .font(.footnote)
        }
        .padding()
        .background(.bar)
    }

    /// A private screen that came up while another sheet was open couldn't show, so offer it again.
    private func reofferPrivateScreen() {
        guard let waiting = session.privateScreen else { session.offerPrivateScreen(); return }
        session.privateScreen = nil
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            session.privateScreen = waiting
        }
    }

    private var placeholder: String {
        guard session.party.isMultiplayer, let p = session.party.active else { return "Type anything, or tap the mic" }
        return session.party.mode.collectsMoves ? "\(p.name), what's your move?" : "\(p.name), type or tap the mic"
    }

    private var micButton: some View {
        Button {
            switch session.phase {
            case .listening: session.listener.finish()
            case .speaking: session.interrupt()
            default: session.listen()
            }
        } label: {
            Image(systemName: session.phase == .listening ? "waveform.circle.fill" : "mic.circle.fill")
                .font(.system(size: 40))
                .symbolEffect(.pulse, isActive: session.phase == .listening)
        }
        .disabled(session.phase == .thinking)
        .accessibilityLabel(session.phase == .listening ? "Send what I said" : session.phase == .speaking ? "Stop reading and talk" : "Talk")
    }
}

private struct EntryView: View {
    let entry: GameSession.Entry
    @ObservedObject var session: GameSession
    let isLatest: Bool
    var ask: (String) -> Void = { _ in }
    var retouch: (GameSession.Entry) -> Void = { _ in }

    var body: some View {
        switch entry.role {
        case .player:
            Text(entry.text)
                .padding(10)
                .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .dm:
            VStack(alignment: .leading, spacing: 10) {
                if let turn = entry.dmTurn { IllustrationStrip(session: session, entry: entry, turn: turn) }
                let passage = entry.parsed?.body ?? entry.text
                ReadingText(text: passage, lore: session.lore, narrator: session.narrator,
                            active: isLatest && !session.streaming)
                    .contextMenu {
                        Button("Ask about this", systemImage: "questionmark.bubble") { ask(passage) }
                        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = passage }
                        if session.party.yourCall, let who = session.retoucher {
                            Button("That's not what \(who.character.isEmpty ? who.name : who.character) would do",
                                   systemImage: "pencil.line") { retouch(entry) }
                        }
                    }
                if session.isRetouched(entry) {
                    Label("Revised", systemImage: "pencil.line").font(.caption2).foregroundStyle(.secondary)
                }
                if isLatest, session.party.isMultiplayer, session.party.tableMood, !session.streaming {
                    MoodRow(mood: session.party.mood, me: session.choiceVoter, face: { session.faceURL(player: $0, emoji: $1) }) { e in
                        if let id = session.choiceVoter { session.moodReact(e, by: id) }
                    }
                }
                if isLatest, let clock = entry.parsed?.clock {
                    Label(clock, systemImage: "hourglass").font(.caption).foregroundStyle(.orange)
                }
                if isLatest, let rc = session.pendingReconcile {
                    Label("Settling a clash: " + rc.players.map(\.name).joined(separator: " and ") + " answer", systemImage: "arrow.triangle.merge")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if isLatest, let s = session.snapPlayer, let p = session.party.player(s) {
                    SnapBadge(name: p.name, mine: session.playsHere(s))
                }
                if isLatest, let call = session.pendingCall {
                    YourCallCard(character: call.player.character.isEmpty ? call.player.name : call.player.character,
                                 player: call.player.name, text: call.check.text, alternatives: call.check.alternatives,
                                 mine: !session.party.isMultiplayer || session.playsHere(call.player.id),
                                 busy: session.phase == .thinking, canGoOn: session.party.isMultiplayer,
                                 answer: { session.answerCall($0, by: call.player.id) }, goOn: { session.goOnWithCall() })
                }
                let options = session.options(for: entry)
                if let c = session.party.choice, c.turn == entry.id {
                    PartyChoiceCard(choice: c, me: session.choiceVoter,
                                    names: Dictionary(session.party.players.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                                    busy: session.phase == .thinking, canGoOn: true, face: { session.faceURL(player: $0, emoji: $1) },
                                    send: { a in if let id = session.choiceVoter { session.choose(a, by: id) } },
                                    goOn: { session.goOnWithoutThem() })
                } else if !options.isEmpty {
                    if isLatest, let owner = session.optionsOwner(for: entry) {
                        Text("\(owner.character.isEmpty ? owner.name : owner.character)'s options").font(.caption).bold()
                            .foregroundStyle(.secondary)
                    }
                    ForEach(options, id: \.letter) { o in
                        Button { session.choose(o) } label: {
                            HStack(alignment: .top) {
                                Text(o.letter).bold().frame(width: 22)
                                Text(o.text).multilineTextAlignment(.leading)
                                Spacer()
                            }
                            .padding(10)
                            .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .disabled(!isLatest || session.phase == .thinking)
                        .opacity(isLatest ? 1 : 0.5)
                    }
                }
            }
        }
    }
}

/// The picture for a DM turn, with re-illustrate and a swipe through earlier attempts.
/// Apple's Image Playground screen, opened already filled in with the scene, the fixed looks and the
/// reference picture. Whatever the player confirms is saved into the story like any other picture.
private struct AppleImageSheet: ViewModifier {
    @ObservedObject var session: GameSession
    @Environment(\.supportsImagePlayground) private var supported

    func body(content: Content) -> some View {
        let request = session.appleSheet
        content
            .imagePlaygroundSheet(
                isPresented: Binding(get: { request != nil && supported },
                                     set: { if !$0 { session.appleSheet = nil } }),
                concepts: (request?.concepts ?? []).map { ImagePlaygroundConcept.text($0) },
                sourceImage: request?.referenceURL
                    .flatMap { UIImage(contentsOfFile: $0.path) }
                    .map { Image(uiImage: $0) },
                onCompletion: { url in
                    if let request { session.appleSheetFinished(request, imageURL: url) }
                },
                onCancellation: { session.appleSheet = nil }
            )
            .onChange(of: request?.id) { _, id in
                guard id != nil, !supported else { return }
                session.appleSheet = nil
                session.error = "Image Playground isn't available on this iPhone right now. Check that Apple Intelligence is on (Settings > Apple Intelligence & Siri) and its language matches your iPhone's, open Apple's Image Playground app once so it finishes downloading, and check that Screen Time allows Image Creation. Or pick the free web generator in Settings."
            }
    }
}

private struct IllustrationStrip: View {
    @ObservedObject var session: GameSession
    let entry: GameSession.Entry
    let turn: Int
    @State private var pickingFromPC = false

    var body: some View {
        let pics = session.pictures(chapter: session.story.chapter, turn: turn)
        let chosen = pics.first(where: \.chosen) ?? pics.last
        VStack(alignment: .leading, spacing: 6) {
            if pics.count > 1 {
                TabView(selection: Binding(get: { chosen?.id }, set: { id in
                    if let p = pics.first(where: { $0.id == id }) { session.choose(p) }
                })) {
                    ForEach(pics) { p in StoredImage(url: session.imageURL(p), fit: true, viewable: true).tag(Optional(p.id)) }
                }
                .tabViewStyle(.page)
                .frame(height: 280)
            } else if let p = chosen {
                StoredImage(url: session.imageURL(p), fit: true, viewable: true).frame(height: 280)
            }
            if entry.parsed?.scene != nil {
                HStack {
                    if session.illustrating.contains(turn) {
                        ProgressView().controlSize(.small)
                        Text(session.paintStatus(chapter: session.story.chapter, turn: turn)).font(.caption)
                    } else {
                        Button(pics.isEmpty ? "Paint" : "Paint again", systemImage: "paintbrush") {
                            session.illustrate(entry)
                        }
                        .font(.caption)
                        if session.picturesFromPC {
                            Button("From my PC", systemImage: "desktopcomputer") { pickingFromPC = true }
                                .font(.caption)
                        }
                    }
                    if pics.count > 1 { Spacer(); Text("Swipe to pick · \(pics.count) versions").font(.caption2).foregroundStyle(.secondary) }
                }
                .sheet(isPresented: $pickingFromPC) { PCPicturesView(session: session, entry: entry) }
            }
        }
    }
}

struct StoredImage: View {
    let url: URL
    /// Show the whole picture (letterboxed) rather than filling the frame.
    var fit = false
    /// Tap to open it full screen, with zoom and Share (which has Save Image).
    var viewable = false
    @State private var viewing = false

    var body: some View {
        if let ui = UIImage(contentsOfFile: url.path) {
            let picture = Image(uiImage: ui).resizable()
                .aspectRatio(contentMode: fit ? .fit : .fill)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            if viewable {
                picture
                    .contentShape(Rectangle())
                    .onTapGesture { viewing = true }
                    // A sheet rather than a full-screen cover: a cover can end the play screen's narration.
                    .sheet(isPresented: $viewing) { PictureViewer(image: ui) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Opens the picture full screen")
            } else {
                picture
            }
        } else {
            Color.secondary.opacity(0.2).clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

/// One picture on black: pinch or double-tap to zoom, drag to look around, Share to save or send it.
struct PictureViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var settled: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(MagnifyGesture()
                        .onChanged { scale = min(6, max(1, settled * $0.magnification)) }
                        .onEnded { _ in
                            settled = scale
                            if scale <= 1 { reset() }
                        })
                    .gesture(DragGesture()
                        .onChanged { v in
                            offset = CGSize(width: lastOffset.width + v.translation.width,
                                            height: lastOffset.height + v.translation.height)
                        }
                        .onEnded { _ in lastOffset = offset },
                             including: scale > 1 ? .all : .none)       // unzoomed, a swipe down closes it
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(duration: 0.3)) {
                            if scale > 1 { reset() } else { scale = 2.5; settled = 2.5 }
                        }
                    }
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    let picture = Image(uiImage: image)
                    ShareLink(item: picture, preview: SharePreview("Story picture", image: picture))
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationBackground(.black)
    }

    private func reset() {
        scale = 1; settled = 1; offset = .zero; lastOffset = .zero
    }
}

/// Shown over a story that's scrolled up: jumps back to the latest part, with a count of turns that
/// came in meanwhile.
struct JumpToLatestButton: View {
    let newCount: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.down")
                Text(newCount > 0 ? "\(newCount) new" : "Latest")
            }
            .font(.footnote.bold())
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(12)
        .accessibilityLabel("Jump to the latest part of the story")
    }
}

/// Pictures in ComfyUI's output folder on the PC, newest first, to put on a scene by hand
/// (for example one the PC finished long after the app stopped waiting).
private struct PCPicturesView: View {
    @ObservedObject var session: GameSession
    let entry: GameSession.Entry
    @State private var pictures: [PCHelper.PCPicture]?
    @State private var attaching: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let pictures {
                    if pictures.isEmpty {
                        Text("No pictures found. This needs the PC helper running on your PC.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                                ForEach(pictures) { p in
                                    Button {
                                        attaching = p.name
                                        Task {
                                            await session.attachPCPicture(p.name, to: entry)
                                            attaching = nil
                                            dismiss()
                                        }
                                    } label: {
                                        VStack(spacing: 4) {
                                            AsyncImage(url: session.pcPictureURL(p.name)) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: { Color.secondary.opacity(0.2) }
                                            .frame(height: 110).clipShape(RoundedRectangle(cornerRadius: 8))
                                            .overlay { if attaching == p.name { ProgressView() } }
                                            Text(p.modified, style: .relative).font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(attaching != nil)
                                }
                            }
                            .padding()
                        }
                    }
                } else {
                    ProgressView("Asking your PC...")
                }
            }
            .navigationTitle("Pictures on my PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .task { pictures = await session.pcPictures() }
        }
    }
}

/// The pictures on their way, in the order the PC paints them, each with Cancel.
private struct PaintQueueView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if session.artJobs.isEmpty { Text("Nothing is being painted.").foregroundStyle(.secondary) }
                ForEach(Array(session.artJobs.enumerated()), id: \.element.id) { i, job in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(job.key.flatMap { session.visualGuide.entry($0)?.name }.map { "Reference sheet: \($0)" } ?? job.label)
                                .font(.callout).lineLimit(2)
                            Text(i == 0 ? "Painting" : "Queued (\(GameSession.ordinal(i + 1)))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Cancel", role: .destructive) { session.cancelArt(job) }
                            .buttonStyle(.bordered).font(.caption)
                    }
                }
            }
            .navigationTitle("Pictures painting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// The DM's turn while it streams. Only this redraws as words arrive.
private struct LiveTurnText: View {
    @ObservedObject var live: LiveTurn
    let narrator: Narrator

    var body: some View {
        ReadingText(text: TurnParser.parse(Self.withoutPartialTag(live.text.components(separatedBy: "[[")[0])).body,
                    lore: [], narrator: narrator, active: true)
    }

    /// Hides a speaker tag that is still streaming in, like "{mi".
    private static func withoutPartialTag(_ s: String) -> String {
        guard let open = s.lastIndex(of: "{"), !s[open...].contains("}") else { return s }
        return String(s[..<open])
    }
}

/// "Sam wants to join · Allow / Not now" on the story screen, so the host doesn't have to open the Table.
private struct JoinRequestBanner: View {
    @ObservedObject var table: TableHost

    var body: some View {
        ForEach(table.requests) { r in
            HStack {
                Label("\(r.peer.displayName) wants to join", systemImage: "person.badge.plus")
                    .font(.callout).lineLimit(2)
                Spacer()
                Button("Allow") { table.answer(r, allow: true) }.buttonStyle(.borderedProminent)
                Button("Not now") { table.answer(r, allow: false) }.buttonStyle(.bordered)
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(.bar)
        }
    }
}

/// "12 pictures show Mira. Redraw all / from chapter 5 on / not now" after a look or the art style changed,
/// then how many redraws are still on the way. The host's phone only.
private struct RedrawCard: View {
    @ObservedObject var session: GameSession

    var body: some View {
        if let offer = session.redrawOffer {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(offer.title): \(offer.all) picture\(offer.all == 1 ? " shows" : "s show") the old \(offer.key == nil ? "style" : "look").",
                      systemImage: "paintbrush.pointed")
                    .font(.callout)
                Text("Paint them again? That takes \(session.painter) \(session.redrawEstimate(offer.all)) for all of them. The old pictures stay a swipe away.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("All \(offer.all)") { session.redraw(offer, from: nil) }.buttonStyle(.borderedProminent)
                    if offer.fromCount > 0, offer.fromCount < offer.all {
                        Button("From ch. \(offer.from) (\(offer.fromCount))") { session.redraw(offer, from: offer.from) }
                            .buttonStyle(.bordered)
                    }
                    Button("Not now") { session.redrawOffer = nil }.buttonStyle(.bordered)
                }
                .font(.callout)
            }
            .padding(.horizontal).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        } else if session.redrawsLeft > 0 {
            HStack {
                ProgressView().controlSize(.small)
                Text("Painting again: \(session.redrawsLeft) picture\(session.redrawsLeft == 1 ? "" : "s") (\(session.redrawEstimate(session.redrawsLeft)))")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Stop") { session.cancelRedraws() }.font(.caption).buttonStyle(.bordered)
            }
            .padding(.horizontal).padding(.vertical, 6)
            .background(.bar)
        }
    }
}

/// The play screen's "..." menu, the same sections and items on every phone: Talk, Story, Table, This story. Equal when
/// what it shows is the same, so the screen updating (narration moving to the next line or voice) leaves an
/// open menu alone instead of rebuilding it mid-scroll.
private struct StoryMenu: View, Equatable {
    let handsFree: Bool
    let canStepBack: Bool
    let canUndo: Bool
    let me: UUID?                  // the character whose turn it is on this phone, at a multiplayer table
    let canAskFirst: Bool
    let multiplayer: Bool
    let setHandsFree: (Bool) -> Void
    let ask, guide, pictures, undoLast, redoLast, stepBack, players, invite, tableRules: () -> Void
    let privateMessages, secret: (UUID) -> Void
    let askFirst, confess, myCharacter, voices, looks, storyRules, settings: () -> Void

    static func == (a: StoryMenu, b: StoryMenu) -> Bool {
        a.handsFree == b.handsFree && a.canStepBack == b.canStepBack && a.canUndo == b.canUndo
            && a.me == b.me && a.canAskFirst == b.canAskFirst && a.multiplayer == b.multiplayer
    }

    var body: some View {
        Menu {
            Section("Talk") {
                Button("Ask the DM", systemImage: "questionmark.bubble", action: ask)
                Toggle("Hands-free", isOn: Binding(get: { handsFree }, set: setHandsFree))
                Button("Confessional", systemImage: "bubble.left.and.text.bubble.right", action: confess)
            }
            Section("Story") {
                Button("Story guide", systemImage: "book", action: guide)
                Button("Pictures", systemImage: "photo.stack", action: pictures)
                // Always listed, greyed out until there's something to go back to, so the menu keeps its shape.
                Button("Undo last turn", systemImage: "arrow.uturn.backward", action: undoLast).disabled(!canUndo || !canStepBack)
                Button("New DM reply", systemImage: "arrow.clockwise", action: redoLast).disabled(!canUndo || !canStepBack)
                Button("Go back further...", systemImage: "clock.arrow.circlepath", action: stepBack).disabled(!canUndo || !canStepBack)
            }
            Section("Table") {
                Button("Players", systemImage: "person.3", action: players)
                Button("Invite", systemImage: "person.crop.circle.badge.plus", action: invite)
                if multiplayer {
                    Button("Table rules", systemImage: "slider.horizontal.3", action: tableRules)
                }
                Button("My character", systemImage: "person.crop.square", action: myCharacter)
                // The same as on a joined phone, for the character whose turn it is on this phone.
                if let me {
                    Button("Private messages", systemImage: "lock") { privateMessages(me) }
                    Button("Secret move", systemImage: "eye.slash") { secret(me) }
                    // Host only: the next stretch of story time waits for everyone's plans.
                    if canAskFirst {
                        Button("Ask everyone first", systemImage: "person.3.sequence", action: askFirst)
                    }
                }
            }
            Section("This story") {
                Button("Voices", systemImage: "person.wave.2", action: voices)
                Button("Looks", systemImage: "paintpalette", action: looks)
                Button("Story rules", systemImage: "checklist", action: storyRules)
                Button("App settings", systemImage: "gearshape", action: settings)
            }
        } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("Story menu") }
    }
}
