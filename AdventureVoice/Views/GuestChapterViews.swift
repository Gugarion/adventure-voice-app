import SwiftUI

// The story's chapters on a joined phone: the same pages as on the host's (ChapterPageViews), from what this phone has.

/// The stack a window on a joined phone opens the story's pages in, like CodexStack on the host's. `lists`: the
/// Codex's own lists.
struct GuestCodexStack<Root: View, Lists: View>: View {
    @ObservedObject var guest: TableGuest
    @Binding var path: [CodexPage]
    @ViewBuilder let root: () -> Root
    @ViewBuilder let lists: (CodexPage) -> Lists

    var body: some View {
        NavigationStack(path: $path) {
            root()
                .navigationDestination(for: CodexPage.self) { page in
                    switch page {
                    case .card(let id): GuestNamePage(guest: guest, id: id) { path.append($0) }
                    case .chapter(let n): chapter(n)
                    case .picture(let n, let turn): picture(chapter: n, turn: turn)
                    case .player: EmptyView()                    // the host's: here a player's page is their character's
                    case .storySoFar, .shelf, .hidden: lists(page)
                    }
                }
        }
    }

    private func chapter(_ n: Int) -> some View {
        GuestChapterReader(guest: guest, chapter: n) { page, missing, _ in
            ChapterPageView(page: page, more: missing.line, picture: guest.pictureFile, links: WorldWire.nameLinks(guest.world)) {
                path.append(.picture(chapter: n, turn: $0.turn))
            }
        }
        .environment(\.openURL, openName)
    }

    private func picture(chapter n: Int, turn: Int) -> some View {
        GuestChapterReader(guest: guest, chapter: n) { page, _, speakers in
            ChapterPictureView(page: page, start: .init(chapter: n, turn: turn), names: speakers, sheets: sheets(of: speakers),
                               links: WorldWire.nameLinks(guest.world), picture: guest.pictureFile)
        }
        .environment(\.openURL, openName)
    }

    private func sheets(of speakers: [String: String]) -> [String: URL] {
        guard let state = guest.state, let story = state.storyID else { return [:] }
        return TablePictures.sheets(state.pictures, of: speakers, story: story)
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

extension GuestCodexStack where Lists == EmptyView {
    init(guest: TableGuest, path: Binding<[CodexPage]>, @ViewBuilder root: @escaping () -> Root) {
        self.init(guest: guest, path: path, root: root, lists: { _ in EmptyView() })
    }
}

/// Reads a chapter on a joined phone for the view inside: its page, what's missing from it and its speakers' names.
struct GuestChapterReader<Content: View>: View {
    @ObservedObject var guest: TableGuest
    let chapter: Int
    @ViewBuilder let content: (ChapterPages.Page, GuestChapter.Missing, [String: String]) -> Content

    var body: some View {
        // The chapter in play can end while it's open: then its page is fetched like any other.
        let finished = guest.state?.chapters?.contains { $0.number == chapter && !$0.now } == true
        Group {
            switch guest.reading(chapter) {
            case .page(let page, let missing, let speakers): content(page, missing, speakers)
            case .absent(let why): ChapterNotHere(chapter: chapter, why: why)
            }
        }
        .onAppear { if finished { guest.openChapter(chapter) } }
        .onChange(of: finished) { _, now in if now { guest.openChapter(chapter) } }
    }
}

/// A chapter's page when this phone has nothing of it.
struct ChapterNotHere: View {
    let chapter: Int
    let why: GuestChapter.Absence

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if why == .coming { ProgressView() }
                Text(why.line).foregroundStyle(.theme(.quietText)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
        .background(.theme(.background))
        .navigationTitle("Chapter \(chapter)")
        .navigationBarTitleDisplayMode(.inline)
    }
}
