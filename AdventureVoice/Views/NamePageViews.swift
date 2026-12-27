import SwiftUI

// One page for every name (decision record §3d): the Codex's names, a name tapped in the story, a Players row and
// My character all open it. It joins the world entry, the look and the players (Core/NamePages.swift), and a
// section shows only when it has something for this phone. The host's page is here; a joined phone's is
// GuestNamePage below.

/// What a host's name page is opened on.
enum NamePageTarget: Hashable {
    case name(String)      // a world entry's id, or "guide:<key>" for a look with no entry the host can see
    case player(UUID)
}

/// A name's page on the host's phone.
struct NamePageView: View {
    @ObservedObject var session: GameSession
    let target: NamePageTarget
    var mine = false                          // opened from My character: the player on this phone
    let open: (CodexPage) -> Void             // the picture it's seen in, on the window's stack (CodexStack)
    @State private var draft: PartyPlayer?    // the Player section's edits, saved when the page closes
    @State private var original: PartyPlayer? // the player as the page opened, to save only what changed
    @State private var editingLook: VisualEntry?
    @State private var editingFact: BodyPage.Row?
    @State private var bodyChanged = false    // their sheet may show the old body: painting again is offered
    @State private var makingDesign = false
    @State private var editingArc = false
    @State private var confirmRemove = false
    @State private var redrawAsked = false
    @Environment(\.windows) private var windows
    @Environment(\.dismiss) private var dismiss

    init(session: GameSession, target: NamePageTarget, mine: Bool = false, open: @escaping (CodexPage) -> Void) {
        _session = ObservedObject(wrappedValue: session)
        self.target = target
        self.mine = mine
        self.open = open
        let player = Self.resolve(session, target).player
        _draft = State(initialValue: player)
        _original = State(initialValue: player)
    }

    /// What the page joins, as the host may see it.
    struct Page {
        var entry: WorldEntry?
        var seen: WorldRules.Seen?
        var look: VisualEntry?
        var designs: [VisualEntry] = []        // the shared designs it shows
        var otherDesigns: [VisualEntry] = []   // the ones it could show too
        var players: [PartyPlayer] = []
        var player: PartyPlayer?               // the one whose Player section shows
        var hidden = false                     // opened on an entry hidden from the host
        var name = ""
        var world: [WorldRules.Seen] = []      // the host's view it was joined from, for its ties and pictures
    }

    static func resolve(_ session: GameSession, _ target: NamePageTarget) -> Page {
        let view = session.hostWorldView          // built once: it's the costly part
        let ids = Set(view.map(\.id))
        let unseen = session.world.entries.filter { $0.kind != .design && !ids.contains($0.id) }
        let looks = Codex.visibleLooks(session.visualGuide.entries, hidden: unseen,
                                       withheld: WorldRules.withheldNames(session.world, shown: view.flatMap { [$0.name] + $0.aliases }))
        var page = Page()
        page.world = view
        switch target {
        case .name(let id):
            if id.hasPrefix("guide:") {
                let key = String(id.dropFirst("guide:".count))
                page.look = looks.first { $0.key == key }
                page.entry = page.look.flatMap { NamePages.entry(for: $0, in: session.world) }
            } else {
                page.entry = session.world.entry(id)
                page.look = page.entry.flatMap { NamePages.look(for: $0, in: looks) }
            }
        case .player(let id):
            page.player = session.party.player(id)
            page.look = page.player.flatMap { NamePages.look(of: $0, in: looks) }
            page.entry = page.look.flatMap { NamePages.entry(for: $0, in: session.world) }
                ?? page.player.flatMap { $0.character.isEmpty ? nil : session.world.find($0.character) }
        }
        if let e = page.entry, e.kind != .design {
            page.seen = view.first { $0.id == e.id }
            if page.seen == nil {
                // Hidden from the host: never its look or its words. A player's page still shows the player.
                page.entry = nil
                page.look = nil
                page.hidden = page.player == nil
            }
        }
        if case .name = target, page.entry == nil, page.look == nil { page.hidden = true }    // gone, or hidden
        page.designs = session.visualGuide.pageDesigns(look: page.look, entry: page.entry, among: looks)
        page.otherDesigns = looks.filter { d in d.kind == SharedDesignRules.kind && !page.designs.contains { $0.key == d.key } }
        let names = (page.entry?.names ?? []) + [page.look?.name, page.player?.character].compactMap { $0 }
        page.players = NamePages.players(key: page.look?.key, names: names, in: session.party.players)
        if let p = page.player, !page.players.contains(where: { $0.id == p.id }) { page.players.insert(p, at: 0) }
        if page.player == nil { page.player = page.players.first }
        let character = page.player.map { $0.character.isEmpty ? $0.name : $0.character }
        page.name = page.seen?.name ?? page.look?.name ?? character ?? ""
        return page
    }

    var body: some View {
        let page = Self.resolve(session, target)
        let known = session.pageView(page.world)
        let ties = NameTies.known(known)
        Form {
            if page.hidden {
                Text("This entry is hidden from you.").foregroundStyle(.secondary)
            } else {
                pictureSection(page)
                knownSection(page, status: page.seen.flatMap { NameTies.status(of: $0.id, in: ties) })
                if let s = page.seen, let secret = s.secret, !secret.isEmpty {
                    Section("Only the DM knows") {
                        Text(secret)
                        Button("Hide this again", systemImage: "eye.slash") { session.hideFromHost(s.id) }
                    }
                }
                if let s = page.seen { NameTiesSection(groups: NameTies.groups(for: s.id, in: ties)) }
                lookSection(page)
                if let key = page.look?.key { bodySection(key) }
                designsSection(page)
                if let key = page.look?.key {
                    SeenInSection(chapters: session.seenIn(key, in: known), picture: { session.imageURL(file: $0) }) {
                        open(.picture(chapter: $0.chapter, turn: $0.turn))
                    }
                }
                photoSection(page)
                paintingSection(page)
                if let look = page.look, look.kind == "place" { PlaceViewsSection(session: session, key: look.key) }
                if let player = Binding($draft) {
                    PlayerSections(session: session, player: player, isNew: false, mine: mine,
                                   editArc: { editingArc = true }, remove: { confirmRemove = true })
                }
                Section {
                    Button("Voices", systemImage: "speaker.wave.2") { windows.show { CastVoicesView(session: session) } }
                    if !page.name.isEmpty, page.entry != nil || page.look != nil || !(page.player?.character.isEmpty ?? true) {
                        Button("Ask the DM about this", systemImage: "questionmark.bubble") {
                            windows.show { AskDMView(session: session, request: AskRequest(question: "Tell me more about \(page.name).")) }
                        }
                    }
                }
            }
        }
        .navigationTitle(page.hidden ? Codex.hiddenName : page.name.isEmpty ? "New character" : page.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .onDisappear(perform: save)
        // The sections' windows and questions open from here, the page's root (WindowHost says why).
        .window(item: $editingLook) { LookEditor(session: session, entry: $0) }
        .window(item: $editingFact) { row in
            BodyFactSheet(row: row) { value in
                guard let key = page.look?.key else { return nil }
                let problem = session.setBody(row.key, to: value, for: key)
                if problem == nil, row.key != "weight" { bodyChanged = true }      // no picture shows a weight
                return problem
            }
        }
        .window(isPresented: $makingDesign) { NewDesignSheet(session: session, forKey: page.entry?.id) }
        .window(isPresented: $editingArc) {
            if let p = draft {
                ArcCardEditor(character: p.character, others: session.arcOthers(for: p.id),
                              card: session.party.player(p.id)?.arc ?? ArcCard()) { session.setArc($0, for: p.id); return true }
            }
        }
        .confirmationDialog("Remove \(draft?.name ?? "them")?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) {
                if let id = draft?.id { draft = nil; session.removePlayer(id) }
                dismiss()
            }
        } message: {
            Text("The DM writes their character out or keeps them in the background.")
        }
    }

    // MARK: Sections

    @ViewBuilder private func pictureSection(_ page: Page) -> some View {
        let url = page.entry.flatMap { session.worldPictureURL($0.id) }
            ?? page.look?.referenceImage.map { StoryStore.shared.imageURL($0, story: session.story) }
        if let url, FileManager.default.fileExists(atPath: url.path) {
            Section {
                StoredImage(url: url, fit: true, viewable: true, description: page.name)
                    .frame(maxWidth: .infinity).frame(height: 220)
            }
        }
    }

    @ViewBuilder private func knownSection(_ page: Page, status: String?) -> some View {
        // A player with no character yet has only the Player section.
        let playedBy = page.players.filter { !$0.character.isEmpty }
        if !playedBy.isEmpty || page.seen != nil {
            Section {
                if !playedBy.isEmpty {
                    LabeledContent("Played by", value: playedBy.map(\.name).joined(separator: ", "))
                }
                if let s = page.seen {
                    if let status { Text(status).font(.subheadline).foregroundStyle(.secondary) }
                    if s.claim { ClaimMark() }
                    if !s.text.isEmpty { Text(s.text) }
                    if DMDescribe.isThin(s.text), let e = page.entry { describeRow(e) }
                    if !s.aliases.isEmpty {
                        Text("Also called " + s.aliases.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// Nothing (or only a few words) is known about this entry yet: the DM can describe it with the next turn.
    /// The real DM writes it, since what the players learn is story and only it knows the secrets to stay true to.
    @ViewBuilder private func describeRow(_ e: WorldEntry) -> some View {
        if session.describeAsked(e.id) {
            Label("The DM describes it with the next move.", systemImage: "sparkles")
                .font(.caption).foregroundStyle(.secondary)
            if session.applyNowBlocked == nil {
                Button("Apply now", systemImage: "paperplane") { session.applyNow() }
            }
        } else {
            Button("Ask the DM to describe it", systemImage: "sparkles") { session.askDMToDescribe(e.id) }
        }
    }

    @ViewBuilder private func lookSection(_ page: Page) -> some View {
        if let look = page.look {
            Section {
                Text(look.look.isEmpty ? "No description yet." : look.look)
                if let line = NamePageView.kindLine(look, in: session.visualGuide) {
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                if let n = look.layers?.filter({ $0.secret != true }).count, n > 0 {
                    Text(n == 1 ? "1 change over time" : "\(n) changes over time").font(.caption).foregroundStyle(.secondary)
                }
                if let tips = session.lookTip(look.key) { TipBadge(count: tips.tips.count) }
                Button("Change the look...", systemImage: "pencil") { editingLook = look }
            } header: {
                Text("Look")
            }
        }
    }

    @ViewBuilder private func bodySection(_ key: String) -> some View {
        let rows = session.visualGuide.bodyRows(key, now: session.storyNow)
        if !rows.isEmpty {
            let sheet = bodyChanged && session.canMakeSheets && session.visualGuide.entry(key)?.sheet == true
                && !session.paintingSheets.contains(key) && session.sheetDrafts[key] == nil
            BodySection(rows: rows, edit: { editingFact = $0 },
                        use: { if session.useSuggestedBody(for: [key]) { bodyChanged = true } },
                        confirmAge: { if session.confirmAge(for: key) { bodyChanged = true } },
                        paintAgain: sheet ? {
                            if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
                            session.repaintSheet(key)
                            bodyChanged = false
                        } : nil)
        }
    }

    /// What it shares with others: the banner it flies, the uniform it wears, how it's built. A name with a look gets
    /// its designs in the look's window, which also says where on it they show; a house or a realm has only this page.
    @ViewBuilder private func designsSection(_ page: Page) -> some View {
        let group = page.look == nil && page.entry?.kind.givesDesigns == true
        let fromPeople = page.designs.contains { takeOff($0, page).isEmpty }
        if !page.designs.isEmpty || group {
            Section {
                ForEach(page.designs) { d in
                    let actions = takeOff(d, page)
                    Button { editingLook = d } label: {
                        HStack {
                            LabeledContent(SharedDesignRules.Form(d.form).pageLabel(flies: group || page.look?.kind == "place"), value: d.name)
                            if !actions.isEmpty { RowActionsButton(name: d.name, actions: actions) }
                        }
                    }
                    .rowActions(d.name, actions, button: false)
                }
                if group {
                    Menu {
                        ForEach(page.otherDesigns) { d in
                            Button(d.name) { if let id = page.entry?.id { session.setDesign(d.key, for: id) } }
                        }
                        Button("New design...", systemImage: "plus") { makingDesign = true }
                    } label: {
                        // The whole row opens the menu, not just the words.
                        Label("Add a design", systemImage: "seal").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                }
            } header: {
                Text("Shared designs")
            } footer: {
                Text(group ? "A sigil, uniform, pattern or building style. Everyone and everything that belongs to \(page.name) is painted with it."
                           : fromPeople ? "Painted the same on everything that shows them. One that a whole people shows comes off on that people's page."
                           : "Painted the same on everything that shows them.")
            }
        }
    }

    /// A design from its people comes off in that people's look, not here.
    private func takeOff(_ d: VisualEntry, _ page: Page) -> [RowAction] {
        guard let key = page.look?.key ?? page.entry?.id,
              page.look?.shares?.contains(where: { $0.key == d.key }) == true
                || page.entry.map({ WorldRules.showsDesign(d.key, on: $0) }) == true else { return [] }
        return [RowAction(title: "Take it off", systemImage: "minus.circle") { session.removeDesign(d.key, from: key) }]
    }

    /// The one place a character's photo is set: on its look once there is one, else waiting with the player.
    @ViewBuilder private func photoSection(_ page: Page) -> some View {
        let key = page.look?.kind == "character" ? page.look?.key : nil
        if key != nil || (page.look == nil && draft?.character.isEmpty == false) {
            let player = draft?.id
            let file = key.flatMap { session.visualGuide.entry($0)?.photo } ?? player.flatMap { session.party.player($0)?.photo }
            Section {
                if let file {
                    StoredImage(url: StoryStore.shared.imageURL(file, story: session.story), fit: true, viewable: true)
                        .frame(maxWidth: .infinity).frame(height: 180)
                }
                CharacterPhotoButtons(hasPhoto: file != nil) { jpeg in
                    if let key { session.setPhoto(jpeg, forEntry: key) } else if let player { session.setPhoto(jpeg, forPlayer: player) }
                }
                if file != nil {
                    if let key, session.canMakeSheets, !session.paintingSheets.contains(key) {
                        Button("Paint again from the photo", systemImage: "paintbrush") { session.redrawFromPhoto(key) }
                    }
                    Button("Remove photo", systemImage: "trash", role: .destructive) {
                        if let key { session.removePhoto(key: key) }
                        if let player { session.removePhoto(forPlayer: player) }
                    }
                }
            } header: {
                Text("Painted from a photo")
            } footer: {
                Text(session.canMakeSheets
                     ? "\(session.painterAtStart) paints the character to look like the person in the photo, and the look is rewritten to match. \(PhotoConsent.footer)"
                     : "Painting from a photo needs On this iPhone pictures or your PC (ComfyUI with Qwen Edit). Until then the look is rewritten to match the photo, and pictures follow it. \(PhotoConsent.footer)")
            }
        }
    }

    @ViewBuilder private func paintingSection(_ page: Page) -> some View {
        let lore = page.entry.map { e in session.lorePainting.contains(e.id) || session.canPaintLore } ?? false
        let redraw = page.look.map { $0.kind != SharedDesignRules.kind } ?? false
        if lore || redraw {
            Section {
                if let e = page.entry {
                    if session.lorePainting.contains(e.id) {
                        HStack { ProgressView().controlSize(.small); Text("Painting...").font(.caption) }
                    } else if session.canPaintLore {
                        Button(e.picture == nil ? "Paint it" : "Paint again", systemImage: "paintbrush") {
                            if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
                            session.paintLore(e.id)
                        }
                    }
                }
                if let look = page.look, redraw {
                    Button("Paint every picture again", systemImage: "arrow.triangle.2.circlepath") {
                        session.offerRedraw(key: look.key)
                        if session.redrawOffer == nil { session.notice = "No kept pictures show \(look.name) yet." } else { redrawAsked = true }
                    }
                    if redrawAsked { Text("Choose which pictures under the story.").font(.caption).foregroundStyle(.secondary) }
                }
            } header: {
                Text("Painting")
            } footer: {
                if redraw { Text("Paint every picture again: you choose all of them or from a chapter on. The old pictures stay a swipe away.") }
            }
        }
    }

    /// Back from a page this one led to: what changed meanwhile shows. Edits were saved when that page opened.
    private func refresh() {
        guard let id = original?.id, draft == original else { return }
        draft = session.party.player(id)
        original = draft
    }

    /// The Player section's edits go back to the party when the page closes or another opens on top: only the fields
    /// changed here, so what a joined phone or the DM changed while the page was open stays (just reading a page
    /// changes nothing).
    private func save() {
        guard let draft, let original, draft != original, session.party.player(draft.id) != nil else { return }
        self.original = draft
        if draft.present != original.present { session.setPresent(draft.id, draft.present) }
        guard var p = session.party.player(draft.id) else { return }
        p.takeEdits(from: original, to: draft)
        guard p != session.party.player(draft.id) else { return }
        session.updatePlayer(p)
    }

    /// The small line under a look: the people it's one of, or what a design is.
    static func kindLine(_ e: VisualEntry, in guide: VisualGuide) -> String? {
        if e.kind == SharedDesignRules.kind { return SharedDesignRules.Form(e.form).label }
        return guide.kind(of: e).map { "One of the \($0.name)" }
    }
}

/// The names this one is tied to, under plain labels; each opens its own page. Only names the reader can see are here
/// (NameTies), and with none there's no section.
struct NameTiesSection: View {
    let groups: [NameTies.Group]

    var body: some View {
        if !groups.isEmpty {
            Section("Ties") {
                ForEach(groups) { g in
                    ForEach(g.names) { n in
                        NavigationLink(value: CodexPage.card(n.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                if n == g.names.first { Text(g.label).font(.caption).foregroundStyle(.secondary) }
                                Text(n.name)
                            }
                        }
                        .accessibilityLabel("\(g.label): \(n.name)")
                    }
                }
            }
        }
    }
}

/// The pictures a name is seen in, the latest first, in one row that scrolls sideways: a main character can have a
/// hundred of them, and the page goes on below. Each opens with the words it was painted for.
struct SeenInSection: View {
    let chapters: [ChapterPages.SeenIn]
    let picture: (String) -> URL
    let open: (ChapterPages.Turn) -> Void
    @ScaledMetric(relativeTo: .caption) private var scaled: CGFloat = 128
    @ScaledMetric(relativeTo: .caption) private var line: CGFloat = 18

    private struct Shot: Identifiable {
        let scene: ChapterPages.Scene
        let label: String
        var id: ChapterPages.Turn { scene.turn }
    }

    private var shots: [Shot] {
        chapters.reversed().flatMap { c in c.scenes.indices.reversed().map { Shot(scene: c.scenes[$0], label: c.label(of: $0)) } }
    }

    var body: some View {
        let width = min(scaled, 240)
        if !chapters.isEmpty {
            Section("Seen in") {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(shots) { s in
                            Button { open(s.scene.turn) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    // Hidden from VoiceOver: the button's own label says it, and readable it would give
                                    // the button the picture's identifier (HomeCard).
                                    StoredImage(url: picture(s.scene.file), corner: 8)
                                        .frame(width: width, height: width * 0.75)
                                        .accessibilityHidden(true)
                                    Text("Chapter \(s.scene.turn.chapter)").font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                }
                                .frame(width: width, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(s.label)
                        }
                    }
                    .padding(.horizontal)
                }
                .accessibilityIdentifier("sidewaysRow")        // the layout check knows its pictures go on past the edge
                .frame(height: width * 0.75 + 4 + line)        // a lazy row in a form has no height of its own
                .padding(.vertical, 10)
                .listRowInsets(EdgeInsets())
            }
        }
    }
}

/// A name's page in its own window: a name tapped in the story.
struct NamePageWindow: View {
    @ObservedObject var session: GameSession
    let target: NamePageTarget
    @Environment(\.dismiss) private var dismiss
    @State private var path: [CodexPage] = []

    var body: some View {
        CodexStack(session: session, path: $path) {
            NamePageView(session: session, target: target) { path.append($0) }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear { session.ensureHost() }
    }
}

/// A player's details: name and character, here, reaction faces, arc card, while away, limits, profile and
/// what waits for them. On a name's page, and (isNew) when a player is added. `mine`: the player on this phone,
/// so it reads as theirs and can't remove them. Its windows open from the page's root (editArc, remove).
struct PlayerSections: View {
    @ObservedObject var session: GameSession
    @Binding var player: PartyPlayer
    let isNew: Bool
    var mine = false
    var editArc: () -> Void = {}
    var remove: () -> Void = {}

    var body: some View {
        Section {
            TextField("Name", text: $player.name)
            HStack {
                TextField(player.id == session.party.hostID ? "The story's main character" : "Character (the DM can fill this in)",
                          text: $player.character)
                Menu {
                    if let main = session.mainCharacter {
                        Button("\(main.name) (main character)") { player.character = main.name; player.characterKey = main.key }
                    }
                    ForEach(session.hostLooks.filter { $0.kind == "character" }) { e in
                        Button(e.name) { player.character = e.name; player.characterKey = e.key }
                    }
                } label: { Image(systemName: "person.crop.circle.badge.questionmark").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Choose a character")
            }
            Toggle("Here", isOn: $player.present)
        } header: {
            Text("Player")
        }
        if !isNew, session.party.isMultiplayer {
            // Part of the page's draft: kept when the page is saved, like the fields above.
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
            TextField("e.g. stays near the group, avoids fights, never spends money", text: $player.autopilot, axis: .vertical)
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
                Button("Remove from this story", role: .destructive) { remove() }
            }
        }
    }

    /// The arc card: its player edits it (here, when they play on this phone); others only see it.
    private var arcSection: some View {
        let arc = session.party.player(player.id)?.arc
        let names = { (id: UUID) -> String? in session.party.player(id).map { $0.character.isEmpty ? $0.name : $0.character } }
        return Section {
            if let arc { Text(arc.forDM(name: names)).font(.callout) }
            if session.playsHere(player.id) {
                Button(arc == nil ? "Fill in the arc card" : "Change the arc card", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                    editArc()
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
}

// MARK: A joined phone

/// A name's page on a joined phone, from the cards the host sent it. Everyone sees what their character knows;
/// their own character's page adds the Look and Player sections (no new data on the wire). `id` nil: their own
/// character, which has no card yet.
struct GuestNamePage: View {
    @ObservedObject var guest: TableGuest
    let id: String?
    /// Opens another of the story's pages in the same window.
    let open: (CodexPage) -> Void
    @Environment(\.windows) private var windows
    @State private var editingArc = false
    @State private var picked: Data?                 // a photo chosen and not yet sent: the player is asked first
    @State private var sentPhoto = false
    @State private var change = ""
    @State private var inStory = true
    @State private var sentChange = false
    @State private var sounds = ""
    @State private var sentSounds = false

    var body: some View {
        let card = id.flatMap { id in guest.world.first { $0.id == id } }
        let me = guest.state?.you
        let own = me.map { me in card.map { NamePages.isOwn($0, character: me.character) } ?? (id == nil) } ?? false
        let name = card?.name ?? me.map { $0.character.isEmpty ? "My character" : $0.character } ?? ""
        let ties = NameTies.known(guest.world)
        Form {
            if id != nil, card == nil {
                Text("This entry isn't here any more.").foregroundStyle(.secondary)
            } else {
                if let card, let url = pictureURL(card) {
                    Section {
                        StoredImage(url: url, fit: true, viewable: true, description: card.name)
                            .frame(maxWidth: .infinity).frame(height: 220)
                            .id(guest.pictureTick)          // a picture that just arrived shows
                    }
                }
                let playedBy = playedBy(card, own: own, me: me)
                if card != nil || !playedBy.isEmpty {
                    Section {
                        if !playedBy.isEmpty { LabeledContent("Played by", value: playedBy.joined(separator: ", ")) }
                        if let card {
                            if let status = NameTies.status(of: card.id, in: ties) {
                                Text(status).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if card.isClaim { ClaimMark() }
                            if !card.text.isEmpty { Text(card.text) }
                            if let aliases = card.aliases, !aliases.isEmpty {
                                Text("Also called " + aliases.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let card {
                    NameTiesSection(groups: NameTies.groups(for: card.id, in: ties))
                    SeenInSection(chapters: guest.seenIn(card.id), picture: guest.pictureFile) {
                        open(.picture(chapter: $0.chapter, turn: $0.turn))
                    }
                }
                if own, let me {
                    lookSections(me)
                    playerSections(me)
                } else if id == nil {
                    Text("Pick who you're playing first.").foregroundStyle(.secondary)
                }
                Section {
                    Button("Voices", systemImage: "speaker.wave.2") { windows.show { GuestVoicesView(guest: guest) } }
                    if card != nil || me?.character.isEmpty == false {
                        Button("Ask the DM about this", systemImage: "questionmark.bubble") {
                            windows.show { GuestAskView(guest: guest, request: AskRequest(question: "Tell me more about \(name).")) }
                        }
                    }
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .window(isPresented: $editingArc) { arcEditor }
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

    /// The players whose character this is, from the table's seats.
    private func playedBy(_ card: WorldCard?, own: Bool, me: PartyPlayer?) -> [String] {
        let seats = guest.state?.seats ?? []
        if let card { return seats.filter { NamePages.isOwn(card, character: $0.character) }.map(\.name) }
        return own ? [me?.name].compactMap { $0 } : []
    }

    /// The player's own character's look: a photo the host's phone draws them from (sent once, not kept here),
    /// reaction faces, and changes over the story (older, injured, a new outfit) or fixes the DM writes in.
    @ViewBuilder private func lookSections(_ me: PartyPlayer) -> some View {
        let who = me.character.isEmpty ? "Your character" : me.character
        Section {
            TextField("e.g. cut her hair short, lost his left arm, five years older", text: $change, axis: .vertical)
                .lineLimit(2...4)
            TurnLimitCounter(text: change)
            QuickTipRows(text: change, field: .lookChange)
            Picker("This is", selection: $inStory) {
                Text("A change in the story").tag(true)
                Text("A fix for the whole story").tag(false)
            }
            Button("Ask for a look change", systemImage: "paperplane") {
                guard guest.send(.characterLook(change, changed: inStory)) else { return }
                change = ""
                sentChange = true
            }
            .disabled(change.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || TypedText.isOverLimit(change))
            if sentChange { Label("The DM adds it with the next turn", systemImage: "checkmark.circle").foregroundStyle(.theme(.success)) }
        } header: {
            Text("Look")
        } footer: {
            Text("A change in the story keeps the old look for earlier pictures. After a fix, the host can paint the old pictures again.")
        }
        Section {
            CharacterPhotoButtons(hasPhoto: sentPhoto) { jpeg in picked = jpeg }
            if sentPhoto { Label("Sent to the host", systemImage: "checkmark.circle").foregroundStyle(.theme(.success)) }
        } header: {
            Text("Painted from a photo")
        } footer: {
            Text(CharacterPhotoRules.toHostFooter(who: who))
        }
        // The host's phone works the face out and sends it back: `you` and the table's faces follow.
        FaceEditorSection(face: guest.faceRecipe(player: me.id.uuidString),
                          isOwn: me.faceOfPlayer && me.myFace != nil || !me.faceOfPlayer && me.face != nil,
                          ofPlayer: me.faceOfPlayer, about: me.aboutMe,
                          choose: { guest.send(.faceSource(ofPlayer: $0, about: $1)) },
                          save: { guest.send(.face($0)) })
    }

    @ViewBuilder private func playerSections(_ me: PartyPlayer) -> some View {
        let here = me.present || me.ownTime
        Section {
            if !me.character.isEmpty {
                Button(me.arc == nil ? "Fill in the arc card" : "Arc card", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                    editingArc = true
                }
            }
            NavigationLink { GuestLimits(guest: guest, player: me) } label: {
                Label("Limits and autopilot", systemImage: "slider.horizontal.3").rowLabel()
            }
            Button(here ? "Step away" : "I'm back", systemImage: "figure.walk") { guest.send(.present(!here)) }
        } header: {
            Text("Player")
        } footer: {
            Text(here ? "While you're away, your character stays with the group on autopilot, and big personal choices wait for you."
                      : "You're away: your character is on autopilot.")
        }
        if !me.character.isEmpty {
            Section {
                TextField("e.g. mah-RAH", text: $sounds)
                TurnLimitCounter(text: sounds, limit: TableMoveRules.maxPronunciationLength)
                Button("Send to the host", systemImage: "paperplane") {
                    guard guest.send(.pronounce(sounds)) else { return }
                    sounds = ""
                    sentSounds = true
                }
                .disabled(sounds.trimmingCharacters(in: .whitespaces).isEmpty
                          || TypedText.isOverLimit(sounds, limit: TableMoveRules.maxPronunciationLength))
                if sentSounds { Label("Every voice says it this way from now on", systemImage: "checkmark.circle").foregroundStyle(.theme(.success)) }
            } header: {
                Text("How the name is said")
            } footer: {
                Text("Syllables split by hyphens, the stressed one in capitals.")
            }
        }
    }

    @ViewBuilder private var arcEditor: some View {
        if let state = guest.state, let me = state.you {
            ArcCardEditor(character: me.character,
                          others: state.seats.filter { $0.id != me.id }.map { (id: $0.id, name: $0.character.isEmpty ? $0.name : $0.character) },
                          card: me.arc ?? ArcCard(), suggested: state.arcSuggestion) { guest.send(.arc($0)) }
        }
    }

    /// Its own picture, or its character's or place's reference picture, once it has arrived from the host.
    private func pictureURL(_ c: WorldCard) -> URL? {
        guard let state = guest.state, let story = state.storyID else { return nil }
        let match = state.pictures.first { $0.key == TableWire.worldKey(c.id) } ?? state.pictures.first { $0.key == c.id }
        guard let p = match, TablePictures.has(p.id, story: story) else { return nil }
        return TablePictures.url(p.id, story: story)
    }
}

/// A name's page on a joined phone in its own window: a name tapped in the story, or My character (`id` is then
/// their character's card, or nil before it has one).
struct GuestNamePageWindow: View {
    @ObservedObject var guest: TableGuest
    let id: String?
    @Environment(\.dismiss) private var dismiss
    @State private var path: [CodexPage] = []

    var body: some View {
        GuestCodexStack(guest: guest, path: $path) {
            GuestNamePage(guest: guest, id: id) { path.append($0) }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    /// My character: the page of the card that is this player's character, if the host has sent one.
    static func mine(_ guest: TableGuest) -> String? {
        guard let me = guest.state?.you else { return nil }
        return guest.world.first { NamePages.isOwn($0, character: me.character) }?.id
    }
}
