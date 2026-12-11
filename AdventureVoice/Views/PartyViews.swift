import SwiftUI

/// Players: everyone in this story, here or on their own phones. Opened from the play screen's menu.
struct PartyView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var removing: PartyPlayer?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(session.party.players) { p in
                        NavigationLink {
                            PlayerEditor(session: session, player: p, isNew: false)
                        } label: {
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
                PlayerEditor(session: session, player: PartyPlayer(name: ""), isNew: true)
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

/// How turns and votes work at a table with friends: what's happening right now (the DM switches it), and the
/// host's standing choices. (How the story is told is the story's table rules, in TableRulesWizard.)
struct TableRulesView: View {
    @ObservedObject var session: GameSession
    @State private var pickingStyle = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Right now", selection: Binding(get: { session.party.mode }, set: { session.setMode($0) })) {
                        ForEach(Party.Mode.allCases) { Text($0.label).tag($0) }
                    }
                } footer: {
                    Text(session.party.mode.explanation + " The DM changes this as the story needs.")
                }
                Section {
                    Button { pickingStyle = true } label: {
                        LabeledContent("Table style", value: session.party.style.label)
                    }
                    Picker("Time limit for votes", selection: Binding(get: { session.party.voteLimit }, set: { session.setVoteLimit($0) })) {
                        Text("None, wait for everyone").tag(Int?.none)
                        ForEach([2, 5, 10, 30], id: \.self) { Text("\($0) minutes").tag(Int?.some($0)) }
                    }
                    Toggle("Hide votes until everyone has voted", isOn: Binding(get: { session.party.hiddenVotes }, set: { session.setHiddenVotes($0) }))
                    Toggle("Table mood line", isOn: Binding(get: { session.party.tableMood }, set: { session.setTableMood($0) }))
                    if session.cloud.isConnected || !session.party.onOwnTime.isEmpty {
                        Picker("Each round, on their own time", selection: Binding(get: { session.party.turnHours }, set: { session.setTurnHours($0) })) {
                            ForEach(TableRoundRules.choices, id: \.self) { Text(TableRoundRules.label($0)).tag($0) }
                            if !TableRoundRules.choices.contains(session.party.turnHours) {
                                Text(TableRoundRules.label(session.party.turnHours)).tag(session.party.turnHours)
                            }
                        }
                    }
                } header: {
                    Text("Turns and votes")
                } footer: {
                    Text("A new style is put to the players here first. You can always go on without anyone who hasn't voted.")
                }
                ScreenSoundSection(table: session.phoneTable, session: session)
            }
            .navigationTitle("Turns and votes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .window(isPresented: $pickingStyle) {
                StylePicker(current: session.party.style) { session.proposeStyle($0, by: session.party.hostID) }
            }
        }
    }
}

/// The character of whoever is playing on this phone now: look and photo, reaction faces, arc card, limits,
/// autopilot and stepping away, the same things a joined phone has under My character.
struct MyCharacterSheet: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let me = session.party.active ?? session.party.player(session.party.hostID) {
                    PlayerEditor(session: session, player: me, isNew: false, mine: true)
                } else {
                    Text("Nobody is playing on this phone yet.").foregroundStyle(.secondary)
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear { session.ensureHost() }
    }
}

/// This story's own rules: Your call, and the content limits for everyone at the table.
struct StoryRulesView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Your call", isOn: Binding(get: { session.party.yourCall }, set: { session.setYourCall($0) }))
                } footer: {
                    Text("Before a character does something big their player didn't pick, the DM checks with that player first. Any player can also have a passage revised: \"that's not what my character would do\".")
                }
                if session.party.isMultiplayer {
                    Section {
                        ForEach(ContentDial.allCases) { d in
                            DialPicker(title: d.label, level: Binding(
                                get: { session.party.ceiling[d.rawValue] },
                                set: { session.setCeiling(d, $0) }),
                                unsetLabel: "No limit")
                        }
                    } header: {
                        Text("Content limits for the whole table")
                    } footer: {
                        Text("The story plays at the strictest of these and the limits of the players who are here.")
                    }
                }
            }
            .navigationTitle("Story rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// One player's name, character, autopilot, limits and profile. `mine`: it's the player on this phone, opened
/// from My character, so it reads as theirs and can't remove them.
struct PlayerEditor: View {
    @ObservedObject var session: GameSession
    @State var player: PartyPlayer
    let isNew: Bool
    var mine = false
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false
    @State private var editingArc = false

    /// The arc card: its player edits it (here, when they play on this phone); others only see it.
    private var arcSection: some View {
        let arc = session.party.player(player.id)?.arc
        let names = { (id: UUID) -> String? in session.party.player(id).map { $0.character.isEmpty ? $0.name : $0.character } }
        return Section {
            if let arc { Text(arc.forDM(name: names)).font(.callout) }
            if session.playsHere(player.id) {
                Button(arc == nil ? "Fill in the arc card" : "Change the arc card", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                    editingArc = true
                }
            } else if arc == nil {
                Text("Not filled in yet.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Arc card")
        } footer: {
            Text("What \(player.character) wants, a flaw or fear, a line they won't cross, and bonds. Only their player changes it.")
        }
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $player.name)
                HStack {
                    TextField(player.id == session.party.hostID ? "The story's main character" : "Character (the DM can fill this in)",
                              text: $player.character)
                    Menu {
                        if let main = session.mainCharacter {
                            Button("\(main.name) (main character)") { player.character = main.name; player.characterKey = main.key }
                        }
                        ForEach(session.visualGuide.entries.filter { $0.kind == "character" }) { e in
                            Button(e.name) { player.character = e.name; player.characterKey = e.key }
                        }
                    } label: { Image(systemName: "person.crop.circle.badge.questionmark").frame(minWidth: 44, minHeight: 44) }
                    .accessibilityLabel("Choose a character")
                }
                Toggle("Here", isOn: $player.present)
            }
            if !isNew { photoSection }
            if !isNew, session.party.isMultiplayer {
                // Part of this page's draft: kept when the page is saved, like the fields above.
                FaceEditorSection(face: session.faceRecipe(for: player), isOwn: session.faceIsHandMade(player),
                                  ofPlayer: player.faceOfPlayer, about: player.aboutMe,
                                  choose: { ofPlayer, about in
                                      let about = ReactionFaceRules.cleanAboutMe(about)
                                      player.faceOfPlayer = ofPlayer
                                      if about != player.aboutMe { player.aboutMe = about; player.myFace = nil }
                                  },
                                  save: { made in
                                      if player.faceOfPlayer && (made != nil || player.myFace != nil) { player.myFace = made } else { player.face = made }
                                  })
            }
            if !isNew, !player.character.isEmpty { arcSection }
            Section {
                TextField("e.g. stays near Mira, avoids fights, never spends money", text: $player.autopilot, axis: .vertical)
                    .lineLimit(1...4)
            } header: {
                Text("While away, their character...")
            } footer: {
                Text("On autopilot a character follows these wishes and their profile. They can't die or make an irreversible choice while their player is away.")
            }
            Section {
                ForEach(ContentDial.allCases) { d in
                    DialPicker(title: d.label, level: $player.dials[d.rawValue], unsetLabel: "Story default")
                }
                TextField("Leave out entirely, e.g. spiders, harm to animals", text: $player.hardLines, axis: .vertical)
                    .lineLimit(1...3)
            } header: {
                Text("Their limits")
            } footer: {
                Text("While they're here, the story stays within these. Hard lines always apply. Anyone can also say or tap \"skip\" to ask to move past a moment, without saying why. The players here vote on it, and nobody sees who asked.")
            }
            Section {
                TextField("How they like to play, and how their character tends to act", text: $player.profile, axis: .vertical)
                    .lineLimit(2...6)
            } header: {
                Text("Personality profile")
            } footer: {
                Text("The DM writes and updates this as it gets to know them. Edit it any time.")
            }
            if !player.held.isEmpty {
                Section("Waiting for them") {
                    ForEach(player.held, id: \.self) { d in
                        Text(d).rowActions("this message", [.remove("Delete", ask: "Delete this waiting message?") {
                            player.held.removeAll { $0 == d }
                        }])
                    }
                }
            }
            if !isNew, mine {
                Section {
                    Button(player.present ? "Step away" : "I'm back", systemImage: "figure.walk") { player.present.toggle() }
                } footer: {
                    Text("While you're away, your character stays with the group on autopilot, and big personal choices wait for you.")
                }
            }
            if !isNew, !mine {
                Section {
                    Button("Remove from this story", role: .destructive) { confirmRemove = true }
                }
            }
        }
        .navigationTitle(isNew ? "New player" : player.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                Button("Add") {
                    player.name = player.name.trimmingCharacters(in: .whitespaces)
                    session.addPlayer(player)
                    dismiss()
                }
                .disabled(player.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onDisappear {
            guard !isNew, session.party.player(player.id) != nil else { return }
            let before = session.party.player(player.id)
            if let before, before.present != player.present { session.setPresent(player.id, player.present) }
            var p = player
            p.inbox = session.party.player(player.id)?.inbox ?? p.inbox    // don't undo messages that arrived meanwhile
            p.turns = session.party.player(player.id)?.turns ?? p.turns
            p.photo = session.party.player(player.id)?.photo      // set or removed from the photo buttons
            p.arc = session.party.player(player.id)?.arc          // changed in its own sheet, by its player
            p.arcOffered = session.party.player(player.id)?.arcOffered ?? p.arcOffered
            session.updatePlayer(p)
        }
        .confirmationDialog("Remove \(player.name)?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { session.removePlayer(player.id); dismiss() }
        } message: {
            Text("The DM writes their character out or keeps them in the background.")
        }
        .window(isPresented: $editingArc) {
            ArcCardEditor(character: player.character, others: session.arcOthers(for: player.id),
                          card: session.party.player(player.id)?.arc ?? ArcCard()) {
                session.setArc($0, for: player.id)
            }
        }
    }
}

private struct DialPicker: View {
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

    var body: some View {
        let party = session.party
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("Playing now:").font(.caption).foregroundStyle(.secondary).oneLine()
                    ForEach(party.players) { p in chip(p, active: p.id == party.active?.id) }
                }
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
                ButtonRow(spacing: 6) {
                    Text(p.name)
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
        .background(.theme(.accent, 0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Pass-the-phone screen: one player reads what only they should know, or makes a secret move.
struct PrivateScreenView: View {
    @ObservedObject var session: GameSession
    let screen: GameSession.PrivateScreen
    @State private var revealed = false
    @State private var reply = ""

    var body: some View {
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
                                                .disabled(session.phase == .thinking)
                                        }
                                    }
                                }
                            }
                        }
                        Section {
                            TextField(screen.composing ? "What do you do, in secret?" : "Reply in secret (optional)", text: $reply.turnLimited, axis: .vertical)
                                .lineLimit(2...5)
                            TurnLimitCounter(text: reply)
                            Button("Send secret move", systemImage: "eye.slash") {
                                let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !screen.composing { session.markRead(screen.playerID) }
                                session.sendSecret(from: screen.playerID, t)
                            }
                            .disabled(reply.trimmingCharacters(in: .whitespaces).isEmpty || session.phase == .thinking
                                      || TypedText.isOverLimit(reply))
                        } footer: {
                            Text("The others will only see that \(name) did something in secret, plus whatever their characters could notice.")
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
                // Players on their own time: who has moved (how long a round lasts is in Turns and votes).
                ForEach(session.party.onOwnTime) { p in
                    LabeledContent(p.name, value: session.party.ownTimeMoves[p.id.uuidString] == nil ? "no move yet" : "moved")
                }
                if let d = session.party.deadline, !session.party.onOwnTime.isEmpty {
                    LabeledContent("This round ends", value: d.formatted(date: .abbreviated, time: .shortened))
                }
                Button("Check for moves now", systemImage: "arrow.clockwise") { cloud.checkNow() }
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

private extension PlayerEditor {
    /// The character's photo: on the character's visual guide entry once there is one, else waiting with the player.
    var entryKey: String? {
        player.characterKey.isEmpty || session.visualGuide.entry(player.characterKey) == nil ? nil : player.characterKey
    }

    var photoFile: String? {
        entryKey.flatMap { session.visualGuide.entry($0)?.photo } ?? session.party.player(player.id)?.photo
    }

    var photoSection: some View {
        Section {
            if let file = photoFile {
                StoredImage(url: StoryStore.shared.imageURL(file, story: session.story), fit: true, viewable: true)
                    .frame(maxWidth: .infinity).frame(height: 160)
            }
            CharacterPhotoButtons(hasPhoto: photoFile != nil) { jpeg in
                if let key = entryKey { session.setPhoto(jpeg, forEntry: key) } else { session.setPhoto(jpeg, forPlayer: player.id) }
            }
            if photoFile != nil {
                Button("Remove photo", systemImage: "trash", role: .destructive) {
                    if let key = entryKey { session.removePhoto(key: key) }
                    session.removePhoto(forPlayer: player.id)
                }
            }
        } header: {
            Text("Character photo")
        } footer: {
            Text("Their character is painted to look like the person in the photo (with On this iPhone pictures or your PC with Qwen Edit; otherwise from a description of it). \(PhotoConsent.footer)")
        }
    }
}
