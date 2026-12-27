import SwiftUI

/// Every story, under its universe, and the universes' own menus. It opens nothing itself: HomeView does.
struct AllStoriesView: View {
    let shelf: HomeShelf
    var message: String? = nil
    var story: (StoryMeta) -> [RowAction] = { _ in [] }
    var universe = UniverseActions()
    var open: (UniverseMeta) -> Void = { _ in }          // a universe's own page

    var body: some View {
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
                    UniverseMenuItems(universe: u, latest: stories.first?.story, actions: universe) { open(u) }
                } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Actions for \(u.name)")
            }
        }
    }

    private func storyRow(_ s: HomeShelf.Story) -> some View {
        let actions = story(s.story)
        return NavigationLink(value: s.story) {
            HStack {
                StoryRowWords(card: s)
                Spacer(minLength: 0)
                RowActionsButton(name: s.story.title, actions: actions)
            }
        }
        .fullSeparator()
        .rowActions(s.story.title, actions, button: false)
    }
}
