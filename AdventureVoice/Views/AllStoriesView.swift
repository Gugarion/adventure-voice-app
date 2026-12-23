import SwiftUI

/// What a universe's menu does in All stories.
struct UniverseActions {
    var newStory: (UniverseMeta) -> Void = { _ in }
    var rename: (UniverseMeta) -> Void = { _ in }
    var notes: (UniverseMeta) -> Void = { _ in }
    var share: (StoryMeta) -> Void = { _ in }            // from the universe's latest story
    var delete: (UniverseMeta) -> Void = { _ in }
}

/// Every story, under its universe, and the universes' own menus. It opens nothing itself: HomeView does.
struct AllStoriesView: View {
    let shelf: HomeShelf
    var start: UUID? = nil              // the universe to begin at
    var message: String? = nil
    var story: (StoryMeta) -> [RowAction] = { _ in [] }
    var universe = UniverseActions()
    @State private var atStart = false         // coming back from a story keeps its place in the list

    var body: some View {
        ScrollViewReader { scroll in
            List {
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                ForEach(shelf.universes) { universeSection($0) }
                let standalone = shelf.stories.filter { s in !shelf.universes.contains { $0.id == s.story.universeID } }
                if !standalone.isEmpty {
                    Section(shelf.universes.isEmpty ? "Stories" : "Standalone stories") {
                        ForEach(standalone) { storyRow($0) }
                    }
                }
            }
            .task {
                guard let start, !atStart else { return }
                atStart = true
                scroll.scrollTo(start, anchor: .top)
            }
        }
        .navigationTitle("All stories")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func universeSection(_ card: HomeShelf.Universe) -> some View {
        let u = card.universe
        let stories = shelf.stories.filter { $0.story.universeID == u.id }
        return Section {
            ForEach(stories) { storyRow($0) }
            Button("New story in \(u.name)", systemImage: "plus") { universe.newStory(u) }
        } header: {
            HStack {
                Label(card.shared ? "\(u.name) (shared)" : u.name, systemImage: card.shared ? "globe.americas.fill" : "globe")
                Spacer()
                Menu {
                    Button("Rename", systemImage: "pencil") { universe.rename(u) }
                    Button("Universe notes (no spoilers)", systemImage: "book") { universe.notes(u) }
                    // A universe file is made from its most recent story, which holds the looks and pictures.
                    if let latest = stories.first?.story {
                        Button("Share universe...", systemImage: "square.and.arrow.up") { universe.share(latest) }
                    }
                    Button("Delete universe", systemImage: "trash", role: .destructive) { universe.delete(u) }
                } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Actions for \(u.name)")
            }
            .id(u.id)
        }
    }

    private func storyRow(_ s: HomeShelf.Story) -> some View {
        let actions = story(s.story)
        return NavigationLink(value: s.story) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.story.title).font(.headline)
                    if s.universeNews { UniverseNewsLabel() }
                    Text(s.status).font(.caption).foregroundStyle(.secondary)
                    Text(s.story.updated, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                RowActionsButton(name: s.story.title, actions: actions)
            }
        }
        .fullSeparator()
        .rowActions(s.story.title, actions, button: false)
    }
}
