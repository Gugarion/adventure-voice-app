import SwiftUI
import ImagePlayground

struct PlayView: View {
    @StateObject var session: GameSession
    @State private var atBottom = true
    @State private var followingTurn = false       // a turn started streaming while the reader was at the latest
    @State private var codexAt: CodexStart?             // the Codex, and where it opens
    @State private var countWhenLeft = 0
    @State private var setupOpen = false           // session zero's turns shown above Chapter 1
    @State private var showVoices = false
    @State private var showParty = false
    @State private var showInvite = false
    @State private var showTableRules = false
    @State private var showUniverseUpdate = false
    @State private var universe = StoryMenu.Universe.none   // whether the story can update from its universe
    @State private var showMyCharacter = false
    @State private var showTheme = false
    @State private var stageWanted: Bool?              // whether this chapter has a stage (SceneStageRules.restingMode)
    @State private var cover: StageContent.Picture?    // the universe's own picture, for the lobby and session zero
    @AppStorage("smallPicture") private var smallPicture = false
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var tableTheme: TableTheme?         // the story's theme, read when the story opens and kept here
    @State private var asking: AskRequest?
    @State private var showSettings = false
    @EnvironmentObject private var settings: AppSettings
    @State private var loreShown: LoreLink?
    @State private var lookShown: VisualEntry?         // a look opened from a notice (its sheet, a new sheet to compare)
    @State private var scrollTarget: Int?              // a turn a notice took the reader to
    @FocusState private var typing: Bool
    @State private var confirmLeave = false
    @State private var showRewind = false
    @State private var confirmLast: (redo: Bool, entry: RewindEntry)?
    @State private var undoReason = ""
    @State private var retouching: GameSession.Entry?
    @State private var showConfess = false
    @State private var editingArc: ArcTarget?
    @Environment(\.windows) private var windows
    @State private var showCommands = false
    @State private var statsAsked = false
    @AccessibilityFocusState private var focusedTurn: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    /// Other phones are at this story's table (nearby, or over iCloud).
    private var tableOpen: Bool { session.table.isOpen || session.cloud.isConnected }

    struct LoreLink: Identifiable { let id: String }      // a world entry opened from a name in the story
    struct ArcTarget: Identifiable { let id: UUID }

    @ViewBuilder private func row(_ entry: GameSession.Entry, names: [String: String], sheets: [String: URL], links: [NameLink],
                                  replies: [Int: String]) -> some View {
        let isLatest = entry.id == session.latestDMTurn?.id
        if entry.role == .player {
            MoveView(entry: entry).equatable()
        } else if isLatest || session.party.choice?.turn == entry.id {
            EntryView(entry: entry, session: session, names: names, sheets: sheets, links: links, isLatest: isLatest,
                      ask: { asking = AskRequest(about: $0) },
                      pictures: pictureActions, retouch: { retouching = $0 }, skip: { windows.ask(SkipConfirmation.question { session.requestSkip(by: session.party.active?.id) }) })
        } else {
            pastTurn(entry, names: names, sheets: sheets, links: links, reply: replies[entry.id])
        }
    }

    private func pastTurn(_ entry: GameSession.Entry, names: [String: String], sheets: [String: URL], links: [NameLink],
                          reply: String?) -> some View {
        let options = session.options(for: entry)
        let reactions = options.isEmpty ? [:] : session.optionReactions.filter { $0.key.hasPrefix("\(entry.id):") }
        let players = reactions.isEmpty ? [] : session.party.players
        let speaks = entry.parsed?.speech.isEmpty == false
        return PastTurnView(entry: entry, names: speaks ? names : [:], sheets: speaks ? sheets : [:], links: links,
                            narrator: session.phoneNarrator, options: options, reply: reply, revised: session.isRetouched(entry),
                            reviseTitle: session.reviseTitle, reactions: reactions,
                            players: Dictionary(players.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                            faces: reactions.isEmpty ? [:] : session.faceRecipes,
                            drawn: entry.dmTurn.map { session.pictures(chapter: session.story.chapter, turn: $0) } ?? [],
                            pictures: pictureActions(entry),
                            ask: { asking = AskRequest(about: $0) }, retouch: { retouching = entry }, readAgain: { session.speak(entry) })
            .equatable()
    }

    private func entryView(_ entry: GameSession.Entry, names: [String: String], sheets: [String: URL], links: [NameLink],
                           replies: [Int: String]) -> some View {
        // Always one view, whichever of the three it holds, so a turn that's no longer the latest keeps its place.
        VStack(alignment: .leading, spacing: 0) { row(entry, names: names, sheets: sheets, links: links, replies: replies) }
            .id(entry.id)
            .stageRow(entry.id)
            .accessibilityFocused($focusedTurn, equals: entry.id)
    }

    // MARK: The stage

    /// The story as this phone shows it now, for the stage to tell which part is being read.
    private var stageRows: [SceneStageRules.Row] {
        GameSession.stageRows((setupOpen ? GameSession.setupEntries(session.entries) : []) + GameSession.storyEntries(session.entries))
    }

    private var chapterHasPicture: Bool { session.illustrations.contains { $0.chapter == session.story.chapter } }

    /// Pictures come by themselves, or this chapter already has one or is getting one.
    private var picturesExpected: Bool {
        (settings.autoIllustrate && settings.backendKind.isAutomatic) || chapterHasPicture || !session.illustrating.isEmpty
    }

    private var stageResting: SceneStageRules.Mode {
        SceneStageRules.restingMode(wanted: stageWanted ?? picturesExpected, small: smallPicture,
                                    accessibilityText: textSize.isAccessibilitySize,
                                    gathering: session.inLobby || session.sessionZero.isRunning)
    }

    /// Read when the screen opens, not on every redraw: it comes from the universe's file.
    private func readCover() {
        cover = session.store.universe(session.story.universeID).map {
            StageContent.Picture(url: session.store.seedDir($0).appendingPathComponent("cover.jpg"), caption: $0.name)
        }
    }

    private func stageContent(_ section: SceneStageRules.Section?, in sections: [SceneStageRules.Section], faulty: Set<PictureFile>,
                              names: [String: String], sheets: [String: URL], cards: [WorldCard]) -> StageContent {
        let chapter = session.story.chapter
        var content = StageContent(title: "Chapter \(chapter)")
        if session.inLobby || session.sessionZero.isRunning {
            content.title = session.story.title
            if let cover, readable(cover.url) { content.picture = cover }
        }
        func readable(_ url: URL) -> Bool { PictureLoader.shared.file(at: url).map { !faulty.contains($0) } ?? false }
        func inUse(_ turn: Int) -> URL? {
            RepaintRules.current(session.pictures(chapter: chapter, turn: turn)).map { session.imageURL($0) }
        }
        let turn = SceneStageRules.pictureTurn(for: section, in: sections) { t in
            inUse(t).map(readable) ?? false
        }
        if let turn, let url = inUse(turn), let shown = session.entries.first(where: { $0.role == .dm && $0.dmTurn == turn }) {
            content.picture = StageContent.Picture(url: url, caption: SceneStageRules.caption(shown.parsed?.body ?? shown.text))
        }
        if let section, let entry = session.entries.first(where: { $0.id == section.id }) {
            if let own = entry.dmTurn, session.illustrating.contains(own) { content.status = session.paintStatus(chapter: chapter, turn: own) }
            content.actions = pictureActions(entry)
            content.openCodex = { codexAt = .contents }
            content.speakers = SpeechLines.speakers(entry.parsed?.speech ?? [], known: names).map { key in
                let name = names[key] ?? ""
                return StageContent.Speaker(id: key, name: name, sheet: sheets[key]) {
                    // A look without an entry has its own page, under the key as the guide writes it.
                    let page = SpeechLines.page(of: key, name: name, in: cards)
                        ?? "guide:" + (session.visualGuide.entries.first { $0.key.lowercased() == key }?.key ?? key)
                    loreShown = LoreLink(id: page)
                }
            }
        }
        return content
    }

    /// What can be done with a turn's picture: the stage's menu and the turn's own "..." menu.
    private func pictureActions(_ entry: GameSession.Entry) -> PictureActions {
        guard let turn = entry.dmTurn else { return PictureActions() }
        let chapter = session.story.chapter
        let pics = session.pictures(chapter: chapter, turn: turn)
        let current = RepaintRules.current(pics)
        var actions = PictureActions()
        if let current, let draft = RepaintRules.draft(pics) {
            let about = SceneStageRules.caption(entry.parsed?.body ?? entry.text)
            actions.compare = {
                windows.show {
                    RepaintCompareWindow(now: session.imageURL(current), new: session.imageURL(draft), description: about) {
                        session.keepRepaint(new: $0, chapter: chapter, turn: turn)
                    }
                }
            }
        }
        guard entry.parsed?.scene != nil, !session.illustrating.contains(turn) else { return actions }
        actions.paint = (title: current == nil ? "Paint" : "Paint again", run: {
            if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
            if current != nil { PhoneStats.used(.redoPicture) }
            session.illustrate(entry)
        })
        if session.picturesFromPC { actions.fromPC = { windows.show { PCPicturesView(session: session, entry: entry) } } }
        // A kept wide shot of a place that can take another view.
        if let current, SceneShotRules.shot(current.shot) == .wide, let key = current.place, session.canAddView(key) {
            actions.keepAsView = {
                windows.show {
                    ViewNameWindow(title: "Keep as a view", button: "Keep", start: "") { session.keepAsView(current, label: $0) }
                }
            }
        }
        return actions
    }

    var body: some View {
        VStack(spacing: 0) {
            let sections = SceneStageRules.sections(stageRows)
            // What this phone may know, worked out once for all the turns.
            let cards = session.hostWorldCards
            let speakers = session.speakers(for: cards), links = WorldWire.nameLinks(cards)
            let names = speakers.names, sheets = speakers.sheets.mapValues { session.imageURL(file: $0) }
            let replies = GameSession.replies(session.entries)
            StoryPage(sections: sections, resting: stageResting, typing: typing, atBottom: atBottom,
                      stage: { stageContent($0, in: sections, faulty: $1, names: names, sheets: sheets, cards: cards) }) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {            // not lazy: see storyEnds
                            if session.inLobby {
                                LobbyCard(players: session.party.players.map { (name: $0.name, here: $0.present, ownPhone: !session.playsHere($0.id)) },
                                          invite: { showInvite = true }, start: { session.startFromLobby() })
                                    .tourSpot(.invite, active: !session.party.isMultiplayer)   // else it's in the players' row
                            }
                            // Session zero isn't part of Chapter 1: once the story begins it folds away under its own heading.
                            let setup = GameSession.setupEntries(session.entries)
                            if !setup.isEmpty {
                                SessionZeroFold(open: $setupOpen)
                                if setupOpen { ForEach(setup) { entry in entryView(entry, names: names, sheets: sheets, links: links, replies: replies) } }
                                Text("Chapter \(session.story.chapter)").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            } else if session.sessionZero.isRunning {
                                Text("Session zero").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            }
                            ForEach(GameSession.storyEntries(session.entries)) { entry in
                                entryView(entry, names: names, sheets: sheets, links: links, replies: replies)
                            }
                            if session.streaming {
                                LiveTurnText(live: session.live, names: names, sheets: sheets, narrator: session.phoneNarrator).id("live")
                            } else if session.phase == .thinking {
                                ProgressView("The DM is thinking...").id("live")
                            }
                            if session.awaitingNextChapter && session.phase != .thinking && session.party.isMultiplayer {
                                CrawlCard(chapter: session.story.chapter, awards: session.crawlAwards)
                            }
                            if session.awaitingNextChapter && session.phase == .idle {
                                Button("Begin Chapter \(session.story.chapter + 1)") { session.beginNextChapter() }
                                    .pill(prominent: true)
                                    .frame(maxWidth: .infinity)
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding()
                        .storyEnds(atBottom: $atBottom) { countWhenLeft = session.entries.count }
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
                                withAnimation(reduceMotion ? nil : .default) {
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
                        // VoiceOver hears that a turn arrived and moves to it.
                        if now > before, UIAccessibility.isVoiceOverRunning, let last = session.entries.last, last.role == .dm {
                            UIAccessibility.post(notification: .announcement, argument: "New turn")
                            focusedTurn = last.id
                        }
                        if now < before {
                            // The story stepped back. Let the turns that went leave, then jump once without
                            // animation: there's nothing to scroll past.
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
                        withAnimation(reduceMotion ? nil : .default) {
                            if last.role == .dm { proxy.scrollTo(last.id, anchor: .top) } else { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                    }
                    // A notice about a scene's picture takes the reader to its turn.
                    .onChange(of: scrollTarget) { _, id in
                        guard let id else { return }
                        scrollTarget = nil
                        withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .top) }
                    }
                    // A turn streaming in shows from its start; the reader scrolls on from there.
                    .onChange(of: session.streaming) { _, streaming in
                        if streaming && atBottom { followingTurn = true; withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo("live", anchor: .top) } }
                    }
                }
            } floating: {
                JoinRequestBanner(table: session.phoneTable)
                RedrawCard(session: session)
            }

            interviewPanel
            controls
        }
        .tourCard()                                    // a guided tour's step, above the story (TourViews)
        .navigationTitle(session.story.title)          // the chapter is at the top of the story menu
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Built only from the few values it shows, so narration moving on doesn't rebuild it while it's open.
            Button("Codex", systemImage: "books.vertical") { PhoneStats.used(.codex); codexAt = .contents }
                .tourSpot(.codex)
            StoryMenu(place: SessionZero.label(chapter: session.story.chapter, complete: false, setup: session.sessionZero.isRunning), unread: localUnread, handsFree: session.handsFreeActive, canStepBack: session.rewindList.last != nil, canUndo: session.canUndo,
                      me: session.party.isMultiplayer ? session.party.active?.id : nil, canAskFirst: session.party.mode != .plan,
                      multiplayer: session.party.isMultiplayer, universe: universe,
                      setHandsFree: { session.handsFreeActive = $0 },
                      ask: { asking = AskRequest() },
                      undoLast: { if let last = session.rewindList.last { confirmLast = (false, last) } },
                      redoLast: { if let last = session.rewindList.last { confirmLast = (true, last) } },
                      stepBack: { showRewind = true }, players: { if !noFriendsInTutorial() { showParty = true } },
                      invite: { if !noFriendsInTutorial() { showInvite = true } }, tableRules: { showTableRules = true },
                      privateMessages: { id in session.privateScreen = GameSession.PrivateScreen(playerID: id) },
                      secret: { id in session.openSecret(for: id) }, askFirst: { session.askEveryoneFirst() },
                      confess: { showConfess = true }, skip: { windows.ask(SkipConfirmation.question { session.requestSkip(by: session.party.active?.id) }) },
                      commands: { showCommands = true }, myCharacter: { showMyCharacter = true },
                      voices: { showVoices = true }, settings: { showSettings = true },
                      theme: { showTheme = true }, universeUpdate: { showUniverseUpdate = true })
                .equatable()
                .tourSpot(.storyMenu)
        }
        // Leaving the story closes a table other phones are playing at, so ask first.
        .navigationBarBackButtonHidden(tableOpen)
        .toolbar {
            if tableOpen {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.left") { confirmLeave = true }
                }
            }
        }
        // The stage is settled when the screen opens and when a chapter begins; after that only a picture that was
        // asked for brings it, never takes it away.
        .onAppear { if stageWanted == nil { stageWanted = picturesExpected } }
        .onChange(of: session.story.universeID, initial: true) { _, _ in readCover() }
        .onChange(of: session.story.chapter) { _, _ in stageWanted = picturesExpected }
        .onChange(of: picturesExpected) { _, now in if now { stageWanted = true } }
        // Each phone is asked once about anonymous stats, after its player's first chapter ends.
        .onChange(of: session.awaitingNextChapter) { _, done in if done { askAboutStats() } }
        .onAppear { if session.awaitingNextChapter { askAboutStats() } }
        .onAppear(perform: checkUniverse)
        // A chime and a tap when something new waits on a player on this phone (WaitingCue).
        .onChange(of: session.waitingHere) { old, new in
            if WaitingCue.shouldCue(before: old, now: new) { TableCue.play(reading: session.phase == .speaking, quiet: session.phoneNarrator.quiet) }
        }
        .window(isPresented: $showRewind) { RewindListView(session: session) }
        .alert(confirmLast?.redo == true ? "Ask the DM for a new reply?" : "Undo the last turn?",
               isPresented: Binding(get: { confirmLast != nil }, set: { if !$0 { confirmLast = nil } })) {
            TextField("Why? (optional, helps the DM)", text: $undoReason)
            if let c = confirmLast {
                Button(c.redo ? "New reply" : "Undo", role: .destructive) {
                    // Let the alert finish closing before the story is rebuilt.
                    let id = c.entry.id, redo = c.redo, reason = undoReason
                    undoReason = ""
                    PhoneStats.used(.rewind)
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        session.requestUndo(to: id, redo: redo, reason: reason)
                    }
                }
            }
            Button("Cancel", role: .cancel) { undoReason = "" }
        } message: {
            if let c = confirmLast {
                if c.entry.applied == true {
                    Text(c.redo ? "The DM answers the same changes again. There's no going back to the old answer."
                                : "Goes back to before Apply now: the options before it come back, and the changes wait for the DM again. There's no redo.")
                } else {
                    Text(c.redo ? "The DM's reply to \u{201C}\(c.entry.label)\u{201D} is replaced with a new one. There's no going back to the old one."
                                : "Goes back to before \u{201C}\(c.entry.label)\u{201D}, with your words back in the text box. There's no redo.")
                }
            }
        }
        .confirmationDialog("Leave the story?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave and close the table", role: .destructive) { dismiss() }
            Button("Stay", role: .cancel) {}
        } message: {
            Text("Players on other phones are connected. Leaving closes the table for them until you open the story again.")
        }
        .window(item: $asking) { AskDMView(session: session, request: $0) }
        .window(item: $codexAt) { CodexView(session: session, start: $0) }
        .window(isPresented: $showSettings, onDismiss: session.settingsChanged) { SettingsView(inStory: true, story: session.story).environmentObject(settings) }
        .window(item: $loreShown) { NamePageWindow(session: session, target: .name($0.id)) }
        .window(item: $lookShown) { LookEditor(session: session, entry: $0) }
        .window(isPresented: $showVoices) { CastVoicesView(session: session) }
        .window(isPresented: $showParty, onDismiss: reofferPrivateScreen) { PartyView(session: session) }
        .window(isPresented: $showMyCharacter) { MyCharacterSheet(session: session) }
        .window(isPresented: $showInvite) { InviteSheet(session: session) }
        .window(isPresented: $showTableRules) { HostTableRulesPage(session: session) }
        .window(isPresented: $showUniverseUpdate, onDismiss: checkUniverse) { UniverseUpdateView(session: session) }
        .window(item: $session.privateScreen) { PrivateScreenView(session: session, screen: $0).presentationDetents([.large]) }
        .window(isPresented: $showConfess) {
            ConfessionalSheet(character: session.retoucher.map { $0.character.isEmpty ? $0.name : $0.character } ?? "your character",
                              earlier: session.confessionals(by: session.retoucher?.id)) {
                session.confess($0, by: session.retoucher?.id)
            }
        }
        .window(item: $retouching) { e in
            RetouchSheet(character: session.retoucher.map { $0.character.isEmpty ? $0.name : $0.character } ?? "your character",
                         canChangeOutcome: session.canChangeOutcome(e)) { fix, outcome in
                session.retouch(e.id, fix: fix, outcome: outcome, by: session.retoucher?.id)
            }
        }
        // Offered from the status strip, never opened by itself.
        .window(item: $editingArc) { t in
            if let p = session.party.player(t.id) {
                ArcCardEditor(character: p.character, others: session.arcOthers(for: p.id), card: p.arc,
                              suggested: session.suggestedArc(for: p.id)) { session.setArc($0, for: p.id) }
            }
        }
        .window(isPresented: $showCommands) { CommandsSheet(showHost: true) }
        .modifier(AppleImageSheet(session: session))
        .window(isPresented: $showTheme) {
            StoryThemeView(storyID: session.story.id, multiplayer: session.party.isMultiplayer, table: tableTheme) {
                tableTheme = $0
                session.saveTableTheme($0)
            }
        }
        .storyThemed(story: session.story.id, table: tableTheme)   // this screen and its windows (ThemeChoice)
        .onReceive(NotificationCenter.default.publisher(for: GameSession.themeChanged)) { n in
            if n.object as? UUID == session.story.id { tableTheme = session.tableTheme }
        }
        .onAppear {
            tableTheme = session.tableTheme
            UIApplication.shared.isIdleTimerDisabled = true   // keep the screen on while playing
            StorySync.openStory = session.story.id
            session.start()
            if session.inLobby || tableOpen { startHostTour() }
        }
        // The host's tour, the first time this phone hosts friends (GuidedTours).
        .onChange(of: session.inLobby || tableOpen) { _, hosting in if hosting { startHostTour() } }
        // A tour step may wait for the player to pick an option or send their own words.
        .onChange(of: session.entries.last?.id) { _, _ in reportTourEvent() }
        .onDisappear {
            TourGuide.shared.leave(.host)
            UIApplication.shared.isIdleTimerDisabled = false
            session.stopAll()
            session.phoneTable.close()
            session.phoneCloud.disconnect()
            TableActivityController.shared.end()
            StorySync.openStory = nil
            Task { await StorySync.shared.sync() }
        }
    }


    /// A private character interview for a player on this phone, while one runs. The answer goes in the text
    /// box below, as the player whose turn it is on this phone.
    @ViewBuilder
    private var interviewPanel: some View {
        let party = session.party
        let local = party.players.filter { party.interviews[$0.id.uuidString] != nil && session.playsHere($0.id) }
        if let p = local.first(where: { $0.id == party.active?.id }) ?? local.first, let i = party.interviews[p.id.uuidString] {
            let creating = party.players.filter { party.interviews[$0.id.uuidString]?.done == false }.map(\.name)
            InterviewPanel(player: p.name, lines: i.lines.map { InterviewLine(dm: $0.dm, text: $0.dm ? LobbyRules.visible($0.text) : $0.text) },
                           thinking: session.interviewThinking.contains(p.id), done: i.done, creating: creating,
                           choosePlayer: interviewSwitch(local, shown: p.id),
                           send: { session.interviewAnswer($0, by: p.id) })
                .padding(.horizontal).padding(.top, 4)
            if session.party.interviewsStart && session.interviewsRunning {
                Button { session.finishInterviews(force: true) } label: { FitLabel.goOn() }
                    .pill().padding(.horizontal)
            }
        }
    }

    /// On a shared phone: answer as the player shown, or switch to another player's interview.
    private func interviewSwitch(_ local: [PartyPlayer], shown: UUID) -> AnyView? {
        if shown != session.party.active?.id {
            return AnyView(Button("Answer as \(session.party.player(shown)?.name ?? "them")") { session.setActive(shown) }
                .pill())
        }
        guard local.count > 1 else { return nil }
        return AnyView(Menu("Switch") {
            ForEach(local) { q in Button(q.name) { session.setActive(q.id) } }
        })
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HostStatusStrip(session: session, open: open, openArc: { editingArc = ArcTarget(id: $0) })
            if session.party.isMultiplayer { PartyBar(session: session, invite: { if !noFriendsInTutorial() { showInvite = true } }).tourSpot(.partyBar) }
            if session.phase == .listening {
                HStack(alignment: .top) {
                    Text(session.phoneListener.transcript.isEmpty ? "Listening..." : session.phoneListener.transcript)
                        .font(.callout).foregroundStyle(.secondary).lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Cancel", role: .cancel) { PhoneStats.used(.listenCancelled); session.stopListening() }
                        .pill()
                    if !session.phoneListener.transcript.isEmpty {
                        Button("Send") { session.phoneListener.finish() }
                            .pill(prominent: true)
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
                        Button("Send now") { session.sendPendingNow() }.pill(prominent: true)
                    }
                    .pill()
                    .font(.footnote)
                }
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
            } else if session.listenSoon {
                HStack {
                    Text("Listening in a moment...").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Not now") { session.cancelAutoListen() }.pill()
                }
                .font(.footnote)
            }
            HStack(spacing: 10) {
                TextField(placeholder, text: $session.draft.turnLimited, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .focused($typing)
                    .onSubmit(session.sendDraft)
                    .tourSpot(.typeBox)
                    .onChange(of: typing) { _, on in
                        guard on else { return }
                        if session.pendingSend != nil { session.editPendingSend() }
                        session.stopListening()
                    }
                if !session.draft.isEmpty {
                    Button { session.sendDraft() } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(session.phase == .thinking || TypedText.isOverLimit(session.draft))
                        .accessibilityLabel("Send")
                }
                MicButton(state: micState, handsFree: session.handsFreeActive, disabled: session.phase == .thinking,
                          tap: micTapped, setHandsFree: { session.handsFreeActive = $0 })
                    .tourSpot(.mic)
            }
            .waitingGlow(!session.waitingHere.isDisjoint(with: [.turn, .move]), cornerRadius: 10)
            TurnLimitCounter(text: session.draft)
        }
        .padding()
        .background(.bar)
    }

    /// Nobody can join the tutorial story: the menu's Invite and Players say so instead.
    /// Opens what a tapped notice names. A scene's picture opens at its turn in this chapter, or on its own when
    /// it's from an earlier one; anything gone since opens the list it was in.
    private func open(_ link: NoticeLink) {
        switch link {
        case .scene(let chapter, let turn):
            if chapter == session.story.chapter, let e = session.entries.first(where: { $0.dmTurn == turn && $0.role == .dm }) {
                if e.setup { setupOpen = true }
                scrollTarget = e.id
            } else if let p = RepaintRules.current(session.pictures(chapter: chapter, turn: turn)),
                      let image = UIImage(contentsOfFile: session.imageURL(p).path) {
                windows.show { PictureViewer(image: image) }
            } else {
                windows.show { MemoriesView(session: session) }
            }
        case .look(let key):
            if let e = session.hostLooks.first(where: { $0.key == key }) { lookShown = e } else { windows.show { LookChecksView(session: session) } }
        case .looks: windows.show { LookChecksView(session: session) }
        case .world(let id): loreShown = LoreLink(id: id)
        case .painting: windows.show { PaintQueueView(session: session) }
        case .storySoFar: codexAt = .storySoFar
        case .settings: showSettings = true
        }
    }

    private func noFriendsInTutorial() -> Bool {
        guard session.isTutorial else { return false }
        session.notice = TutorialOnPhone.noFriends
        return true
    }

    private func startHostTour() {
        guard !session.isTutorial else { return }
        TourGuide.shared.trigger(.startedHosting)
    }

    /// Tells a running tour what the latest entry was: a new DM turn, or a move (an option or the player's words).
    private func reportTourEvent() {
        guard TourGuide.shared.run != nil, let event = session.tourEvent else { return }
        TourGuide.shared.happened(event)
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

    /// Private messages waiting for players on this phone.
    private var localUnread: Int {
        session.party.players.filter { !session.table.hasPhone($0.id) && $0.deviceID == nil }.reduce(0) { $0 + $1.unread.count }
    }

    private var placeholder: String {
        let party = session.party
        if let p = party.active, party.interviews[p.id.uuidString]?.done == false, session.playsHere(p.id) {
            return "\(p.name), your answer to the DM"
        }
        guard party.isMultiplayer, let p = party.active else { return "Type anything, or tap the mic" }
        return party.mode.collectsMoves ? "\(p.name), what's your move?" : "\(p.name), type or tap the mic"
    }

    private var micState: MicButton.Mode {
        switch session.phase {
        case .listening: return .listening
        case .speaking: return .reading
        default: return .idle
        }
    }

    /// Whether the story menu offers Update from universe, and whether a newer version waits. Read once when the
    /// story opens and after the update window closes, not on every redraw.
    private func checkUniverse() {
        guard session.store.planting(for: session.story) != nil else { universe = .none; return }
        universe = session.store.universeUpdateWaiting(for: session.story) ? .newer : .planted
    }

    /// The one-time question about anonymous stats, at the end of a chapter, if this phone hasn't answered yet.
    private func askAboutStats() {
        guard !statsAsked, PhoneStats.model.consent == .notAsked else { return }
        statsAsked = true
        windows.show { StatsQuestionView(model: PhoneStats.model) }
    }

    private func micTapped() {
        switch session.phase {
        case .listening: session.phoneListener.finish()
        case .speaking: session.stopReading()
        default: session.listen()
        }
    }
}

/// A player's move, or how a vote ended.
private struct MoveView: View, Equatable {
    let entry: GameSession.Entry

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let result = entry.result {
                ChoiceResultCard(result: result)
            } else {
                Text(entry.text)
                    .padding(10)
                    .background(.theme(.accent, 0.18), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            // The fate check drawn for this move, before the DM wrote what happened.
            if let fate = entry.fate {
                Text(FateCheck.shown(fate))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

/// An earlier DM turn. A long chapter has every turn on the page, so it holds only values and is drawn again only
/// when one of them changes (use with `.equatable()`).
private struct PastTurnView: View, Equatable {
    let entry: GameSession.Entry
    let names: [String: String]
    let sheets: [String: URL]
    let links: [NameLink]
    let narrator: Narrator
    let options: [TurnOption]
    let reply: String?                      // the move that answered it
    let revised: Bool
    let reviseTitle: String?
    let reactions: [String: [String]]       // the ones left on this turn's options
    let players: [UUID: String]
    let faces: [String: FaceRecipe]
    let drawn: [Illustration]               // its pictures: what `pictures` works on
    let pictures: PictureActions
    let ask: (String) -> Void
    let retouch: () -> Void
    let readAgain: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.entry == b.entry && a.names == b.names && a.sheets == b.sheets && a.links == b.links && a.narrator === b.narrator
            && a.options == b.options && a.reply == b.reply && a.revised == b.revised && a.reviseTitle == b.reviseTitle
            && a.reactions == b.reactions && a.players == b.players && a.faces == b.faces && a.drawn == b.drawn
            && a.pictures.offers == b.pictures.offers
    }

    var body: some View {
        let passage = entry.parsed?.body ?? entry.text
        VStack(alignment: .leading, spacing: 10) {
            TurnText(text: passage, speech: entry.parsed?.speech ?? [], names: names, sheets: sheets, links: links,
                     narrator: narrator, active: false, identifier: entry.dmTurn.map { "storyTurn\($0)" } ?? "")
                .equatable()
                .passageMenu(passage, ask: ask, revise: revise)
            DMNoteLines(notes: entry.notes)
            TurnActionsMenu(ask: { ask(passage) }, copy: { UIPasteboard.general.string = passage }, revise: revise,
                            pictures: pictures, readAgain: readAgain, report: passage)
            if revised { RevisedLabel() }
            if let picked = reply.flatMap({ TurnOption.picked(options, reply: $0) }) {
                // Older turns keep only what was picked, as one line.
                Label("\(picked.letter)) \(picked.text)", systemImage: "checkmark")
                    .font(.callout).foregroundStyle(.secondary)
            }
            PastOptionReactions(all: reactions, turn: entry.id, names: players, face: { faces[$0] })
        }
    }

    private var revise: (title: String, run: () -> Void)? { reviseTitle.map { (title: $0, run: retouch) } }
}

private extension View {
    /// What a long press on a passage offers.
    func passageMenu(_ passage: String, ask: @escaping (String) -> Void, revise: (title: String, run: () -> Void)?) -> some View {
        // Exempt from row actions (RowActionRulesTests): the visible TurnActionsMenu carries the same actions.
        contextMenu {
            Button("Ask about this", systemImage: "questionmark.bubble") { ask(passage) }
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = passage }
            if let revise { Button(revise.title, systemImage: "pencil.line", action: revise.run) }
        }
    }
}

private struct RevisedLabel: View {
    var body: some View {
        Label("Revised", systemImage: "pencil.line").font(.caption2).foregroundStyle(.secondary)
    }
}

private extension GameSession {
    /// "That's not what Mara would do", when Your call is on and someone here plays.
    var reviseTitle: String? {
        guard party.yourCall, let who = retoucher else { return nil }
        return "That's not what \(who.character.isEmpty ? who.name : who.character) would do"
    }
}

/// The DM's latest turn, or the one a Party choice is open on, with everything the table can do there.
private struct EntryView: View {
    let entry: GameSession.Entry
    @ObservedObject var session: GameSession
    let names: [String: String]             // the speakers this phone may know, by key
    let sheets: [String: URL]               // the sheets their faces are cut from
    let links: [NameLink]                   // world names the text may open
    let isLatest: Bool
    var ask: (String) -> Void = { _ in }
    var pictures: (GameSession.Entry) -> PictureActions = { _ in PictureActions() }
    var retouch: (GameSession.Entry) -> Void = { _ in }
    var skip: () -> Void = {}

    private var stopReading: (() -> Void)? {
        guard isLatest && session.phase == .speaking else { return nil }
        let s = session
        return { s.stopReading() }
    }

    private var skipAction: (() -> Void)? {
        guard isLatest && session.party.isMultiplayer && session.party.skipVote == nil else { return nil }
        return skip
    }

    private var revise: (title: String, run: () -> Void)? {
        let e = entry
        return session.reviseTitle.map { (title: $0, run: { retouch(e) }) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let passage = entry.parsed?.body ?? entry.text
            let speech = entry.parsed?.speech ?? []
            TurnText(text: passage, speech: speech, names: speech.isEmpty ? [:] : names,
                     sheets: speech.isEmpty ? [:] : sheets,
                     links: links, narrator: session.phoneNarrator, active: isLatest && !session.streaming,
                     identifier: entry.dmTurn.map { "storyTurn\($0)" } ?? "")
                .equatable()
                .tourSpot(.story, active: isLatest)
                .passageMenu(passage, ask: ask, revise: revise)
            DMNoteLines(notes: entry.notes)
            if !(isLatest && session.streaming) {
                TurnActionsMenu(ask: { ask(passage) }, copy: { UIPasteboard.general.string = passage }, revise: revise,
                                pictures: pictures(entry),
                                readAgain: { session.speak(entry) }, stopReading: stopReading, skip: skipAction,
                                report: passage)
            }
            if session.isRetouched(entry) { RevisedLabel() }
            if isLatest, session.party.isMultiplayer, session.party.tableMood, !session.streaming {
                MoodRow(mood: session.party.mood, me: session.choiceVoter,
                        names: Dictionary(session.party.players.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                        face: { session.faceRecipe(player: $0) }) { e in
                    if let id = session.choiceVoter { session.moodReact(e, by: id) }
                }
            }
            if isLatest, let clock = entry.parsed?.clock {
                Label(clock, systemImage: "hourglass").font(.caption).foregroundStyle(.theme(.accent))
            }
            if isLatest, let rc = session.pendingReconcile {
                Label("Settling a clash: " + rc.players.map(\.name).joined(separator: " and ") + " answer", systemImage: "arrow.triangle.merge")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if isLatest, let s = session.snapPlayer, let p = session.party.player(s) {
                SnapBadge(name: p.name, mine: session.playsHere(s))
            }
            // Every table decision sits here, under the latest turn: the skip and style votes, the plan to
            // react to, then Your call and the Party choice.
            if isLatest, session.party.isMultiplayer { TableVotes(session: session) }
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
                                busy: session.phase == .thinking, canGoOn: true, face: { session.faceRecipe(player: $0) },
                                send: { a in if let id = session.choiceVoter { session.choose(a, by: id) } },
                                goOn: { session.goOnWithoutThem() })
            } else if !options.isEmpty {
                if isLatest, let owner = session.optionsOwner(for: entry) {
                    Text("\(owner.character.isEmpty ? owner.name : owner.character)'s options").font(.caption).bold()
                        .foregroundStyle(.secondary)
                }
                // At a table with friends, the whole party's options can be reacted to, vote or no vote.
                let table = session.party.isMultiplayer
                let names = table ? Dictionary(session.party.players.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) : [:]
                let reactions = table ? session.optionReactions : [:]
                let reactor = table && entry.parsed?.playerOptions.isEmpty == true ? session.choiceVoter : nil
                VStack(alignment: .leading, spacing: 10) {          // the turn's own spacing, outlined as one
                    ForEach(options, id: \.letter) { o in
                        ReactableOption(option: o, disabled: session.phase == .thinking,
                                        reactions: OptionReactions.by(reactions, turn: entry.id, letter: o.letter),
                                        names: names, face: { session.faceRecipe(player: $0) }, me: reactor,
                                        pick: { session.choose(o) },
                                        react: { e in if let reactor { session.reactToOption(turn: entry.id, letter: o.letter, emoji: e, by: reactor) } })
                    }
                }
                .tourSpot(.options)
            }
        }
    }
}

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

struct StoredImage: View {
    let url: URL
    /// Show the whole picture (letterboxed) rather than filling the frame.
    var fit = false
    /// Tap to open it full screen, with zoom and Share (which has Save Image).
    var viewable = false
    /// What it shows, for VoiceOver (a scene's description, or a character's name).
    var description: String? = nil
    var corner: CGFloat = 12
    @Environment(\.windows) private var windows
    /// A file whose header reads but whose picture doesn't.
    @State private var unreadable: PictureFile?

    var body: some View {
        if let file = PictureLoader.shared.file(at: url), file != unreadable {
            let picture = framed(file)
                .clipShape(RoundedRectangle(cornerRadius: corner))
                .accessibilityLabel(description ?? "Picture")
                .accessibilityIdentifier(Self.identifier)
                .contentShape(Rectangle())           // takes a tap before its pixels arrive, the caller's too
            if viewable {
                picture
                    // A sheet rather than a full-screen cover: a cover can end the play screen's narration. It opens
                    // from the screen's root: a picture sits in rows and carousel pages, which come and go (WindowHost).
                    .onTapGesture {
                        // The viewer zooms, so it gets the whole file, not the copy decoded for this frame.
                        guard let full = UIImage(contentsOfFile: url.path) else { return }
                        windows.show { PictureViewer(image: full) }
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Opens the picture full screen")
            } else {
                picture
            }
        } else {
            // Said plainly, so a missing file never looks like a picture still loading.
            ZStack {
                Rectangle().fill(.theme(.quietText, 0.2))
                Image(systemName: "photo.badge.exclamationmark").font(.title3).foregroundStyle(.secondary)
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .accessibilityLabel("Picture missing")
        }
    }

    /// The layout check (LayoutGalleryUITests) finds every picture by this and fails when one covers any text.
    static let identifier = "storedPicture"

    /// Fit shows the whole picture inside the space it's given. Fill covers exactly that space and crops the rest:
    /// the picture sits in an overlay of a clear box the size of the frame, so a picture of another shape (such as
    /// a wide three-pose character sheet in a square slot) never spills out over what's beside it.
    /// The box has its size before the picture is decoded, so nothing moves when it arrives.
    @ViewBuilder private func framed(_ file: PictureFile) -> some View {
        let content = GeometryReader { box in
            PictureContent(file: file, fill: !fit, box: box.size, failed: { unreadable = file })
        }
        if fit {
            Color.clear
                .aspectRatio(CGFloat(file.size.width) / CGFloat(file.size.height), contentMode: .fit)
                .overlay { content }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .frame(maxWidth: .infinity)
        } else {
            Color.clear
                .overlay { content }
                .clipped()
                // One picture element the size of the box, not the uncropped picture inside it.
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
        }
    }
}

/// The pixels of a StoredImage, decoded for the box it was given.
private struct PictureContent: View {
    let file: PictureFile
    let fill: Bool
    let box: CGSize
    let failed: () -> Void
    @Environment(\.displayScale) private var scale
    /// Held only while on screen, so the shared cache's limit is what bounds memory.
    @State private var held: (url: URL, image: UIImage)?

    var body: some View {
        let request = PictureSizeRules.decodeSize(file: file.size, width: Double(box.width), height: Double(box.height),
                                                  scale: Double(scale), fill: fill)
            .map { PictureRequest(file: file, decode: $0) }
        // The cache answers during this pass (no flash); what's held stays up while a new size or painting decodes.
        let image = request.flatMap { PictureLoader.shared.cached($0) } ?? (held?.url == file.url ? held?.image : nil)
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
                }
            }
            .frame(width: box.width, height: box.height)
            .task(id: request) {
                guard let request else { return }
                var loaded = await PictureLoader.shared.load(request)
                if loaded == nil {                   // one more try: memory may have been short for a moment
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard !Task.isCancelled else { return }
                    loaded = await PictureLoader.shared.load(request)
                }
                guard !Task.isCancelled else { return }
                if let loaded { held = (file.url, loaded) } else { failed() }
            }
            .onDisappear { held = nil }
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
            .background(Color.black.ignoresSafeArea())            // any theme: a picture is shown on black
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    let picture = Image(uiImage: image)
                    ShareLink(item: picture, preview: SharePreview("Story picture", image: picture))
                }
            }
            .toolbarBackground(.black, for: .navigationBar)       // any theme: a picture is shown on black
        }
        .presentationDetents([.large])
        .presentationBackground(.black)                         // any theme: a picture is shown on black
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
            .oneLine()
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
                                            PCThumbnail(session: session, name: p.name)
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

/// One picture on the PC, small, loaded through the helper and tried again if it fails. (AsyncImage in the
/// grid gave up on most of them while the grid laid out, and left them gray for good.)
private struct PCThumbnail: View {
    @ObservedObject var session: GameSession
    let name: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        // The tile's size comes from the frame it's given; the picture fills it.
        Rectangle().fill(.theme(.quietText, 0.2)).overlay {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if failed {
                Label("No preview", systemImage: "photo").font(.caption2).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .clipped()
        .task(id: name) {
            guard image == nil else { return }
            if let cg = await session.pcThumbnail(name) { image = UIImage(cgImage: cg) } else if !Task.isCancelled { failed = true }
        }
    }
}

/// The DM's turn while it streams. Only this redraws as words arrive.
private struct LiveTurnText: View {
    @ObservedObject var live: LiveTurn
    let names: [String: String]
    let sheets: [String: URL]
    let narrator: Narrator

    var body: some View {
        let turn = TurnParser.live(live.text)
        TurnText(text: turn.body, speech: turn.speech, names: names, sheets: sheets, narrator: narrator, active: true).equatable()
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
                Button("Allow") { table.answer(r, allow: true) }.pill(prominent: true)
                Button("Not now") { table.answer(r, allow: false) }.pill()
            }
            .padding(.horizontal).padding(.vertical, 8)
            .floatingCard()
        }
    }
}

/// "12 pictures show Mira. Redraw all / from chapter 5 on / not now" after a look or the art style changed,
/// then how many redraws are still on the way. The host's phone only.
private struct RedrawCard: View {
    @ObservedObject var session: GameSession
    @Environment(\.windows) private var windows

    var body: some View {
        if let offer = session.redrawOffer {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(offer.title): \(offer.all) picture\(offer.all == 1 ? " shows" : "s show") the old \(offer.key == nil ? "style" : "look").",
                      systemImage: "paintbrush.pointed")
                    .font(.callout)
                Text("Paint them again? That takes \(session.painter) \(session.redrawEstimate(offer.all)) for all of them. The old pictures stay a swipe away.")
                    .font(.caption).foregroundStyle(.secondary)
                ButtonRow {
                    Button("All \(offer.all)") { redraw(offer, from: nil) }.pill(prominent: true)
                    if offer.fromCount > 0, offer.fromCount < offer.all {
                        Button("From ch. \(offer.from) (\(offer.fromCount))") { redraw(offer, from: offer.from) }
                            .pill()
                    }
                    Button("Not now") { session.redrawOffer = nil }.pill()
                }
                .font(.callout)
            }
            .padding(.horizontal).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .floatingCard()
        } else if session.redrawsLeft > 0 {
            HStack {
                ProgressView().controlSize(.small)
                Text("Painting again: \(session.redrawsLeft) picture\(session.redrawsLeft == 1 ? "" : "s") (\(session.redrawEstimate(session.redrawsLeft)))")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Stop") { session.cancelRedraws() }.pill()
            }
            .padding(.horizontal).padding(.vertical, 6)
            .floatingCard()
        }
    }

    /// The offer stays up when this phone doesn't paint, so the host can come back to it from Settings.
    private func redraw(_ offer: RedrawOffer, from chapter: Int?) {
        if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
        session.redraw(offer, from: chapter)
    }
}

private extension View {
    /// A card over the story, just under the stage.
    func floatingCard() -> some View {
        background(.theme(.card), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 12)
    }
}

/// The play screen's "..." menu, the same sections and items on every phone: Talk, Story, Table, Settings. Equal when
/// what it shows is the same, so the screen updating (narration moving to the next line or voice) leaves an
/// open menu alone instead of rebuilding it mid-scroll.
private struct StoryMenu: View, Equatable {
    let place: String              // "Chapter 3", or "Session zero" while the setup runs
    let unread: Int                // private messages waiting for players on this phone
    let handsFree: Bool
    let canStepBack: Bool
    let canUndo: Bool
    let me: UUID?                  // the character whose turn it is on this phone, at a multiplayer table
    let canAskFirst: Bool
    let multiplayer: Bool
    let universe: Universe
    let setHandsFree: (Bool) -> Void
    let ask, undoLast, redoLast, stepBack, players, invite, tableRules: () -> Void
    let privateMessages, secret: (UUID) -> Void
    let askFirst, confess, skip, commands, myCharacter, voices, settings: () -> Void
    let theme: () -> Void          // the story's theme and how the table shares it
    let universeUpdate: () -> Void

    /// Whether the story was planted from a shared universe, and whether that universe has a newer version.
    enum Universe { case none, planted, newer }

    static func == (a: StoryMenu, b: StoryMenu) -> Bool {
        a.place == b.place && a.unread == b.unread && a.handsFree == b.handsFree && a.canStepBack == b.canStepBack && a.canUndo == b.canUndo
            && a.me == b.me && a.canAskFirst == b.canAskFirst && a.multiplayer == b.multiplayer && a.universe == b.universe
    }

    var body: some View {
        Menu {
            Text(place)
            Section("Talk") {
                Button("Ask the DM", systemImage: "questionmark.bubble", action: ask)
                Toggle("Hands-free", systemImage: "ear", isOn: Binding(get: { handsFree }, set: setHandsFree))
                Button("Confessional", systemImage: "bubble.left.and.text.bubble.right", action: confess)
                if multiplayer { Button("Skip this moment...", systemImage: "forward", action: skip) }
                Button("Voice commands", systemImage: "waveform.and.mic", action: commands)
            }
            Section("Story") {
                // Always listed, greyed out until there's something to go back to, so the menu keeps its shape.
                Button("Undo last turn", systemImage: "arrow.uturn.backward", action: undoLast).disabled(!canUndo || !canStepBack)
                Button("New DM reply", systemImage: "arrow.clockwise", action: redoLast).disabled(!canUndo || !canStepBack)
                Button("Go back further...", systemImage: "clock.arrow.circlepath", action: stepBack).disabled(!canUndo || !canStepBack)
            }
            Section("Table") {
                Button("Players", systemImage: "person.3", action: players)
                Button("Invite", systemImage: "person.crop.circle.badge.plus", action: invite)
                Button("My character", systemImage: "person.crop.square", action: myCharacter)
                // The same as on a joined phone, for the character whose turn it is on this phone.
                if let me {
                    Button(unread > 0 ? "Private messages (\(unread))" : "Private messages", systemImage: "lock") { privateMessages(me) }
                    Button("Secret move", systemImage: "eye.slash") { secret(me) }
                    // Host only: the next stretch of story time waits for everyone's plans.
                    if canAskFirst {
                        Button("Ask everyone first", systemImage: "person.3.sequence", action: askFirst)
                    }
                }
            }
            Section("Settings") {
                Button("Table rules", systemImage: "slider.horizontal.below.rectangle", action: tableRules)
                Button("Voices", systemImage: "person.wave.2", action: voices)
                Button("Story theme", systemImage: "swatchpalette", action: theme)
                // Only for a story started from a shared universe; never automatic.
                if universe != .none {
                    Button(universe == .newer ? "Update from universe (new)" : "Update from universe",
                           systemImage: "arrow.down.circle", action: universeUpdate)
                }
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

/// The DM's short out-of-turn answers to Apply now, under the turn they changed: small, apart from the story, and
/// never read aloud as part of it. The same on the host's phone and on joined phones.
struct DMNoteLines: View {
    let notes: [String]

    var body: some View {
        ForEach(notes.indices, id: \.self) { i in
            Label(notes[i], systemImage: "text.bubble")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Session zero's heading above Chapter 1 once the story has begun: tap to read the setup talk again.
struct SessionZeroFold: View {
    @Binding var open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) { open.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption.bold())
                Text("Session zero").font(.headline)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .oneLine()
        .foregroundStyle(.theme(.quietText))
        .accessibilityHint(open ? "Hides the story setup" : "Shows the story setup")
    }
}
