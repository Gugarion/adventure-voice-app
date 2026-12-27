import SwiftUI

// The Codex: everything the story has saved that this phone may see, in one place (Core/Codex.swift builds the
// lists). Story so far, the world's names on shelves, on the host's phone the entries hidden from them, then the
// pictures, the looks (host) and the pronunciations.

/// A page of the Codex, opened from its contents.
enum CodexPage: Hashable {
    case storySoFar
    case shelf(Codex.Shelf)
    case hidden
    case card(String)       // a name's page: a world entry's id, or "guide:<key>" for a look
    case player(UUID)       // a player's page, from the Players list
    case chapter(Int)
    case picture(chapter: Int, turn: Int)       // a picture with the words it was painted for
}

/// Where the Codex opens: its contents, straight at Story so far (from a notice about a correction), or at a chapter
/// or one of its pictures (from a notice about a scene).
enum CodexStart: Hashable, Identifiable {
    case contents, storySoFar
    case chapter(Int, picture: Int?)
    var id: Self { self }

    var path: [CodexPage] {
        switch self {
        case .contents: return []
        case .storySoFar: return [.storySoFar]
        case .chapter(let n, let turn):
            guard let turn else { return [.chapter(n)] }
            return [.chapter(n), .picture(chapter: n, turn: turn)]
        }
    }
}

extension Codex.Shelf {
    var symbol: String {
        switch self {
        case .people: return "person"
        case .places: return "map"
        case .groups: return "flag"
        case .peoplesAndCreatures: return "pawprint"
        case .things: return "shippingbox"
        case .events: return "calendar"
        case .otherNames: return "tag"
        }
    }
}

/// The Codex's contents, from plain data, so the layout gallery can show it without a story. With words in
/// Find a name it lists the names that match instead, and offers to ask the DM when nothing does.
struct CodexList: View {
    let contents: Codex.Contents
    @Binding var search: String
    /// "Ask the DM about it", with the words typed.
    let lookUp: (String) -> Void
    /// The DM's answer (or that it's coming), once asked.
    var answer: AnyView? = nil
    var reveal: (Codex.Hidden) -> Void = { _ in }
    /// The story's chapters, and where a cover is kept.
    var chapters: [ChapterPages.Row] = []
    var picture: (String) -> URL? = { _ in nil }
    /// Pictures, looks and pronunciations: different on the host's phone and a joined one.
    var more: AnyView = AnyView(EmptyView())

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            Section {
                TextField("Find a name", text: $search)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if let answer { answer }
            } footer: {
                if query.isEmpty { Text("Names in the story with a dotted underline open their entry too.") }
            }
            if query.isEmpty { contentsSections } else { found }
        }
    }

    @ViewBuilder private var contentsSections: some View {
        Section {
            NavigationLink(value: CodexPage.storySoFar) {
                Label("Story so far", systemImage: "text.book.closed").oneLine()
            }
        }
        if !chapters.isEmpty {
            Section("Chapters") {
                ForEach(chapters) { c in
                    NavigationLink(value: CodexPage.chapter(c.number)) { ChapterRow(row: c, cover: c.cover.flatMap(picture)) }
                }
            }
        }
        Section("Names") {
            if contents.shelves.isEmpty {
                Text("No names yet. The DM adds people and places here as you meet them.").foregroundStyle(.secondary)
            }
            ForEach(contents.shelves) { s in
                NavigationLink(value: CodexPage.shelf(s.shelf)) {
                    CountedLabel(title: s.shelf.title, systemImage: s.shelf.symbol, count: s.items.count)
                }
            }
            if !contents.hidden.isEmpty {
                NavigationLink(value: CodexPage.hidden) {
                    CountedLabel(title: "Hidden from you", systemImage: "eye.slash", count: contents.hidden.count)
                }
            }
        }
        more
    }

    @ViewBuilder private var found: some View {
        let matches = Codex.find(query, in: contents)
        if matches.isEmpty {
            Section {
                Text("Nothing here is called that yet.").foregroundStyle(.secondary)
                Button { lookUp(query) } label: {
                    Label("Ask the DM about it", systemImage: "questionmark.bubble").oneLine()
                }
            } footer: {
                Text("The DM explains it from what you've seen, and adds it here.")
            }
        }
        ForEach(matches.shelves) { s in
            Section(s.shelf.title) { CodexItems(items: s.items) }
        }
        if !matches.hidden.isEmpty {
            Section("Hidden from you") { CodexHiddenRows(rows: matches.hidden, reveal: reveal) }
        }
    }
}

/// The names on one shelf: each opens its page.
struct CodexItems: View {
    let items: [Codex.Item]

    var body: some View {
        ForEach(items) { i in
            NavigationLink(value: CodexPage.card(i.id)) {
                WorldRow(name: i.name, text: i.about, claim: i.claim, unlocked: i.unlocked, status: i.status)
            }
        }
    }
}

/// Entries hidden from the host, listed only as there; each offers to reveal it on this phone.
struct CodexHiddenRows: View {
    let rows: [Codex.Hidden]
    let reveal: (Codex.Hidden) -> Void

    var body: some View {
        ForEach(rows) { h in
            Button { reveal(h) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.name).foregroundStyle(.primary)
                    Label("Reveal to me (spoiler)", systemImage: "eye").labelStyle(.snug).font(.caption).oneLine()
                }
            }
        }
    }
}

/// A shelf or the hidden entries as a page of their own.
struct CodexShelfPage: View {
    let title: String
    var items: [Codex.Item] = []
    var hidden: [Codex.Hidden] = []
    var reveal: (Codex.Hidden) -> Void = { _ in }

    var body: some View {
        List {
            if items.isEmpty && hidden.isEmpty { Text("Nothing here now.").foregroundStyle(.secondary) }
            CodexItems(items: items)
            if !hidden.isEmpty {
                Section {
                    CodexHiddenRows(rows: hidden, reveal: reveal)
                } footer: {
                    Text("Things your character hasn't learned. Revealing one shows you everything the DM knows about it, on this phone only.")
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: The host's phone

/// The stack a window on the host's phone opens the story's pages in. A name's page leads to the names it's tied to
/// and the pictures it's seen in, so every window that shows one can open them all. `lists`: the Codex's own lists.
struct CodexStack<Root: View, Lists: View>: View {
    @ObservedObject var session: GameSession
    @Binding var path: [CodexPage]
    @ViewBuilder let root: () -> Root
    @ViewBuilder let lists: (CodexPage) -> Lists
    @State private var readings = ChapterReadings()

    var body: some View {
        NavigationStack(path: $path) {
            root()
                .navigationDestination(for: CodexPage.self) { page in
                    switch page {
                    case .card(let id): NamePageView(session: session, target: .name(id)) { path.append($0) }
                    case .player(let id): NamePageView(session: session, target: .player(id)) { path.append($0) }
                    case .chapter(let n): chapter(n)
                    case .picture(let n, let turn): picture(chapter: n, turn: turn)
                    case .storySoFar, .shelf, .hidden: lists(page)
                    }
                }
        }
    }

    private func chapter(_ n: Int) -> some View {
        ChapterReader(session: session, chapter: n, readings: $readings) { page, complete, names in
            ChapterPageView(page: page, complete: complete, picture: { session.imageURL(file: $0) }, links: names.links) {
                path.append(.picture(chapter: n, turn: $0.turn))
            }
        }
        .environment(\.openURL, openName)
    }

    private func picture(chapter n: Int, turn: Int) -> some View {
        ChapterReader(session: session, chapter: n, readings: $readings) { page, _, names in
            ChapterPictureView(page: page, start: .init(chapter: n, turn: turn), names: names.speakers, sheets: names.sheets,
                               links: names.links, picture: { session.imageURL(file: $0) })
        }
        .environment(\.openURL, openName)
    }

    /// A name in a chapter's words opens its page.
    private var openName: OpenURLAction {
        OpenURLAction { url in
            guard let id = GameSession.loreID(url) else { return .systemAction }
            path.append(.card(id))
            return .handled
        }
    }
}

extension CodexStack where Lists == EmptyView {
    init(session: GameSession, path: Binding<[CodexPage]>, @ViewBuilder root: @escaping () -> Root) {
        self.init(session: session, path: path, root: root, lists: { _ in EmptyView() })
    }
}

/// The Codex on the host's phone (or in a story with one player).
struct CodexView: View {
    @ObservedObject var session: GameSession
    var start: CodexStart = .contents
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windows) private var windows
    @State private var path: [CodexPage] = []
    @State private var search = ""
    @State private var asked: String?
    @State private var answer: String?

    var body: some View {
        let contents = session.codex
        CodexStack(session: session, path: $path) {
            CodexList(contents: contents, search: $search, lookUp: lookUp, answer: answerRow, reveal: ask,
                      chapters: session.chapterRows, picture: { session.imageURL(file: $0) }, more: AnyView(more))
                .navigationTitle("Codex")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        } lists: { page in
            switch page {
            case .storySoFar: storySoFar
            case .shelf(let s):
                CodexShelfPage(title: s.title, items: contents.shelves.first { $0.shelf == s }?.items ?? [])
            case .hidden:
                CodexShelfPage(title: "Hidden from you", hidden: contents.hidden, reveal: ask)
            case .card, .player, .chapter, .picture: EmptyView()        // the stack's own
            }
        }
        .onAppear { if path.isEmpty { path = start.path } }
        .onChange(of: path) { old, new in
            if new.count > old.count, new.last == .storySoFar { PhoneStats.used(.storySoFar) }
        }
    }

    private var storySoFar: some View {
        StorySoFarList(page: session.storySoFar, table: session.party.isMultiplayer,
                       waiting: session.party.corrections, remove: { session.removeCorrection($0) },
                       apply: { session.applyNow(); dismiss() }, applyBlocked: session.applyNowBlocked,
                       links: session.worldLinks, openLore: { path.append(.card($0)) }) {
            windows.show {
                StoryCorrectionSheet(table: session.party.isMultiplayer) {
                    session.addCorrection($0, by: session.retoucher?.id ?? session.party.hostID)
                    return true
                }
            }
        }
        .navigationTitle("Story so far")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var more: some View {
        Section("Pictures") {
            if !session.artJobs.isEmpty {
                Button { windows.show { PaintQueueView(session: session) } } label: {
                    Label("Painting now", systemImage: "paintbrush").rowLabel()
                }
                .badge(session.artJobs.count)
            }
            Button { windows.show { CodexSheetsView(session: session) } } label: {
                Label("Characters and places", systemImage: "person.crop.rectangle.stack").rowLabel()
            }
            Button { windows.show { StyleEditor(session: session) } } label: {
                Label("Art style", systemImage: "paintpalette").rowLabel()
            }
            .disabled(session.visualGuide.style.isEmpty)
            Button { windows.show { LookChecksView(session: session) } } label: {
                Label("Check every look", systemImage: "lightbulb").rowLabel()
            }
            .badge(session.hostLooks.filter { session.lookTip($0.key) != nil }.count)
            // Looked up when it's opened: reading every look anew each time this list is drawn would be slow.
            Button {
                let suggested = session.bodySuggestions
                windows.show { BodySuggestionsSheet(people: suggested) { session.useSuggestedBody(for: $0) } }
            } label: {
                Label("Body suggestions", systemImage: "figure.stand").rowLabel()
            }
        }
        Section {
            Button { windows.show { PronunciationsView(session: session) } } label: {
                Label("Pronunciations", systemImage: "character.bubble").rowLabel()
            }
        }
    }

    private var answerRow: AnyView? {
        guard let asked else { return nil }
        return AnyView(Group {
            if let answer { Text(answer).font(.callout) } else { ProgressView("Asking the DM about \(asked)...") }
        })
    }

    private func lookUp(_ term: String) {
        guard !term.isEmpty, asked == nil || answer != nil else { return }
        asked = term
        answer = nil
        Task {
            do { answer = try await session.askDM("", term: term) }
            catch { answer = error.localizedDescription }
        }
    }

    private func ask(_ h: Codex.Hidden) {
        windows.ask(Question(
            title: "Reveal this to you?",
            message: "You'll see everything the DM knows about it, secrets included. This can spoil the story for you. Nobody else sees it.",
            choices: [Question.Choice(title: "Reveal to me", role: .destructive) { session.revealToHost(h.id) }, .cancel()],
            alert: true))
    }
}

/// The reference pictures of the story's characters and places.
struct CodexSheetsView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var path: [CodexPage] = []

    var body: some View {
        let looks = session.hostLooks
        let sheets = Codex.sheets(guide: looks, hidden: [])
        let plates = Codex.plates(guide: looks, hidden: [])
        CodexStack(session: session, path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if sheets.isEmpty && plates.isEmpty { Text("Pictures of characters and places collect here as they're painted.").foregroundStyle(.secondary) }
                    ForEach(sheets) { e in
                        if let file = e.referenceImage {
                            VStack(alignment: .leading, spacing: 4) {
                                StoredImage(url: StoryStore.shared.imageURL(file, story: session.story), fit: true, viewable: true,
                                            description: e.name).frame(height: 200)
                                // The name opens its page; the picture opens full size.
                                NavigationLink(value: CodexPage.card("guide:" + e.key)) {
                                    Label(e.name, systemImage: "chevron.right").labelStyle(.titleAndIcon).font(.headline).oneLine()
                                }
                            }
                        }
                    }
                    // Plates: what a people, a creature, a building style or a land looks like.
                    ForEach(plates, id: \.plate.id) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            StoredImage(url: StoryStore.shared.imageURL(item.plate.file, story: session.story), fit: true, viewable: true,
                                        description: item.look.name).frame(height: 200)
                            NavigationLink(value: CodexPage.card("guide:" + item.look.key)) {
                                Label("\(item.look.name): \(item.plate.label ?? PlateRules.label(item.plate.role))", systemImage: "chevron.right")
                                    .labelStyle(.titleAndIcon).font(.headline).oneLine()
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Characters and places")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

// MARK: A joined phone

/// The Codex on a joined phone, from what the host's phone sends it: the Story so far page (built there, never the
/// story notes) and the world as this player's character knows it. A correction goes to the host's phone, which
/// shows it to the host, passes it to the DM, and shows it back here until it has gone.
struct GuestCodexView: View {
    @ObservedObject var guest: TableGuest
    var start: CodexStart = .contents
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windows) private var windows
    @State private var path: [CodexPage] = []
    @State private var search = ""
    @State private var asked: String?

    var body: some View {
        let contents = Codex.guest(cards: guest.world)
        GuestCodexStack(guest: guest, path: $path) {
            CodexList(contents: contents, search: $search, lookUp: lookUp, answer: answerRow,
                      chapters: guest.chapterRows, picture: guest.coverFile, more: AnyView(more))
                .navigationTitle("Codex")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        } lists: { page in
            switch page {
            case .storySoFar: storySoFar
            case .shelf(let s):
                CodexShelfPage(title: s.title, items: contents.shelves.first { $0.shelf == s }?.items ?? [])
            case .hidden: CodexShelfPage(title: "Hidden from you")
            case .card, .player, .chapter, .picture: EmptyView()        // the stack's own
            }
        }
        .onAppear { if path.isEmpty { path = start.path } }
        .onChange(of: path) { old, new in
            if new.count > old.count, new.last == .storySoFar { PhoneStats.used(.storySoFar) }
        }
    }

    private var storySoFar: some View {
        let waiting = (guest.state?.corrections ?? []).map { StoryCorrection(text: $0) }
        return StorySoFarList(page: guest.storySoFar ?? StorySoFar.Page(), table: true,
                              waiting: waiting, waitingTitle: "You told the DM",
                              emptyText: guest.storySoFar == nil ? "The host's phone hasn't sent the story so far yet." : nil,
                              links: WorldWire.nameLinks(guest.world), openLore: { path.append(.card($0)) }) {
            windows.show {
                StoryCorrectionSheet(table: true) { raw in
                    guard let text = StorySoFar.cleanCorrection(raw), guest.send(.correct(text)) else { return false }
                    guest.notice = "Sent. The host can see it, and the DM gets it with the next move."
                    return true
                }
            }
        }
        .navigationTitle("Story so far")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var more: some View {
        if let story = guest.state?.storyID {
            Section("Pictures") {
                Button { windows.show { GuestPictureList(guest: guest, story: story) } } label: {
                    Label("Characters and places", systemImage: "person.crop.rectangle.stack").rowLabel()
                }
                if !guest.earlierPictures.isEmpty {
                    Button { windows.show { GuestPictureList(guest: guest, story: story, earlier: true) } } label: {
                        Label("Earlier pictures", systemImage: "photo.stack").rowLabel()
                    }
                }
            }
        }
        Section {
            Button { windows.show { GuestPronunciationsView(guest: guest) } } label: {
                Label("Pronunciations", systemImage: "character.bubble").rowLabel()
            }
        }
    }

    private var answerRow: AnyView? {
        guard let asked else { return nil }
        let answer = (guest.state?.you?.inbox ?? []).last { $0.question == "Look up: \(asked)" }
        return AnyView(Group {
            if let answer { Text(answer.text).font(.callout) } else { ProgressView("Asking the DM about \(asked)...") }
        })
    }

    private func lookUp(_ term: String) {
        guard !term.isEmpty else { return }
        guest.send(.ask(question: "", term: term))
        asked = term
    }
}

/// The pictures that came from the host's phone: the characters' and places' sheets, or the scenes from before hosts
/// said which chapter a picture belongs to, by date. The others are on their chapters' pages.
struct GuestPictureList: View {
    @ObservedObject var guest: TableGuest
    let story: UUID
    var earlier = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let shown = earlier ? guest.earlierPictures : TablePictures.saved(story).filter { !$0.isScene }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if shown.isEmpty { Text("Pictures from the host's phone collect here as you play.").foregroundStyle(.secondary) }
                    ForEach(shown) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            StoredImage(url: TablePictures.url(p.id, story: story), fit: true, viewable: true,
                                        description: earlier ? p.caption : p.name).frame(height: earlier ? 240 : 200)
                            if earlier {
                                Text(p.saved, format: .dateTime.day().month(.wide).year()).font(.headline)
                                if let c = p.caption { Text(c).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                            } else if let n = p.name {
                                Text(n).font(.headline)
                            }
                        }
                    }
                }
                .padding()
                .id(guest.pictureTick)
            }
            .navigationTitle(earlier ? "Earlier pictures" : "Characters and places")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// The pronunciation guide on a joined phone: the host keeps it, so it's read-only here.
struct GuestPronunciationsView: View {
    @ObservedObject var guest: TableGuest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let list = (guest.state?.pronunciations ?? [])
            .sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
        NavigationStack {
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
    }
}
