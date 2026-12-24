import SwiftUI

/// Players: everyone in this story, here or on their own phones. Opened from the play screen's menu.
struct PartyView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var removing: PartyPlayer?
    @State private var path: [CodexPage] = []

    var body: some View {
        CodexStack(session: session, path: $path) {
            List {
                Section {
                    ForEach(session.party.players) { p in
                        NavigationLink(value: CodexPage.player(p.id)) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(p.label).font(.headline)
                                    Text(status(p)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if p.id == session.party.hostID { Text("Host").font(.caption).foregroundStyle(.secondary) }
                                RowActionsButton(name: p.name, actions: actions(p))
                            }
                        }
                        .rowActions(p.name, actions(p), button: false)
                    }
                    Button("Add a player", systemImage: "person.badge.plus") { adding = true }
                    if !session.party.removedPhones.isEmpty {
                        Button("Let removed phones join again (\(session.party.removedPhones.count))", systemImage: "person.crop.circle.badge.checkmark") {
                            session.allowRemovedPhonesBack()
                        }
                    }
                } header: {
                    Text("Players")
                } footer: {
                    Text("Add everyone sharing this phone here; friends on their own phones join through Invite. Above the text box, a tick means their move is in, a phone that they play on their own phone, and a lock that private messages wait.")
                }

                SharedScreensSection(table: session.phoneTable)

                if let main = session.mainCharacter, !session.party.players.contains(where: { $0.character == main.name }) {
                    Section {
                        LabeledContent("Main character", value: main.name)
                        Menu("Who plays \(main.name)?") {
                            Button("Me, on this phone (new player)") { session.addHost(named: GameSession.hostName) }
                            ForEach(session.party.players) { p in
                                Button(p.name) { session.makeHost(p.id, withMainCharacter: true) }
                            }
                        }
                    } footer: {
                        Text("Pick who has been playing \(main.name). That player becomes the host.")
                    }
                }

                if session.party.isMultiplayer {
                    let held = session.party.players.filter { !$0.held.isEmpty }
                    if !held.isEmpty {
                        Section("Waiting for players") {
                            ForEach(held) { p in
                                ForEach(p.held, id: \.self) { d in
                                    VStack(alignment: .leading) {
                                        Text(p.name).font(.caption).foregroundStyle(.secondary)
                                        Text(d)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Players")
            .confirmationDialog("Remove \(removing?.name ?? "them") from the table?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { p in
                Button("Remove from table", role: .destructive) { session.removeFromTable(p.id) }
            } message: { _ in
                Text("Their phone is disconnected and won't be let back in by itself. Their character stays with the group on autopilot. To delete the player from the story too, open them and choose Remove from this story.")
            }
            .onAppear { session.ensureHost() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .navigationDestination(isPresented: $adding) {
                NewPlayerView(session: session)
            }
        }
    }

    /// Step away or come back, make host, remove from the table: from the row's "..." button, a swipe or a long press.
    /// Remove from table asks on the screen's root (removing).
    private func actions(_ p: PartyPlayer) -> [RowAction] {
        var out = [RowAction(title: p.present ? "Step away" : "I'm back", systemImage: "figure.walk") { session.setPresent(p.id, !p.present) }]
        if p.id != session.party.hostID {
            out.append(RowAction(title: "Make host", systemImage: "crown") { session.makeHost(p.id, withMainCharacter: false) })
        }
        if session.playsOnOwnPhone(p) {
            out.append(.removeAsked("Remove from table", systemImage: "person.crop.circle.badge.xmark") { removing = p })
        }
        return out
    }

    private func status(_ p: PartyPlayer) -> String {
        var bits = [p.present ? "Here" : "Away, on autopilot"]
        bits.append("\(p.turns) turns")
        if !p.held.isEmpty { bits.append("\(p.held.count) waiting") }
        if !p.unread.isEmpty { bits.append("\(p.unread.count) private message\(p.unread.count == 1 ? "" : "s")") }
        return bits.joined(separator: " · ")
    }
}

/// Invite friends: the same room (a QR code, no internet needed) or anywhere (an iCloud link).
struct InviteSheet: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                NearbyPhonesSection(table: session.phoneTable, session: session)
                CloudSection(cloud: session.phoneCloud, session: session)
            }
            .navigationTitle("Invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { session.ensureHost() }
        }
    }
}

/// The host's Table rules page: the one page every phone has (TableRulesPage), with the host's live controls.
struct HostTableRulesPage: View {
    @ObservedObject var session: GameSession
    @Environment(\.windows) private var windows

    var body: some View {
        let p = session.party
        TableRulesPage(
            values: TableRulesValues(rules: session.tableRules, multiplayer: p.isMultiplayer, mode: p.mode, style: p.style,
                                     voteLimit: p.voteLimit, hiddenVotes: p.hiddenVotes, tableMood: p.tableMood,
                                     turnHours: session.cloud.isConnected || !p.onOwnTime.isEmpty ? p.turnHours : nil,
                                     yourCall: p.yourCall, ceiling: p.ceiling),
            host: TableRulesChanges(mode: { session.setMode($0) }, voteLimit: { session.setVoteLimit($0) },
                                    hiddenVotes: { session.setHiddenVotes($0) }, tableMood: { session.setTableMood($0) },
                                    turnHours: { session.setTurnHours($0) }, yourCall: { session.setYourCall($0) },
                                    ceiling: { session.setCeiling($0, $1) }, openWorld: { session.setOpenWorld($0) },
                                    save: { session.saveTableRules($0) }, wizardClosed: offerApplyNow),
            proposeStyle: { session.proposeStyle($0, by: session.party.hostID) },
            sound: AnyView(ScreenSoundSection(table: session.phoneTable, session: session)))
    }

    /// Saved rules wait for the DM's next move; the host can send them at once instead.
    private func offerApplyNow() {
        guard session.rulesWaiting, session.applyNowBlocked == nil else { return }
        windows.ask(Question(title: "Use the new rules now?",
                             message: "The DM plays by them from the next move. Apply now sends them at once, with anything else waiting, and the options change if they need to.",
                             choices: [Question.Choice(title: "Apply now") { session.applyNow() }, .cancel("With the next move")],
                             alert: true))
    }
}

/// My character: the page of whoever is playing on this phone now (NamePageViews.swift), with their look and
/// photo, reaction faces, arc card, limits, autopilot and stepping away, as a joined phone has it.
struct MyCharacterSheet: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var path: [CodexPage] = []

    var body: some View {
        CodexStack(session: session, path: $path) {
            Group {
                if let me = session.party.active ?? session.party.player(session.party.hostID) {
                    NamePageView(session: session, target: .player(me.id), mine: true) { path.append($0) }
                } else {
                    Text("Nobody is playing on this phone yet.").foregroundStyle(.secondary)
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear { session.ensureHost() }
    }
}

/// Adding a player on this phone: their name, character, limits and wishes. Everything else is on their page
/// once they're in.
struct NewPlayerView: View {
    @ObservedObject var session: GameSession
    @State private var player = PartyPlayer(name: "")
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form { PlayerSections(session: session, player: $player, isNew: true) }
            .navigationTitle("New player")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Add") {
                    player.name = player.name.trimmingCharacters(in: .whitespaces)
                    session.addPlayer(player)
                    dismiss()
                }
                .disabled(player.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
    }
}

struct DialPicker: View {
    let title: String
    @Binding var level: Int?
    let unsetLabel: String

    var body: some View {
        Picker(title, selection: $level) {
            Text(unsetLabel).tag(Int?.none)
            ForEach(ContentDial.levels.indices, id: \.self) { i in Text(ContentDial.levels[i].capitalized).tag(Int?.some(i)) }
        }
    }
}

/// Under the DM's latest turn in multiplayer: the skip and table-style votes and the plan to react to.
struct TableVotes: View {
    @ObservedObject var session: GameSession

    var body: some View {
        let party = session.party
        if let v = party.skipVote {
            let here = party.players.filter { p in v.voters.contains(p.id) && !session.table.hasPhone(p.id) && p.deviceID == nil }
            SkipVoteCard(vote: v, here: here.map { (id: $0.id, name: $0.name) },
                         cast: { session.voteSkip($0, $1) }, goOn: { session.settleSkipVote(timeUp: true) })
        }
        if let v = party.styleVote, let s = party.proposedStyle {
            StyleVoteCard(style: s, vote: v, me: session.choiceVoter, canDecide: true,
                          send: { yes in if let id = session.choiceVoter { session.voteStyle(id, yes) } },
                          decide: { session.settleStyleVote(now: true) })
        }
        if let r = party.reaction {
            let asked = r.players.compactMap { party.player($0) }.filter(\.present)
            ReactionCard(beat: r, players: asked.map { (id: $0.id, name: $0.name) }, answer: { session.react($0, $1) })
        }
    }
}

/// Above the reply box on a shared phone in multiplayer: whose turn it is on this phone (tap a name to switch),
/// and who is ready in a round of moves, with "Change my move".
struct PartyBar: View {
    @ObservedObject var session: GameSession
    let invite: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let party = session.party
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        // At the largest text sizes the names need its room, or the first one is cut off.
                        if !textSize.isAccessibilitySize {
                            Text("Playing now:").font(.caption).foregroundStyle(.secondary).oneLine()
                        }
                        ForEach(party.players) { p in chip(p, active: p.id == party.active?.id) }
                    }
                }
                // Always in sight at the end of the row, however many are playing.
                Button(action: invite) {
                    Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 20)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Invite")
                .tourSpot(.invite)
            }
            if party.mode.collectsMoves && !session.declarations.isEmpty {
                // Moves stay hidden until they're revealed together; only who is ready shows.
                let r = TogetherRules.readiness(party, declared: Set(session.declarations.keys))
                HStack {
                    Text(Self.readinessLine(ready: r.ready, deciding: r.deciding))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let a = party.active, session.declarations[a.id] != nil {
                        Button("Change my move", systemImage: "arrow.uturn.backward") { session.undeclare(a.id) }
                            .pill().font(.callout)
                    }
                }
            }
        }
    }

    /// A player's name: filled in when it's theirs to play on this phone. A tick when their move is in, a phone
    /// when they play on their own phone, a lock when private messages wait (explained on the Players page).
    private func chip(_ p: PartyPlayer, active: Bool) -> some View {
        let party = session.party
        return Button { session.setActive(p.id) } label: {
            HStack(spacing: 4) {
                if party.mode.collectsMoves && session.declarations[p.id] != nil {
                    Image(systemName: "checkmark.circle.fill").accessibilityLabel("Move in")
                }
                if !p.present { Image(systemName: "moon.zzz").accessibilityLabel("Away") }
                if session.table.hasPhone(p.id) { Image(systemName: "iphone").accessibilityLabel("On their own phone") }
                else if !p.unread.isEmpty { Image(systemName: "lock.fill").accessibilityLabel("Private messages waiting") }
                Text(p.name).bold(active)
            }
            .font(.callout)
            .oneLine()
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(active ? .theme(.onAccent) : .theme(.text))
            .background(active ? .theme(.accent) : .theme(.quietText, 0.12), in: Capsule())
            .opacity(p.present ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!p.present)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityAction(named: "Secret move") { session.openSecret(for: p.id) }
        .accessibilityActions {
            if !p.inbox.isEmpty {
                Button("Private messages") { session.privateScreen = GameSession.PrivateScreen(playerID: p.id) }
            }
        }
        // Exempt from row actions (RowActionRulesTests): a chip is too small for a "…" button at large text sizes.
        .contextMenu {
            Button("Secret move", systemImage: "eye.slash") { session.openSecret(for: p.id) }
            if !p.inbox.isEmpty {
                Button("Private messages", systemImage: "lock") {
                    session.privateScreen = GameSession.PrivateScreen(playerID: p.id)
                }
            }
        }
    }

    /// "Ready: Ana · Deciding: Ben", split out so the compiler checks it quickly.
    static func readinessLine(ready: [String], deciding: [String]) -> String {
        var parts: [String] = []
        if !ready.isEmpty { parts.append("Ready: " + ready.joined(separator: ", ")) }
        if !deciding.isEmpty { parts.append("Deciding: " + deciding.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}

/// "Someone wants to skip this moment." Each player on this phone votes; players on their own phones vote there.
/// Plain values in, so the layout gallery can show it too.
struct SkipVoteCard: View {
    let vote: SkipVote
    let here: [(id: UUID, name: String)]       // the voters who play on this phone
    let cast: (UUID, Bool) -> Void             // a player's vote: true to skip
    let goOn: () -> Void

    var body: some View {
        // At large text sizes the name and buttons stack instead of squeezing into one row.
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Someone wants to skip this moment").font(.callout).bold()
                Spacer()
                if let ends = vote.ends { CountdownText(ends: ends).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            Text("\(vote.yes) to skip, \(vote.no) to keep going, \(vote.voters.count - vote.votes.count) still to vote")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(here, id: \.id) { p in
                let mine = vote.votes[p.id.uuidString]
                ButtonRow {
                    Text(p.name)
                    Spacer()
                    Button(mine == true ? "Skip ✓" : "Skip") { cast(p.id, true) }
                        .tint(mine == true ? ThemeStyle.theme(.accent) : ThemeStyle.theme(.quietText))
                    Button(mine == false ? "Keep going ✓" : "Keep going") { cast(p.id, false) }
                        .tint(mine == false ? ThemeStyle.theme(.accent) : ThemeStyle.theme(.quietText))
                }
                .pill()
            }
            Button { goOn() } label: { FitLabel.goOn() }
                .pill()
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.theme(.quietText, 0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// "Ben wants to sell the map. Go along, object, or do something else?" for each player asked.
/// Plain values in, so the layout gallery can show it too.
struct ReactionCard: View {
    let beat: ReactionBeat
    let players: [(id: UUID, name: String)]    // those asked who are here
    let answer: (UUID, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("The plan: \(beat.proposal)").font(.callout).bold()
            ForEach(players, id: \.id) { p in
                // The name goes above, so every player's buttons line up however long the name is.
                Text(p.name)
                ButtonRow(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        let reply = GameSession.reactionAnswers[i]
                        let picked = beat.answers[p.id.uuidString] == reply
                        // The pick shows by a tick as well as by colour.
                        Button(["Go along", "Object", "Something else"][i] + (picked ? " ✓" : "")) { answer(p.id, reply) }
                            .pill()
                            .tint(picked ? ThemeStyle.theme(.accent) : ThemeStyle.theme(.quietText))
                    }
                }
            }
            Text("Carrying on without answering counts as going along.").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.theme(.accent, 0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Pass-the-phone screen: one player reads what only they should know, or makes a secret move.
struct PrivateScreenView: View {
    @ObservedObject var session: GameSession
    let screen: GameSession.PrivateScreen
    @State private var revealed = false
    /// Kept with the session: a move that couldn't go waits here for its player.
    private var draft: Binding<String> {
        Binding(get: { session.secretDrafts[screen.playerID] ?? "" }, set: { session.secretDrafts[screen.playerID] = $0 })
    }

    var body: some View {
        let reply = draft.wrappedValue
        let player = session.party.player(screen.playerID)
        let name = player?.name ?? "the player"
        NavigationStack {
            Group {
                if !revealed {
                    VStack(spacing: 20) {
                        Spacer()
                        Image(systemName: "iphone.and.arrow.forward").font(.system(size: 56))
                        Text("Pass the phone to \(name)").font(.title2).bold()
                        Text(screen.composing ? "Only \(name) should see what they're about to do." : "This is for \(name) alone.")
                            .foregroundStyle(.secondary)
                        Button("I'm \(name)") { revealed = true }.pill(prominent: true)
                        Spacer()
                    }
                    .padding()
                } else {
                    Form {
                        if !screen.composing, let player {
                            ForEach(player.privateBeats.reversed()) { beat in
                                Section(beat.read ? "Earlier" : "New") {
                                    Text(beat.text)
                                    if !beat.read || beat.id == player.privateBeats.last?.id {
                                        ForEach(beat.options, id: \.self) { o in
                                            Button(o) { session.markRead(screen.playerID); session.sendSecret(from: screen.playerID, o) }
                                                .disabled(session.isBusy)
                                        }
                                    }
                                }
                            }
                        }
                        Section {
                            TextField(screen.composing ? "What do you do, in secret?" : "Reply in secret (optional)", text: draft, axis: .vertical)
                                .lineLimit(2...5)
                            TurnLimitCounter(text: reply)
                            Button("Send secret move", systemImage: "eye.slash") {
                                let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !screen.composing { session.markRead(screen.playerID) }
                                session.sendSecret(from: screen.playerID, t)
                            }
                            .disabled(reply.trimmingCharacters(in: .whitespaces).isEmpty || session.isBusy
                                      || TypedText.isOverLimit(reply))
                        } footer: {
                            Text("The others see nothing of it, unless their characters could notice.")
                        }
                    }
                }
            }
            .navigationTitle(revealed ? "\(name)'s private messages" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(revealed ? "Done, hide it" : "Not now") {
                    if revealed { session.closePrivateScreen() } else { session.privateScreen = nil }
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

/// Lets other phones in the room join this story, each playing their own character.
private struct NearbyPhonesSection: View {
    @ObservedObject var table: TableHost
    @ObservedObject var session: GameSession
    @Environment(\.windows) private var windows

    var body: some View {
        Section {
            Toggle("Let phones nearby join", isOn: Binding(get: { table.isOpen }, set: { $0 ? table.open() : table.close() }))
                .disabled(session.party.players.isEmpty)
            if table.isOpen {
                Button("Invite", systemImage: "qrcode") { windows.show { InviteView(invite: Invite(.nearby)) } }
            }
            ForEach(table.requests) { r in
                HStack {
                    Text("\(r.peer.displayName) wants to join")
                    Spacer()
                    Button("Allow") { table.answer(r, allow: true) }.pill(prominent: true)
                    Button("Not now") { table.answer(r, allow: false) }.pill()
                }
            }
            if let problem = table.problem { Text(problem).font(.caption).foregroundStyle(.theme(.alert)) }
            if table.isOpen && table.phones.isEmpty && table.requests.isEmpty {
                Text("Waiting for phones. Keep this phone on the story, unlocked.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(table.phones) { phone in
                LabeledContent(phone.peer.displayName,
                               value: phone.display ? "Shared screen" : session.party.player(phone.playerID)?.name ?? "choosing a player")
            }
        } header: {
            Text("Same room")
        } footer: {
            Text(session.party.players.isEmpty
                 ? "Add yourself as a player first."
                 : "Friends nearby open Adventure Together and tap Join a friend's game, and you let them in. Keep the app open on this story.")
        }
    }
}

/// The room's shared screens, in the players list but not as players: they never take turns, vote or keep the
/// table waiting. The host can take one off the table; it has to ask to join again.
private struct SharedScreensSection: View {
    @ObservedObject var table: TableHost

    var body: some View {
        let screens = table.phones.filter(\.display)
        if !screens.isEmpty {
            Section {
                ForEach(screens) { phone in
                    HStack {
                        Label(phone.peer.displayName, systemImage: "tv")
                        Spacer()
                        Button("Remove", role: .destructive) { table.removeScreen(phone.id) }
                            .pill()
                    }
                }
            } header: {
                Text("Shared screen")
            } footer: {
                Text("Shows the story to the whole room. It isn't a player: it never takes a turn or votes, and it's never sent anything private.")
            }
        }
    }
}

/// "The screen plays the sound": shown once a shared screen has joined. With it on, the screen reads the story and
/// the phones in the room stay silent (taps you feel stay); a player somewhere else turns off "I'm in the room with
/// the screen" on their own phone, and the host's phone has the same switch here.
private struct ScreenSoundSection: View {
    @ObservedObject var table: TableHost
    @ObservedObject var session: GameSession

    var body: some View {
        if table.hasScreen {
            Section {
                Toggle("The screen plays the sound", isOn: Binding(get: { session.party.screenSound }, set: { session.setScreenSound($0) }))
                if session.party.screenSound {
                    Toggle("I'm in the room with the screen", isOn: Binding(get: { session.hostInRoomWithScreen },
                                                                            set: { session.hostInRoomWithScreen = $0 }))
                }
            } header: {
                Text("Shared screen")
            } footer: {
                Text(session.party.screenSound
                     ? "The screen reads the story aloud. Phones in the room stay quiet, with a tap when it's someone's turn. Players somewhere else turn off \"I'm in the room\" on their phone to keep their sound."
                     : "Every phone reads the story aloud, as usual. Turn this on so all the sound comes from the screen.")
            }
        }
    }
}

/// Friends playing from anywhere, live or on their own time, through a table shared over iCloud.
private struct CloudSection: View {
    @ObservedObject var cloud: CloudHost
    @ObservedObject var session: GameSession
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        Section {
            if cloud.isConnected {
                if let link = inviteLink {
                    ShareLink(item: link, message: Text("Join my Adventure Together game: open this link on your iPhone and accept it.")) {
                        Label("Invite", systemImage: "person.badge.plus")
                    }
                }
                // Players on their own time: who has moved (how long a round lasts is in Table rules).
                ForEach(session.party.onOwnTime) { p in
                    LabeledContent(p.name, value: session.party.ownTimeMovers.contains { $0.id == p.id } ? "moved" : "no move yet")
                }
                if let d = session.party.deadline, !session.party.onOwnTime.isEmpty {
                    LabeledContent("This round ends", value: d.formatted(date: .abbreviated, time: .shortened))
                }
                if session.ownTimeRoundIsHeld {
                    Text("This round hasn't reached the DM yet.").font(.caption).foregroundStyle(.theme(.alert))
                    Button("Send the moves now", systemImage: "paperplane") { session.sendHeldOwnTimeRound() }
                        .disabled(session.isBusy)
                } else {
                    Button("Check for moves now", systemImage: "arrow.clockwise") { cloud.checkNow() }
                }
                Button("Stop sharing over iCloud", role: .destructive) {
                    working = true
                    Task { await session.stopCloudTable(); working = false }
                }
                .disabled(working)
            } else {
                Button(working ? "Setting up..." : "Share this table over iCloud", systemImage: "icloud") {
                    working = true
                    Task {
                        problem = await session.useCloudTable()
                        working = false
                    }
                }
                .disabled(working || session.party.players.isEmpty)
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.theme(.alert)) }
        } header: {
            Text("Anywhere, over iCloud")
        } footer: {
            Text("Friends open the link on their iPhone and play live or on their own time. Anyone with the link can join, so send it only to the players.")
        }
    }

    /// The link to send: the app's https join link once the build has a web address (JoinLink decides), else
    /// iCloud's own invite link. A link iCloud made in a shape JoinLink doesn't know is sent just as iCloud made it.
    private var inviteLink: URL? {
        guard let url = session.party.cloudShareURL.flatMap(URL.init(string:)) else { return nil }
        guard let invite = ICloudInvite(url) else { return url }
        return Invite(.cloud(invite)).shareable
    }
}
