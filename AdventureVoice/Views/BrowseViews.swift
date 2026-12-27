import SwiftUI

/// Browse universes: finished ones from our website, with the ones that come with the app.
struct BrowseView: View {
    @ObservedObject var library: LibraryOnPhone
    @ObservedObject var list: CatalogStore
    var see: (LibraryPages.Item) -> Void

    var body: some View {
        BrowsePage(items: library.items, trouble: list.trouble, day: list.checked?.formatted(.dateTime.day().month(.wide)),
                   hasList: list.catalog != nil, checked: list.checked, asking: list.isAsking, online: library.isOnline, cover: { await Self.cover(of: $0, list) },
                   see: see, again: { Task { await list.refresh() } })
            .refreshable { await list.refresh() }
            .task {
                library.read()
                await list.refresh()
            }
    }

    static func cover(of i: LibraryPages.Item, _ list: CatalogStore) async -> UIImage? {
        switch i.source {
        case .site(let e): return await list.cover(of: e).flatMap { UIImage(data: $0) }
        case .app:
            let id = i.id
            return await Task.detached(priority: .userInitiated) {
                CuratedUniverses.bundled().first { $0.manifest.id == id }?.cover.flatMap { UIImage(data: $0) }
            }.value
        }
    }
}

/// The page itself, from plain values, so the layout gallery can show every state of it.
struct BrowsePage: View {
    let items: [LibraryPages.Item]
    var trouble: CatalogStore.Trouble? = nil
    var day: String? = nil
    var hasList = false
    /// Covers that couldn't be fetched are tried again after this changes.
    var checked: Date? = nil
    var asking = false
    var online = true
    var cover: (LibraryPages.Item) async -> UIImage? = { _ in nil }
    var see: (LibraryPages.Item) -> Void = { _ in }
    var again: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let trouble { notice(trouble) }
                if asking, items.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                if items.isEmpty, trouble == nil, !asking {
                    Text(LibraryPages.empty).font(.subheadline).foregroundStyle(.theme(.quietText))
                }
                ForEach(items) { i in
                    Button { see(i) } label: { card(i) }.buttonStyle(.plain)
                }
                if online { Text(LibraryPages.privacy).font(.caption).foregroundStyle(.theme(.quietText)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.theme(.background))
        .navigationTitle("Browse universes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func notice(_ t: CatalogStore.Trouble) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(LibraryPages.words(t, day: hasList ? day : nil)).font(.subheadline).foregroundStyle(.theme(.text))
            if t != .newerApp {
                Button("Try again", systemImage: "arrow.clockwise", action: again).pill().disabled(asking)
            }
        }
        .modifier(OnCard())
    }

    private func card(_ i: LibraryPages.Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Decoration, as in the universe list: the words below say it all.
            LibraryCover(key: .init(item: i, checked: checked), load: { await cover(i) }).frame(height: 170).accessibilityHidden(true).padding(.bottom, 4)
            Text(i.title).font(.headline).foregroundStyle(.theme(.text))
            if !i.line.isEmpty { Text(i.line).font(.subheadline).foregroundStyle(.theme(.text)) }
            Text(i.status).font(.caption).foregroundStyle(.theme(.quietText))
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A cover that has to be fetched or unpacked first: the theme's emblem stands there until then, or when there is none.
private struct LibraryCover: View {
    struct Key: Equatable { var item: LibraryPages.Item; var checked: Date? }
    let key: Key
    let load: () async -> UIImage?
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { CoverPicture(url: nil) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .task(id: key) { if let new = await load() { image = new } }
    }
}

// MARK: One universe

/// A universe of the library, before, while and after it's downloaded.
struct LibraryUniverseView: View {
    let entry: UniverseCatalog.Entry
    @ObservedObject var library: LibraryOnPhone
    @ObservedObject var download: CatalogDownload
    /// Called with the universe on this phone when the player wants to start a story in it.
    var start: (UniverseMeta) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var cover: UIImage?

    var body: some View {
        LibraryUniversePage(entry: entry, cover: cover, step: library.step(for: entry), download: { download.start(entry) },
                            stop: { Task { await download.stop() } },
                            start: { id in
                                guard let u = StoryStore.shared.universe(id) else { return }
                                start(u)
                                dismiss()
                            }, close: { dismiss() })
            .task { cover = await library.catalog.cover(of: entry).flatMap { UIImage(data: $0) } }
    }
}

struct LibraryUniversePage: View {
    let entry: UniverseCatalog.Entry
    var cover: UIImage? = nil
    let step: LibraryPages.Step
    var download: () -> Void = {}
    var stop: () -> Void = {}
    var start: (UUID) -> Void = { _ in }
    var close: () -> Void = {}

    var body: some View {
        NavigationStack {
            List {
                UniverseFactsSections(facts: UniverseFacts(entry), cover: cover)
                Section { state }
            }
            .navigationTitle("Universe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close", action: close) }
        }
    }

    @ViewBuilder private var state: some View {
        switch step {
        case .offer(let bytes, let update, let fromPerson):
            if fromPerson { Text(LibraryPages.fromPerson) }
            Button("Download \u{00B7} \(LibraryPages.size(bytes))", systemImage: "square.and.arrow.down", action: download)
            if update != nil { quiet("Your stories stay as they are. Each story's menu has \u{201C}Update from universe\u{201D}.") }
        case .needsNewerApp: quiet(LibraryPages.needsNewerApp)
        case .yours: quiet("You made this one, so it stays as it is.")
        case .here(let id):
            Text("It's on this iPhone.")
            startButton(id)
        case .fetching(let done, let total, let paused):
            VStack(alignment: .leading, spacing: 6) {
                Text(LibraryPages.progress(done, of: total))
                ProgressView(value: Double(done), total: Double(max(total, 1))).accessibilityHidden(true)
                quiet(paused ? LibraryPages.paused : LibraryPages.carriesOn)
            }
            Button("Stop", systemImage: "stop.circle", action: stop)
        case .adding:
            HStack(spacing: 10) {
                ProgressView()
                Text("Adding it to your universes")
            }
        case .added(let id, let update):
            Text(update.map(LibraryPages.updated) ?? "It's on this iPhone.")
            startButton(id)
            Button("Done", systemImage: "checkmark", action: close)
        case .failed(let problem):
            Text(LibraryPages.words(problem))
            Button("Try again", systemImage: "arrow.clockwise", action: download)
        case .waiting(let other):
            quiet("\u{201C}\(other)\u{201D} is downloading. This one can start after it.")
        }
    }

    private func startButton(_ id: UUID) -> some View {
        Button("Start a story here", systemImage: "sparkles") { start(id) }
    }

    private func quiet(_ words: String) -> some View { Text(words).font(.footnote).foregroundStyle(.secondary) }
}

// MARK: What's in a universe

/// What a universe's window tells about it, from a file or from the library's list: only the setting, never spoilers.
struct UniverseFacts {
    var title: String
    var blurb: String
    var maker: String
    var update: Int
    var license: String?
    var basedOn = ""
    var whatsNew: String?
    var fanSources: [String] = []
    var tone: UniverseManifest.ToneLabels?
    var ceiling: UniverseManifest.ContentCeiling?
    var counts = UniverseManifest.Counts()
    var highlights = UniverseManifest.Highlights()

    init(_ e: UniverseCatalog.Entry) {
        title = e.title
        blurb = e.paragraph.isEmpty ? e.line : e.paragraph
        maker = e.maker ?? "Adventure Together"
        update = e.update
        license = e.license?.label
        whatsNew = e.whatsNew
        tone = e.tone
        ceiling = e.ceiling
        counts = e.counts ?? .init()
        highlights = e.highlights ?? .init()
    }

    /// `official`: it's ours. Our name stands on it, or on what it was made from, only then.
    init(_ m: UniverseManifest, official: Bool) {
        title = m.title
        blurb = m.blurb
        maker = official ? "Adventure Together" : OfficialSeal.isOurName(m.penName) ? "Not named" : m.penName ?? "Not named"
        update = m.version
        license = m.license.label
        basedOn = m.basedOn.map { a in
            guard let pen = a.penName, official || !OfficialSeal.isOurName(pen) else { return a.title }
            return "\(a.title) by \(pen)"
        }.joined(separator: ", ")
        whatsNew = m.whatsNew
        fanSources = m.isFanWorld ? m.fanSources : []
        tone = m.tone
        ceiling = m.ceiling
        counts = m.counts
        highlights = m.highlights
    }
}

struct UniverseFactsSections: View {
    let facts: UniverseFacts
    let cover: UIImage?

    var body: some View {
        if let cover {
            Section {
                Image(uiImage: cover).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Cover of \(facts.title)")
            }
        }
        Section {
            // In the page, where it wraps: as the bar's title most names were cut off.
            Text(facts.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if !facts.blurb.isEmpty { Text(facts.blurb) }
            LabeledContent("Made by", value: facts.maker)
            LabeledContent("Update", value: "\(facts.update)")
            if let license = facts.license { LabeledContent("License", value: license) }
            if !facts.basedOn.isEmpty { LabeledContent("Based on", value: facts.basedOn) }
            if let w = facts.whatsNew, !w.isEmpty { LabeledContent("What's new", value: w) }
        }
        if !facts.fanSources.isEmpty {
            Section {
                Label("Fan world, based on \(facts.fanSources.joined(separator: ", "))", systemImage: "person.2.wave.2")
            } footer: {
                Text("Made by a fan, not by the owners of those universes. Share it with friends only, and never sell it.")
            }
        }
        if facts.tone != nil || facts.ceiling != nil {
            Section("Tone") {
                if let tone = facts.tone { ForEach(tone.lines, id: \.0) { LabeledContent($0.0, value: $0.1) } }
                if let c = facts.ceiling { Label(c.label + ": every table here keeps to it", systemImage: "figure.and.child.holdinghands") }
            }
        }
        if facts.counts != .init() || facts.highlights != .init() { inside }
    }

    private var inside: some View {
        let c = facts.counts, h = facts.highlights
        return Section("What's inside") {
            count("Peoples and kinds", c.kinds, h.kinds)
            count("Houses and realms", h.houses.count, h.houses)
            count("Places", c.places, h.places)
            count("Characters", c.people, h.people)
            count("Designs", c.designs, h.designs)
            if c.pictures > 0 { LabeledContent("Pictures", value: "\(c.pictures), painted already") }
            if c.voices > 0 { LabeledContent("Voices", value: "\(c.voices)") }
            if c.sealed > 0 { Label("Plus some surprises only the DM sees", systemImage: "lock") }
            if !h.style.isEmpty { LabeledContent("Art style", value: h.style) }
        }
    }

    @ViewBuilder private func count(_ label: String, _ n: Int, _ names: [String]) -> some View {
        if n > 0 || !names.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                LabeledContent(label, value: "\(max(n, names.count))")
                if !names.isEmpty { Text(names.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}
