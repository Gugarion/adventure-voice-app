import SwiftUI

/// What a universe's menu does, in All stories and on its own page. HomeView fills these in; the layout gallery leaves
/// them empty.
struct UniverseActions {
    var newStory: (UniverseMeta) -> Void = { _ in }
    var rename: (UniverseMeta) -> Void = { _ in }
    var notes: (UniverseMeta) -> Void = { _ in }
    var share: (StoryMeta) -> Void = { _ in }            // from the universe's latest story
    var startingPoint: (UniverseMeta) -> Void = { _ in }
    var delete: (UniverseMeta) -> Void = { _ in }
}

/// The menu's items. `open` leads to the universe's page, from a list that isn't it.
struct UniverseMenuItems: View {
    let universe: UniverseMeta
    let latest: StoryMeta?
    let actions: UniverseActions
    var open: (() -> Void)? = nil

    var body: some View {
        if let open { Button("Open universe", systemImage: "globe", action: open) }
        Button("Rename", systemImage: "pencil") { actions.rename(universe) }
        Button("Universe notes (no spoilers)", systemImage: "book") { actions.notes(universe) }
        // A universe file is made from its most recent story, which holds the looks and pictures.
        if let latest {
            Button("Share universe...", systemImage: "square.and.arrow.up") { actions.share(latest) }
        }
        Button("Delete universe", systemImage: "trash", role: .destructive) { actions.delete(universe) }
    }
}

/// The words of a story's row, in All stories and on its universe's page.
struct StoryRowWords: View {
    let card: HomeShelf.Story

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(card.story.title).font(.headline)
            if card.universeNews { UniverseNewsLabel() }
            Text(card.status).font(.caption).foregroundStyle(.secondary)
            Text(card.story.updated, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
    }
}

/// The way to finished universes, then every universe on this phone. Making one stays at the bottom.
struct UniverseListView: View {
    let universes: [HomeShelf.Universe]
    /// What the row to Browse universes says under its name.
    var browseLine = LibraryPages.browseLine(online: true, updates: 0)
    var open: (UniverseMeta) -> Void = { _ in }
    var browse: () -> Void = {}
    var make: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Button(action: browse) { browseRow }.buttonStyle(.plain)
                if universes.isEmpty {
                    Text("No universes yet. Make one, or browse the finished ones.")
                        .font(.subheadline).foregroundStyle(.theme(.quietText))
                }
                ForEach(universes) { u in
                    Button { open(u.universe) } label: { card(u) }.buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.theme(.background))
        .safeAreaInset(edge: .bottom) {
            ButtonRow { Button("Make a universe", systemImage: "plus", action: make).pill() }.modifier(BottomBar())
        }
        .navigationTitle("Universes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func card(_ u: HomeShelf.Universe) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Decoration, as on Home's cards: the words below say it all.
            CoverPicture(url: u.cover).frame(height: 170).accessibilityHidden(true).padding(.bottom, 4)
            Text(u.universe.name).font(.headline).foregroundStyle(.theme(.text))
            if let line = u.listing?.line { Text(line).font(.subheadline).foregroundStyle(.theme(.text)).lineLimit(3) }
            Text(UniversePages.facts(from: u.listing?.from, fanWorld: u.listing?.fanWorld ?? false, stories: u.stories))
                .font(.caption).foregroundStyle(.theme(.quietText))
            if u.news { UniverseNewsLabel() }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var browseRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Browse universes").font(.headline).foregroundStyle(.theme(.text))
                Text(browseLine).font(.subheadline).foregroundStyle(.theme(.quietText))
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(.theme(.quietText)).accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .modifier(OnCard())
    }
}

/// A universe's page with its world, read again (`reads`) after every change.
struct UniverseScreen: View {
    let card: HomeShelf.Universe
    let stories: [HomeShelf.Story]
    let reads: Int
    var gone = false
    var newer: LibraryPages.Item? = nil         // a waiting update
    var note: String? = nil                     // it was taken out of the library
    var story: (StoryMeta) -> [RowAction] = { _ in [] }
    var actions = UniverseActions()
    var seeNewer: () -> Void = {}
    @State private var page: UniverseShelf?

    var body: some View {
        UniversePageView(card: card, stories: stories, page: page, gone: gone, newer: newer, note: note, story: story, actions: actions,
                         seeNewer: seeNewer)
            .task(id: reads) {
                let u = card.universe, mine = stories.map(\.story)
                let read = await Task.detached(priority: .userInitiated) { UniverseShelf.read(u, stories: mine, store: .shared) }.value
                if !Task.isCancelled { page = read }
            }
    }
}

/// A universe: its cover, where it came from, who lives there, where a story can go, and its stories. Starting a story
/// there stays at the bottom. It only shows what the players may know.
struct UniversePageView: View {
    let card: HomeShelf.Universe
    let stories: [HomeShelf.Story]
    /// Nil until it has been read.
    let page: UniverseShelf?
    /// Deleted while this was open, perhaps on another phone: it can still be read, but nothing starts from it.
    var gone = false
    var newer: LibraryPages.Item? = nil
    var note: String? = nil
    var story: (StoryMeta) -> [RowAction] = { _ in [] }
    var actions = UniverseActions()
    var seeNewer: () -> Void = {}
    @State private var showsAll: Set<String> = []
    @Environment(\.dynamicTypeSize) private var typeSize

    private var universe: UniverseMeta { card.universe }
    private var sideways: Bool { typeSize < .xxxLarge }

    var body: some View {
        GeometryReader { frame in
            let bar = frame.safeAreaInsets.top
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        LargeCover(url: card.cover, width: frame.size.width,
                                   height: min(frame.size.width * 0.75, (frame.size.height + bar) * 0.38),
                                   bar: bar, description: "A picture of \(universe.name)")
                        heading.padding(.horizontal)
                    }
                    if gone { words("This universe was deleted.") }
                    if let note { words(note) }
                    if let newer, let number = newer.update { update(newer, number).padding(.horizontal) }
                    if let page {
                        if page.isBare {
                            words("Nothing here yet. Start a story, and its world fills this page.")
                        } else {
                            if let about = page.about { Text(about).foregroundStyle(.theme(.text)).padding(.horizontal) }
                            world(page)
                        }
                        if !stories.isEmpty || !page.isBare { storyList }
                        if !gone, let new = page.newStories { newStories(new) }
                        if page.hasLooks || (page.pack != nil && !gone) { pictures(page) }
                    }
                }
                .frame(width: frame.size.width, alignment: .leading)
                .padding(.top, -bar)
                .padding(.bottom, 24)
            }
        }
        .background(.theme(.background))
        .safeAreaInset(edge: .bottom) { if !gone { startBar } }
        .navigationTitle("Universe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !gone {
                    Menu {
                        UniverseMenuItems(universe: universe, latest: stories.first?.story, actions: actions)
                    } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("Actions for \(universe.name)") }
                }
            }
        }
    }

    // MARK: Top

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(universe.name).font(.title.bold()).foregroundStyle(.theme(.text)).accessibilityAddTraits(.isHeader)
            if let page {
                Text(UniversePages.facts(from: page.from, fanWorld: page.fanWorld, stories: stories.count))
                    .font(.subheadline).foregroundStyle(.theme(.quietText))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func update(_ i: LibraryPages.Item, _ number: Int) -> some View {
        let news = [i.whatsNew.flatMap { $0.isEmpty ? nil : "New: " + $0 }, i.bytes.map(LibraryPages.size)].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 8) {
            Label("Update \(number) is available", systemImage: "arrow.down.circle").labelStyle(.snug)
                .font(.headline).foregroundStyle(.theme(.text))
            if !news.isEmpty { Text(news.joined(separator: " \u{00B7} ")).font(.subheadline).foregroundStyle(.theme(.text)) }
            Button(i.source == .app ? "See this update" : "Download update \(number)", action: seeNewer)
                .pill(wraps: true)       // cut off at the largest text sizes otherwise
            Text("Your stories stay as they are. Each story's menu has \u{201C}Update from universe\u{201D}.")
                .font(.subheadline).foregroundStyle(.theme(.quietText))
        }
        .multilineTextAlignment(.leading)
        .modifier(OnCard())
    }

    private func title(_ words: String) -> some View {
        Text(words).font(.title3.bold()).foregroundStyle(.theme(.text)).padding(.horizontal).accessibilityAddTraits(.isHeader)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.theme(.quietText)).padding(.horizontal)
    }

    // MARK: The world

    @ViewBuilder private func world(_ page: UniverseShelf) -> some View {
        ForEach(page.sections) { s in
            VStack(alignment: .leading, spacing: 12) {
                title(s.title)
                cards(of: s)
            }
        }
        if !page.sections.isEmpty, let story = page.takenFrom {
            words(page.fromLatest ? "Taken from \(story), your latest story here." : "Taken from \(story).")
        }
        if let hidden = UniversePages.hiddenLine(page.hidden) { words(hidden) }
    }

    @ViewBuilder private func cards(of s: UniverseShelf.Section) -> some View {
        let limit = UniversePages.limit(sideways: sideways)
        let all = showsAll.contains(s.id)
        let shown = all ? s.cards : Array(s.cards.prefix(limit))
        if !s.hasPictures {
            column(spacing: 10, long: all) { ForEach(shown) { CardWords(title: $0.name, line: $0.line) } }
        } else if !sideways {
            column(spacing: 20, long: all) { ForEach(shown) { face($0) } }
        } else if all {
            // Thousands of cards in one sideways row can't be looked through, so they go down the page.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], alignment: .leading, spacing: 20) {
                ForEach(shown) { face($0) }
            }
            .padding(.horizontal)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) { ForEach(shown) { face($0).frame(width: HomePage.cardWidth) } }.padding(.horizontal)
            }
            .accessibilityIdentifier("sidewaysRow")        // the layout check knows its cards go on past the edge
        }
        if s.cards.count > limit {
            Button(all ? "Show fewer" : "Show all \(s.cards.count)") {
                if all { showsAll.remove(s.id) } else { showsAll.insert(s.id) }
            }
            .pill()
            .accessibilityLabel(all ? "Show fewer: \(s.title)" : "Show all \(s.cards.count): \(s.title)")
            .padding(.horizontal)
        }
    }

    /// Cards down the page. Only a long list is made as it scrolls: that guesses its height, which leaves a gap below a
    /// short one.
    @ViewBuilder private func column(spacing: CGFloat, long: Bool, @ViewBuilder cards: () -> some View) -> some View {
        if long {
            LazyVStack(alignment: .leading, spacing: spacing, content: cards).padding(.horizontal)
        } else {
            VStack(alignment: .leading, spacing: spacing, content: cards).padding(.horizontal)
        }
    }

    private func face(_ c: UniverseShelf.Card) -> some View {
        CardFace(cover: c.picture, title: c.name, line: c.line).accessibilityElement(children: .combine)
            .accessibilityIdentifier("pictureCard")           // the layout check knows its words are reported as big as the card
    }

    // MARK: Stories and pictures

    private var storyList: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Stories here")
            if stories.isEmpty { words("No stories yet.") }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(stories) { s in
                    let menu = story(s.story)
                    HStack(spacing: 0) {
                        NavigationLink(value: s.story) {
                            StoryRowWords(card: s).foregroundStyle(.theme(.text))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        RowActionsButton(name: s.story.title, actions: menu)
                    }
                    .modifier(OnCard())
                    .rowActions(s.story.title, menu, button: false)
                }
            }
            .padding(.horizontal)
        }
    }

    private func newStories(_ new: UniverseShelf.NewStories) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title("New stories")
            if let start = new.start {
                words(StartingPointRules.from(title: new.title, day: start.made.formatted(.dateTime.day().month(.wide))))
                if let leftOut = StartingPointRules.leftOut(start) { words(leftOut) }
            } else {
                words(StartingPointRules.none)
            }
            if new.canSave {
                Button(new.start == nil ? "Starting point" : "Save a new one", systemImage: "flag") { actions.startingPoint(universe) }
                    .pill()
                    .padding(.horizontal)
            }
        }
    }

    private func pictures(_ page: UniverseShelf) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Pictures")
            if let pack = page.pack, !gone {
                NavigationLink(value: UniversePictures(universe: universe)) {
                    HStack(spacing: 12) {
                        Text(PictureMarks.line(pack.items)).font(.headline).foregroundStyle(.theme(.text))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(.theme(.quietText)).accessibilityHidden(true)
                    }
                    .multilineTextAlignment(.leading)
                    .modifier(OnCard())
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
            }
            if page.hasLooks {
                words("Characters, peoples, creatures, emblems and the art style stay the same from picture to picture. "
                      + "A place looks the same when it's seen from one of its kept views; from a new angle it keeps its style and "
                      + "main buildings, but the exact layout is approximate.")
            }
        }
    }

    // MARK: Always there

    private var startBar: some View {
        Button("Start a story here", systemImage: "sparkles") { actions.newStory(universe) }
            .pill(prominent: true)
            .modifier(BottomBar())
    }
}

/// Words and buttons on a card of their own, across the page.
struct OnCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.theme(.card), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
    }
}
