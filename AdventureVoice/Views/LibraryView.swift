import SwiftUI
import UniformTypeIdentifiers

/// The list of stories, plus ways to add one. Bibles are imported without ever being displayed.
struct LibraryView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var stories = StoryStore.shared.stories()
    @State private var showSettings = false
    @State private var importing = false
    @State private var newTitle = ""
    @State private var askNewTitle = false
    @State private var path: [StoryMeta] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if settings.apiKey.isEmpty {
                    Section {
                        Button("Add your Anthropic API key") { showSettings = true }
                    } footer: { Text("The story runs on Claude, so the app needs your API key once.") }
                }
                Section("Stories") {
                    ForEach(stories) { s in
                        NavigationLink(value: s) {
                            VStack(alignment: .leading) {
                                Text(s.title).font(.headline)
                                Text("Chapter \(s.chapter)\(s.chapterComplete ? " complete" : "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { idx in
                        idx.map { stories[$0] }.forEach(StoryStore.shared.delete)
                        refresh()
                    }
                }
                Section("Add a story") {
                    ForEach(StoryStore.bundledBibles(), id: \.title) { b in
                        if !stories.contains(where: { $0.title == b.title }) {
                            Button("Install \u{201C}\(b.title)\u{201D}") {
                                StoryStore.shared.createStory(title: b.title, bible: b.text)
                                refresh()
                            }
                        }
                    }
                    Button("Import a story bible file") { importing = true }
                    Button("Start a brand-new story") { askNewTitle = true }
                }
            }
            .navigationTitle("Adventures")
            .navigationDestination(for: StoryMeta.self) { s in
                PlayView(session: GameSession(story: s, settings: settings))
                    .onDisappear(perform: refresh)
            }
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, UTType(filenameExtension: "md") ?? .plainText]) { result in
                guard case .success(let url) = result else { return }
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
                let heading = text.split(separator: "\n").first { $0.hasPrefix("#") }
                let title = heading.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
                    ?? url.deletingPathExtension().lastPathComponent
                StoryStore.shared.createStory(title: title, bible: text)
                refresh()
            }
            .alert("New story", isPresented: $askNewTitle) {
                TextField("Working title", text: $newTitle)
                Button("Create") {
                    let s = StoryStore.shared.createStory(title: newTitle.isEmpty ? "New adventure" : newTitle, bible: "")
                    newTitle = ""
                    refresh()
                    path.append(s)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Claude will run a short session zero with you, then write the bible itself.")
            }
        }
    }

    private func refresh() { stories = StoryStore.shared.stories() }
}
