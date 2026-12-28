import SwiftUI

/// Leads from a universe's page to its pictures.
struct UniversePictures: Hashable {
    var universe: UniverseMeta
}

/// A universe's pictures, read again after every approval.
struct UniversePicturesScreen: View {
    let universe: UniverseMeta
    let stories: [StoryMeta]
    @State private var pack: UniverseShelf.Pack?
    @State private var reads = 0
    @State private var problem: String?

    private var page: some View { UniversePicturesView(name: universe.name, pack: pack, approve: approve) }

    var body: some View {
        page
            .task(id: reads) {
                let u = universe, mine = stories
                let read = await Task.detached(priority: .userInitiated) { UniverseShelf.read(u, stories: mine, store: .shared).pack }.value
                if !Task.isCancelled { pack = read ?? UniverseShelf.Pack(items: []) }
            }
            .alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(problem ?? "") }
    }

    private func approve(_ item: PictureMarks.Item, _ on: Bool) {
        do { try StoryStore.shared.setApproved(on, item, of: universe, story: pack?.story) }
        catch { problem = error.localizedDescription }
        reads += 1
    }
}

/// Every picture a universe has or still needs, each with whether the host approved it.
struct UniversePicturesView: View {
    let name: String
    /// Nil until it has been read.
    let pack: UniverseShelf.Pack?
    var approve: (PictureMarks.Item, Bool) -> Void = { _, _ in }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let pack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name).font(.title2.bold()).foregroundStyle(.theme(.text)).accessibilityAddTraits(.isHeader)
                        Text(PictureMarks.line(pack.items)).font(.headline).foregroundStyle(.theme(.text))
                        Text("An approved picture is never painted over unless you ask for it. If the look changes, it needs your approval again.")
                            .font(.subheadline).foregroundStyle(.theme(.quietText))
                        if let story = pack.story {
                            Text("These are from \(story.title), the story its world comes from.")
                                .font(.subheadline).foregroundStyle(.theme(.quietText))
                        }
                    }
                    ForEach(UniverseManifest.PictureGroup.allCases) { group in
                        let items = pack.items.filter { $0.group == group }
                        if !items.isEmpty {
                            Text(Self.title(group)).font(.title3.bold()).foregroundStyle(.theme(.text))
                                .padding(.top, 8).accessibilityAddTraits(.isHeader)
                            ForEach(items) { card($0, pack) }
                        }
                    }
                    Text("Emblems, patterns, clothes and things without a picture are kept as words, and aren't counted.")
                        .font(.subheadline).foregroundStyle(.theme(.quietText))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.theme(.background))
        .navigationTitle("Pictures")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static func title(_ g: UniverseManifest.PictureGroup) -> String {
        switch g {
        case .characters: return "Characters"
        case .kinds: return "Peoples and creatures"
        case .designs: return "Designs"
        case .places: return "Places"
        case .things: return "Things"
        }
    }

    private func card(_ i: PictureMarks.Item, _ pack: UniverseShelf.Pack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let url = i.file.flatMap({ pack.art[$0] }) {
                StoredImage(url: url, fit: true, viewable: true, description: [i.name, i.label].compactMap { $0 }.joined(separator: ". "))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(i.name).font(.headline).foregroundStyle(.theme(.text))
                if let label = i.label { Text(label).font(.subheadline).foregroundStyle(.theme(.quietText)) }
                Label(PictureMarks.says(i.state), systemImage: Self.symbol(i.state))
                    .font(.subheadline).foregroundStyle(.theme(i.state == .approved ? .text : .quietText))
                if let why = why(i, pack) { Text(why).font(.subheadline).foregroundStyle(.theme(.quietText)) }
            }
            if i.file != nil, i.state != .waiting || i.canApprove {
                ButtonRow {
                    if i.state != .approved, i.canApprove {
                        Button("Approve", systemImage: "checkmark") { approve(i, true) }.pill()
                            .accessibilityLabel("Approve \(i.name), \(i.label ?? "picture")")
                    }
                    if i.state != .waiting {
                        Button("Take back approval", systemImage: "arrow.uturn.backward") { approve(i, false) }.pill()
                            .accessibilityLabel("Take back approval of \(i.name), \(i.label ?? "picture")")
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .modifier(OnCard())
    }

    /// Why a picture can't be approved now.
    private func why(_ i: PictureMarks.Item, _ pack: UniverseShelf.Pack) -> String? {
        guard i.file != nil, i.state != .approved, !i.canApprove else { return nil }
        if i.unsettled.isEmpty { return "It shows the earlier look. Paint it again before you approve it." }
        let facts = i.unsettled.joined(separator: ", ")
        return pack.story == nil
            ? "Nobody has stated these yet: \(facts). It can't be approved until the world says them."
            : "Nobody has stated these yet: \(facts). Settle them on \(i.name)'s page in the story's Codex first."
    }

    private static func symbol(_ s: PictureMarks.State) -> String {
        switch s {
        case .approved: return "checkmark.seal.fill"
        case .lookChanged: return "exclamationmark.triangle"
        case .waiting: return "circle"
        case .missing: return "photo"
        }
    }
}
