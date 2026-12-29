import SwiftUI

/// What Home's buttons do. HomeView fills these in; the layout gallery leaves them empty.
struct HomeActions {
    var open: (StoryMeta) -> Void = { _ in }
    var story: (StoryMeta) -> [RowAction] = { _ in [] }
    var chapter: (Int) -> Void = { _ in }          // a chapter of the story on top
    var all: () -> Void = {}                       // every story
    var universe: (UniverseMeta) -> Void = { _ in }
    var universes: () -> Void = {}                 // every universe
    var newStory: () -> Void = {}
    var join: () -> Void = {}
    var addKey: () -> Void = {}
    var closeMessage: () -> Void = {}
    var tutorial: () -> Void = {}
    var skipTutorial: () -> Void = {}
    var curated: (String) -> Void = { _ in }
    var install: (String) -> Void = { _ in }
}

/// Things Home says only when there's something to say.
struct HomeNotices: Equatable {
    var needsKey = false
    var offersTutorial = false
    var message: String? = nil
    var isEmpty: Bool { !needsKey && !offersTutorial && message == nil }
}

/// Something that comes with the app and can be started right away.
struct ReadyToPlay: Identifiable, Equatable {
    enum Kind { case universe, story }
    var id: String
    var title: String
    var blurb = ""
    var kind: Kind
}

/// Home: the story played last, large, with its finished chapters; the other stories; the universes; and what's ready
/// to play. New story and Join friends stay at the bottom. Rows of cards go sideways, or down the page at very large
/// text sizes.
struct HomePage: View {
    let shelf: HomeShelf
    var notices = HomeNotices()
    var ready: [ReadyToPlay] = []
    var actions = HomeActions()
    @Environment(\.dynamicTypeSize) private var typeSize

    static let cardWidth: CGFloat = 200, pictureHeight: CGFloat = 120
    private var sideways: Bool { typeSize < .xxxLarge }

    var body: some View {
        GeometryReader { page in
            // The large picture reaches up behind the bar, unless a notice comes first.
            let bar = notices.isEmpty ? page.safeAreaInsets.top : 0
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if !notices.isEmpty { noticeList.padding(.horizontal).padding(.top, 12) }
                    if let hero = shelf.hero {
                        HomeHero(card: hero, now: shelf.now, width: page.size.width,
                                 height: min(page.size.width * 0.95, (page.size.height + page.safeAreaInsets.top) * 0.46),
                                 bar: bar, actions: actions)
                    } else {
                        nothingYet.padding(.top, bar)
                    }
                    if !shelf.chapters.isEmpty { chapters }
                    if !shelf.others.isEmpty { otherStories }
                    if !shelf.universes.isEmpty { universes }
                    if !ready.isEmpty { readyToPlay }
                }
                .frame(width: page.size.width, alignment: .leading)
                .padding(.top, -bar)
                .padding(.bottom, 24)
            }
        }
        .background(.theme(.background))
        .safeAreaInset(edge: .bottom) { startBar }
    }

    // MARK: Notices

    private var noticeList: some View {
        VStack(alignment: .leading, spacing: 16) {
            if notices.needsKey {
                VStack(alignment: .leading, spacing: 8) {
                    Text("To run your own stories the app needs your API key once. Joining a friend's game doesn't.")
                        .font(.subheadline).foregroundStyle(.theme(.text))
                    Button("Add your Anthropic API key", action: actions.addKey).pill(prominent: true)
                }
            }
            if notices.offersTutorial {
                VStack(alignment: .leading, spacing: 8) {
                    Text("New here?").font(.headline).foregroundStyle(.theme(.text))
                    Text("A short made-up story shows the basics. No API key, no cost. It's always in Settings > Guided tours.")
                        .font(.subheadline).foregroundStyle(.theme(.quietText))
                    ButtonRow {
                        Button("Play the tutorial", action: actions.tutorial).pill()
                        Button("Not now", action: actions.skipTutorial).pill()
                    }
                }
            }
            if let message = notices.message {
                VStack(alignment: .leading, spacing: 8) {
                    Text(message).font(.footnote).foregroundStyle(.theme(.quietText))
                    Button("OK", action: actions.closeMessage).pill()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var nothingYet: some View {
        VStack(spacing: 12) {
            ThemeEmblem(size: 44)
            Text("No stories yet").font(.title2.bold()).foregroundStyle(.theme(.text))
            Text("Start one of your own, or join a friend's game.")
                .font(.subheadline).foregroundStyle(.theme(.quietText)).multilineTextAlignment(.center)
        }
        .padding(.horizontal)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }

    // MARK: Rows of cards

    private func title(_ words: String) -> some View {
        Text(words).font(.title3.bold()).foregroundStyle(.theme(.text)).padding(.horizontal)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func cards<Cards: View>(@ViewBuilder _ content: () -> Cards) -> some View {
        if sideways {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) { content() }.padding(.horizontal)
            }
            .accessibilityIdentifier("sidewaysRow")        // the layout check knows its cards go on past the edge
        } else {
            VStack(alignment: .leading, spacing: 20) { content() }.padding(.horizontal)
        }
    }

    private var chapters: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("The story so far")
            cards {
                ForEach(shelf.chapters) { c in
                    HomeCard(cover: c.cover, title: "Chapter \(c.number)",
                             line: c.finished ? nil : "Its cover comes when you finish it",
                             width: sideways ? Self.cardWidth : nil) { actions.chapter(c.number) }
                }
            }
        }
    }

    private var otherStories: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Your other stories")
            cards {
                ForEach(shelf.others) { s in
                    let menu = actions.story(s.story)
                    HomeCard(cover: s.cover, title: s.story.title, line: s.status, news: s.universeNews,
                             width: sideways ? Self.cardWidth : nil, menu: menu) { actions.open(s.story) }
                        .rowActions(s.story.title, menu, button: false)
                }
            }
            Button("All stories", action: actions.all).pill().padding(.horizontal)
        }
    }

    private var universes: some View {
        VStack(alignment: .leading, spacing: 12) {
            ButtonRow {
                Text("Your universes").font(.title3.bold()).foregroundStyle(.theme(.text))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button("See all", action: actions.universes).pill().accessibilityLabel("See all universes")
            }
            .padding(.horizontal)
            cards {
                ForEach(shelf.universes) { u in
                    let count = LibraryRules.count(stories: u.stories)
                    HomeCard(cover: u.cover, title: u.universe.name, line: u.shared ? "\(count), shared with you" : count,
                             width: sideways ? Self.cardWidth : nil) { actions.universe(u.universe) }
                }
            }
        }
    }

    private var readyToPlay: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Ready to play")
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ready) { r in
                    OfferCard(title: r.title, blurb: r.blurb, does: r.kind == .universe ? "See this universe" : "Add this story") {
                        r.kind == .universe ? actions.curated(r.id) : actions.install(r.id)
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    // MARK: Always there

    private var startBar: some View {
        ButtonRow {
            Button("New story", systemImage: "sparkles", action: actions.newStory).pill()
            Button("Join friends", systemImage: "person.3", action: actions.join).pill()
        }
        .modifier(BottomBar())
    }
}

/// Something that comes with the app, all of it one button. `does` says what a tap does.
struct OfferCard: View {
    let title: String
    let blurb: String
    let does: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(.theme(.text))
                if !blurb.isEmpty { Text(blurb).font(.subheadline).foregroundStyle(.theme(.quietText)).lineLimit(3) }
                Text(does).font(.subheadline.bold()).foregroundStyle(.theme(.accent))
            }
            .multilineTextAlignment(.leading)
            .modifier(OnCard())
        }
        .buttonStyle(.plain)
    }
}

/// The buttons that stay at the bottom of Home, the universe list and a universe's page.
struct BottomBar: ViewModifier {
    func body(content: Content) -> some View {
        content
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("homeBar")
    }
}

/// A picture across the top of a page, up behind the bar and fading into the page.
struct LargeCover: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat
    let bar: CGFloat
    let description: String
    @Environment(\.theme) private var theme

    var body: some View {
        let edge = SceneStageRules.edge(theme.type)
        CoverPicture(url: url, corner: 0, description: description)
            .frame(width: width, height: height)
            .overlay { StageShade(bars: bar, edge: edge, height: height, soft: 24) }
            .modifier(StageEdge(edge: edge, bars: bar, soft: 24))
    }
}

/// The story played last: its latest picture fading into the page, then where it stands and Continue. No words on the
/// picture.
private struct HomeHero: View {
    let card: HomeShelf.Story
    let now: String?
    let width: CGFloat
    let height: CGFloat
    let bar: CGFloat
    let actions: HomeActions

    var body: some View {
        let menu = actions.story(card.story)
        VStack(alignment: .leading, spacing: 10) {
            LargeCover(url: card.cover, width: width, height: height, bar: bar, description: "The latest picture of \(card.story.title)")
                .contentShape(Rectangle())
                .onTapGesture { actions.open(card.story) }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Text(card.story.title).font(.title.bold()).foregroundStyle(.theme(.text))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    RowActionsButton(name: card.story.title, actions: menu)
                }
                Text(card.status).font(.subheadline).foregroundStyle(.theme(.quietText))
                if card.universeNews { UniverseNewsLabel() }
                if let now { Text(now).font(.body).foregroundStyle(.theme(.text)).lineLimit(3) }
                if let reason = card.looks.reason("story") {
                    Text(reason).font(.body).foregroundStyle(.theme(.text))
                } else {
                    Button("Continue", systemImage: "play.fill") { actions.open(card.story) }
                        .pill(prominent: true).controlSize(.large).padding(.top, 4)
                }
            }
            .padding(.horizontal)
        }
    }
}

/// A story's, a chapter's or a universe's card: its picture with the words underneath, all of it one button, and "..."
/// beside the words when there are actions.
private struct HomeCard: View {
    let cover: URL?
    let title: String
    let line: String?
    var news = false                // its universe has a newer update
    let width: CGFloat?
    var menu: [RowAction] = []
    let open: () -> Void
    @ScaledMetric(relativeTo: .body) private var dots: CGFloat = 26         // the "..." button grows with the text

    var body: some View {
        Button(action: open) {
            CardFace(cover: cover, title: title, line: line, news: news, room: menu.isEmpty ? 0 : max(44, dots))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: width)
        .overlay(alignment: .bottomTrailing) {
            if !menu.isEmpty { RowActionsButton(name: title, actions: menu) }
        }
    }
}

/// A card's picture with its words underneath. `room` is what a button beside the words needs.
struct CardFace: View {
    let cover: URL?
    let title: String
    let line: String?
    var news = false
    var room: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Decoration: the words below say it all. Left readable, a whole button would take on the picture's
            // identifier, and the layout check would say it covers its own title.
            CoverPicture(url: cover).frame(height: HomePage.pictureHeight).accessibilityHidden(true)
            CardWords(title: title, line: line, news: news)
                .padding(.trailing, room)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        }
    }
}

struct CardWords: View {
    let title: String
    let line: String?
    var news = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline).foregroundStyle(.theme(.text)).lineLimit(3)
            if news { UniverseNewsLabel() }
            if let line { Text(line).font(.caption).foregroundStyle(.theme(.quietText)) }
        }
        .multilineTextAlignment(.leading)
    }
}

/// A newer update of the story's universe is waiting; nothing changes until the host updates from the story menu.
struct UniverseNewsLabel: View {
    var body: some View {
        Label("Universe update", systemImage: "arrow.down.circle").labelStyle(.snug).font(.caption).foregroundStyle(.theme(.accent))
    }
}

/// A cover in the frame it's given: the picture, or the theme's emblem while there's none.
struct CoverPicture: View {
    let url: URL?
    var corner: CGFloat = 12
    var description: String? = nil

    var body: some View {
        if let url {
            StoredImage(url: url, description: description, corner: corner)
        } else {
            ZStack {
                Rectangle().fill(.theme(.card))
                ThemeEmblem(size: 32)
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .accessibilityHidden(true)
        }
    }
}
