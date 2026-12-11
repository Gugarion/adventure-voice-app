import SwiftUI

/// What "Ask the DM" opens with: nothing, a passage the player long-pressed, or a question already typed.
struct AskRequest: Identifiable {
    let id = UUID()
    var about: String? = nil
    var question = ""

    /// The question as it goes to the DM, with the passage it's about.
    static func full(_ question: String, about: String?) -> String {
        guard let about, !about.isEmpty else { return question }
        return "About this part of the story: \"\(about.prefix(600))\"\n\n\(question)"
    }
}

/// A side conversation with the DM on the host's phone. It reads the story but can't change it: nothing here
/// goes into the story, and the turn doesn't move. The host can also leave the DM a change to work in.
struct AskDMView: View {
    @ObservedObject var session: GameSession
    let request: AskRequest
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var suggesting = false
    @State private var asking = false
    @State private var answers: [(q: String, a: String)] = []
    @State private var problem: String?
    @State private var review: DescriptionCheck.Review?
    @State private var reviewed: String?            // the change the tips are about
    @State private var loreShown: PlayView.LoreLink?   // a world name in an answer, opened

    /// Only the host shapes the story out of game; other players at this phone just ask.
    private var isHost: Bool { !session.party.isMultiplayer || session.party.active?.id == session.party.hostID }

    var body: some View {
        NavigationStack {
            Form {
                if let about = request.about, !about.isEmpty {
                    Section("About this part") {
                        Text(about).font(.callout).foregroundStyle(.secondary).lineLimit(6)
                    }
                }
                Section {
                    TextField(suggesting ? "What should change? (e.g. less combat, bring Mira back)" : "Ask about the story, a character, a rule...",
                              text: $question, axis: .vertical)
                        .lineLimit(2...6)
                    if isHost { Toggle("Suggest a change to the story", isOn: $suggesting) }
                    Button(suggesting ? "Give it to the DM" : "Ask", systemImage: suggesting ? "wand.and.stars" : "questionmark.bubble") {
                        submit()
                    }
                    .disabled(asking || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text(suggesting
                         ? "The DM works it in from the next move, quietly, or tap Apply now below. Nobody else sees it."
                         : "Answers come only from what you've seen in the story, so nothing gets spoiled. Asking doesn't change the story.")
                }
                if suggesting, let review, let reviewed, DescriptionCheck.same(reviewed, question), !review.isEmpty {
                    DescriptionTipsSection(review: review, keepTitle: "Give it to the DM anyway", keep: { giveToDM(question) })
                }
                if asking { Section { ProgressView("The DM is thinking...") } }
                if let problem { Section { Text(problem).foregroundStyle(.theme(.alert)) } }
                ForEach(Array(answers.enumerated().reversed()), id: \.offset) { _, qa in
                    Section {
                        Text(qa.q).font(.callout.bold())
                        Text(GameSession.linked(qa.a, links: session.worldLinks))
                    }
                }
                if !session.hostNotes.isEmpty {
                    Section {
                        ForEach(session.hostNotes, id: \.self) { note in
                            Text(note).font(.callout)
                                .rowActions("this note", [.remove(ask: "Remove this note?", message: "It won't go to the DM.") {
                                    session.removeHostNote(note)
                                }])
                        }
                        if isHost {
                            Button { session.applyNow(); dismiss() } label: {
                                Label("Apply now", systemImage: "paperplane").oneLine()
                            }
                            .disabled(session.applyNowBlocked != nil)
                        }
                    } header: { Text("Changes waiting for the DM") } footer: { Text(waitingFooter) }
                }
            }
            .navigationTitle("Ask the DM")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { if question.isEmpty { question = request.question } }
            // A world name in an answer opens its card.
            .environment(\.openURL, OpenURLAction { url in
                guard let id = GameSession.loreID(url) else { return .systemAction }
                loreShown = PlayView.LoreLink(id: id)
                return .handled
            })
        }
        .window(item: $loreShown) { LoreSheet(session: session, id: $0.id) }
    }

    /// When the waiting changes go, said plainly.
    private var waitingFooter: String {
        guard isHost else { return "Goes to the DM with the next move." }
        var t = "Goes to the DM with the next move, or tap Apply now to send everything waiting at once. The options change only if they need to."
        if let why = session.applyNowBlocked { t += "\n" + why }
        return t
    }

    private func giveToDM(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        session.addHostNote(AskRequest.full(q, about: request.about))
        question = ""
        review = nil
        reviewed = nil
    }

    private func submit() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        problem = nil
        if suggesting {
            // Checked first for clashes with the story so far; with tips, they show and the host decides.
            if let reviewed, DescriptionCheck.same(reviewed, q) { giveToDM(q); return }
            asking = true
            Task {
                let r = await session.reviewDescription(AskRequest.full(q, about: request.about), field: .storyChange)
                asking = false
                reviewed = q
                review = r
                if r.isEmpty { giveToDM(q) }
            }
            return
        }
        asking = true
        Task {
            do {
                let a = try await session.askDM(AskRequest.full(q, about: request.about))
                answers.append((q, a))
                question = ""
            } catch {
                problem = error.localizedDescription
            }
            asking = false
        }
    }
}

// MARK: Joined phones

/// "Ask the DM" on a joined phone: the question goes to the host's phone, and the answer comes back to this
/// player alone.
struct GuestAskView: View {
    @ObservedObject var guest: TableGuest
    let request: AskRequest
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var lastBeforeAsking: String?     // the newest answer when the question went
    @State private var loreShown: PlayView.LoreLink?   // a world name in an answer, opened

    var body: some View {
        let asked = (guest.state?.you?.inbox ?? []).filter { $0.question != nil }
        let newest = asked.last?.id.uuidString ?? "none"
        let waiting = lastBeforeAsking == newest
        NavigationStack {
            Form {
                if let about = request.about, !about.isEmpty {
                    Section("About this part") {
                        Text(about).font(.callout).foregroundStyle(.secondary).lineLimit(6)
                    }
                }
                Section {
                    TextField("Ask about the story, a character, a rule...", text: $question, axis: .vertical)
                        .lineLimit(2...6)
                    Button("Ask", systemImage: "questionmark.bubble") {
                        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !q.isEmpty else { return }
                        guest.send(.ask(question: AskRequest.full(q, about: request.about), term: nil))
                        lastBeforeAsking = newest
                        question = ""
                    }
                    .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("Only you see the answer. It comes only from what you've seen, and asking doesn't change the story. To change the story itself, ask the host.")
                }
                if waiting { Section { ProgressView("The DM is thinking...") } }
                ForEach(asked.reversed()) { beat in
                    Section {
                        if let q = beat.question { Text(q).font(.callout.bold()).lineLimit(4) }
                        Text(GameSession.linked(beat.text, links: WorldWire.nameLinks(guest.world)))
                    }
                }
            }
            .navigationTitle("Ask the DM")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { if question.isEmpty { question = request.question } }
            // A world name in an answer opens its card.
            .environment(\.openURL, OpenURLAction { url in
                guard let id = GameSession.loreID(url) else { return .systemAction }
                loreShown = PlayView.LoreLink(id: id)
                return .handled
            })
        }
        .window(item: $loreShown) { GuestLoreView(guest: guest, open: $0.id) }
    }
}

/// The story's lore on a joined phone: the world as this player's character knows it, from the host, with look-ups.
struct GuestLoreView: View {
    @ObservedObject var guest: TableGuest
    var open: String? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var sent: String?

    var body: some View {
        let lore = guest.world.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        NavigationStack {
            Group {
                if let open {
                    GuestLoreCard(guest: guest, id: open)
                } else {
                    List {
                        Section {
                            HStack {
                                TextField("Look up a name or term", text: $search).autocorrectionDisabled()
                                Button("Look up") {
                                    let t = search.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !t.isEmpty else { return }
                                    guest.send(.ask(question: "", term: t))
                                    sent = t
                                }
                                .disabled(search.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            if let sent {
                                let answer = (guest.state?.you?.inbox ?? []).last { $0.question == "Look up: \(sent)" }
                                if let answer { Text(answer.text).font(.callout) } else { ProgressView("Asking the DM...") }
                            }
                        }
                        if lore.isEmpty { Text("No lore yet. The DM adds names and places here as you meet them.").foregroundStyle(.secondary) }
                        ForEach(lore.filter { c in search.isEmpty || ([c.name] + (c.aliases ?? [])).contains { $0.localizedCaseInsensitiveContains(search) } }) { c in
                            NavigationLink { GuestLoreCard(guest: guest, id: c.id) } label: {
                                WorldRow(name: c.name, text: c.text, claim: c.isClaim)
                            }
                        }
                    }
                }
            }
            .navigationTitle(open == nil ? "Lore" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents(open == nil ? [.large] : [.medium, .large])
    }
}

private struct GuestLoreCard: View {
    @ObservedObject var guest: TableGuest
    let id: String

    var body: some View {
        if let c = guest.world.first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let url = pictureURL(c) { StoredImage(url: url, fit: true, viewable: true).frame(height: 260) }
                    if c.isClaim { ClaimMark() }
                    Text(c.text)
                    if let aliases = c.aliases, !aliases.isEmpty {
                        Text("Also called " + aliases.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .id(guest.pictureTick)
            }
            .navigationTitle(c.name)
        } else {
            Text("This entry isn't here any more.").foregroundStyle(.secondary)
        }
    }

    /// Its own picture, or its character's or place's reference picture, once it has arrived from the host.
    private func pictureURL(_ c: WorldCard) -> URL? {
        guard let state = guest.state, let story = state.storyID else { return nil }
        let match = state.pictures.first { $0.key == TablePictures.worldKey(c.id) } ?? state.pictures.first { $0.key == c.id }
        guard let p = match, TablePictures.has(p.id, story: story) else { return nil }
        return TablePictures.url(p.id, story: story)
    }
}

// MARK: Voices on a joined phone

/// The story's voices on a joined phone: the host's, locked, or this player's own picks when the host allows it.
struct GuestVoicesView: View {
    @ObservedObject var guest: TableGuest
    @Environment(\.dismiss) private var dismiss
    @AppStorage("table.readAloud") private var readAloud = true
    @State private var mine = VoiceOverrides()
    @AppStorage("highlightReading") private var highlightReading = true

    var body: some View {
        let set = guest.state?.voices
        let locked = set?.locked ?? true
        let keys = (set?.characters.keys).map { Array($0) } ?? []
        let sorted = keys.sorted { (set?.names[$0] ?? $0) < (set?.names[$1] ?? $1) }
        NavigationStack {
            Form {
                Section {
                    Toggle("Read the story aloud", isOn: $readAloud)
                    Toggle("Highlight words as they're read", isOn: $highlightReading)
                        .onChange(of: readAloud) { _, on in if !on { guest.narrator.stop() } }
                } footer: {
                    Text(locked
                         ? "The host has locked voices for this story, so you hear them the way the host set them up."
                         : "The host lets you choose your own voices. Any you don't change follow the host's.")
                }
                if set == nil {
                    Text("The host's phone hasn't sent its voices yet.").foregroundStyle(.secondary)
                } else {
                    Section("Narrator") { row(nil, name: "Narrator", locked: locked) }
                    if !sorted.isEmpty {
                        Section("Characters") {
                            ForEach(sorted, id: \.self) { key in row(key, name: set?.names[key] ?? key, locked: locked) }
                        }
                    }
                    if !locked && !mine.isEmpty {
                        Section {
                            Button("Reset to the host's voices", systemImage: "arrow.uturn.backward") {
                                mine = VoiceOverrides()
                                save()
                            }
                        }
                    }
                }
                let progress = guest.voiceProgress
                if progress.have < progress.total {
                    Section {
                        if progress.have + progress.failed < progress.total {
                            ProgressView(value: Double(progress.have), total: Double(progress.total)) {
                                Text("Getting the host's voices: \(progress.have) of \(progress.total)")
                            }
                        }
                        if progress.failed > 0 {
                            Text("\(progress.failed) of the host's voices couldn't be sent, so those parts are skipped.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("Lines in a voice that hasn't arrived yet are skipped.")
                    }
                }
            }
            .navigationTitle("Voices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { if let story = guest.state?.storyID { mine = TableVoices.overrides(story) } }
        }
    }

    @ViewBuilder private func row(_ key: String?, name: String, locked: Bool) -> some View {
        let profile = guest.voice(for: key)
        if locked {
            VStack(alignment: .leading) {
                Text(name)
                Text(profile.summary).font(.caption).foregroundStyle(.secondary)
            }
        } else {
            NavigationLink {
                Form {
                    Section { VoiceEditor(profile: binding(key)) }
                    Section {
                        Button("Hear it", systemImage: "play.circle") {
                            guest.prepareNarrator()
                            guest.narrator.preview("The hull groans as the ship turns into the wind.", profile: guest.voice(for: key))
                        }
                        if key == nil ? mine.narrator != nil : mine.characters[key ?? ""] != nil {
                            Button("Use the host's voice", systemImage: "arrow.uturn.backward") {
                                if let key { mine.characters[key] = nil } else { mine.narrator = nil }
                                save()
                            }
                        }
                    }
                }
                .navigationTitle(name)
            } label: {
                VStack(alignment: .leading) {
                    Text(name)
                    Text(profile.summary + ((key == nil ? mine.narrator : mine.characters[key ?? ""]) != nil ? " · yours" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func binding(_ key: String?) -> Binding<VoiceProfile> {
        Binding(get: { guest.voice(for: key) }, set: { p in
            if let key { mine.characters[key] = p } else { mine.narrator = p }
            save()
        })
    }

    private func save() {
        guard let story = guest.state?.storyID else { return }
        TableVoices.saveOverrides(mine, story: story)
        guest.objectWillChange.send()
    }
}

/// The Story guide on a joined phone, with the same tabs as the host's: the story notes (nothing from the
/// DM Vault), the world as their character knows it, and the pronunciation guide (the host keeps it, so it's read-only here).
struct GuestStoryGuide: View {
    @ObservedObject var guest: TableGuest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TabView {
            NavigationStack {
                ScrollView {
                    Text(guest.notes.isEmpty ? "The host's phone hasn't sent the story notes yet." : guest.notes)
                        .font(.callout)
                        .foregroundStyle(guest.notes.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Story notes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
            }
            .tabItem { Label("Notes", systemImage: "book") }
            GuestLoreView(guest: guest)
                .tabItem { Label("Lore", systemImage: "character.book.closed") }
            NavigationStack {
                let list = (guest.state?.pronunciations ?? [])
                    .sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
                List {
                    if list.isEmpty {
                        Text("Nothing here yet. The DM adds invented names as they come up.").foregroundStyle(.secondary)
                    }
                    ForEach(list) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.term).font(.headline)
                            Text(p.sounds + (p.ipa.map { " · /\($0)/" } ?? "")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Section {} footer: {
                        Text("The host keeps this guide, and every phone at the table says names this way.")
                    }
                }
                .navigationTitle("Pronunciations")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
            }
            .tabItem { Label("Pronunciations", systemImage: "textformat.abc") }
        }
    }
}
