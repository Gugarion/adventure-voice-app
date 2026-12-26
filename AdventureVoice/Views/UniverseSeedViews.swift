import SwiftUI

/// "Save a starting point", from the page of a universe made on this phone: which story new stories take their world
/// from, and what goes in (Engine/StartingPoint.swift does the work).
struct StartingPointView: View {
    let universe: UniverseMeta
    /// The save is done: the page behind this window has something new to show.
    var onSaved: () -> Void = {}
    @State private var form = StartingPointForm.Model()

    /// What the preview depends on. The line about the universe doesn't change it.
    private struct Need: Equatable {
        var story: UUID?
        var options: UniverseLibrary.ExportOptions
    }
    private var need: Need {
        var o = form.options
        o.blurb = ""
        return Need(story: form.chosen, options: o)
    }

    var body: some View {
        StartingPointForm(universe: universe.name, model: $form, choose: choose, save: save)
            .task { await load() }
            .task(id: need) { await look() }
    }

    private func load() async {
        guard form.sources == nil else { return }
        let u = universe
        let (sources, replaces) = await Task.detached(priority: .userInitiated) {
            (StoryStore.shared.startingPointSources(StoryStore.shared.stories(in: u)), StoryStore.shared.startingPoint(u) != nil)
        }.value
        form.replaces = replaces
        form.sources = sources
        if let first = sources.first(where: { $0.state == .ready }) { choose(first.story) }
    }

    private func choose(_ s: StoryMeta) {
        guard s.id != form.chosen else { return }       // nothing would be read again
        form.preview = nil
        form.problem = nil
        form.choices = .init()
        form.options = UniverseLibrary.options(for: s, store: .shared)
        form.options.title = universe.name
        form.options.secrets = .sealed
        form.options.pictures = Set(UniverseManifest.PictureGroup.allCases)
        form.options.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        form.chosen = s.id
    }

    /// What would go in, read again after every choice.
    private func look() async {
        guard let s = form.story else { return }
        let o = form.options
        form.preview = nil
        let read = await Task.detached(priority: .userInitiated) {
            (StoryStore.shared.startingPointChoices(for: s),
             Result { try StartingPointPreview.read(s, store: .shared, options: o, voices: UniverseVoices.access) })
        }.value
        guard !Task.isCancelled else { return }
        form.choices = read.0
        switch read.1 {
        case .success(let p): form.preview = p; form.problem = nil
        case .failure(let e): form.problem = e.localizedDescription
        }
    }

    private func save() {
        guard let s = form.story, form.stage == .choosing else { return }
        let o = form.options
        form.stage = .saving
        form.problem = nil
        Task {
            let done = await Task.detached(priority: .userInitiated) {
                Result { try StoryStore.shared.saveStartingPoint(from: s, options: o, voices: UniverseVoices.access) }
            }.value
            switch done {
            case .success: form.stage = .saved; onSaved()
            case .failure(let e): form.stage = .choosing; form.problem = e.localizedDescription
            }
        }
    }
}

/// The window's contents, from plain values so the layout gallery can show it.
struct StartingPointForm: View {
    enum Stage { case choosing, saving, saved }
    struct Model {
        var sources: [StartingPointSource]? = nil       // nil until they're read
        var chosen: UUID? = nil
        var options = UniverseLibrary.ExportOptions(title: "")
        var choices = UniverseLibrary.Choices()
        var preview: StartingPointPreview? = nil
        /// There is one already.
        var replaces = false
        var stage = Stage.choosing
        var problem: String? = nil

        var story: StoryMeta? { sources?.first { $0.id == chosen }?.story }
    }

    let universe: String
    @Binding var model: Model
    var choose: (StoryMeta) -> Void = { _ in }
    var save: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    private var saving: Bool { model.stage == .saving }

    var body: some View {
        NavigationStack {
            Form {
                if model.stage == .saved {
                    Section {
                        Text("Saved. New stories in \(universe) begin from here.")
                        Button("Done", systemImage: "checkmark") { dismiss() }.pill(prominent: true)
                    }
                } else {
                    Group {
                        Section {
                            Text("New stories in \(universe) will begin from this: its peoples, places, looks, voices and pictures. Never your story, your players or anything from a photo.")
                        }
                        sourceSection
                        if model.story != nil {
                            contentsSection
                            ChangedInPlaySection(choices: model.choices, options: $model.options)
                            ReadyMadeSection(choices: model.choices, options: $model.options)
                            LeftOutSection(leftOut: model.preview?.leftOut ?? [])
                            Section("What it's about") {
                                TextField("A line or two (optional)", text: $model.options.blurb, axis: .vertical).lineLimit(2...5)
                            }
                            changesSection
                        }
                    }
                    .disabled(saving)
                    if model.story != nil { saveSection }
                }
            }
            .navigationTitle("Starting point")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.disabled(saving) } }
        }
        .interactiveDismissDisabled(saving)
    }

    private var sourceSection: some View {
        Section("Taken from") {
            if let sources = model.sources {
                if sources.count == 1, let only = sources.first {
                    sourceWords(only)
                } else {
                    ForEach(sources) { s in
                        Button { choose(s.story) } label: {
                            HStack {
                                sourceWords(s).frame(maxWidth: .infinity, alignment: .leading)
                                if s.id == model.chosen { Image(systemName: "checkmark").foregroundStyle(.theme(.accent)).accessibilityHidden(true) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(s.state != .ready)
                        .accessibilityAddTraits(s.id == model.chosen ? .isSelected : [])
                    }
                }
            } else {
                ProgressView()
            }
        }
    }

    private func sourceWords(_ s: StartingPointSource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(s.story.title).foregroundStyle(s.state == .ready ? .theme(.text) : .theme(.quietText))
            switch s.state {
            case .ready: EmptyView()
            case .nothing: Text("Nothing to take yet").font(.caption).foregroundStyle(.theme(.quietText))
            case .openFirst: Text("Open it once first").font(.caption).foregroundStyle(.theme(.quietText))
            }
        }
    }

    private var contentsSection: some View {
        Section("What goes in") {
            if let p = model.preview {
                LabeledContent("Peoples, places and more", value: "\(p.entries)")
                if p.designs > 0 { LabeledContent("Designs", value: "\(p.designs)") }
                LabeledContent("Pictures", value: "\(p.pictures)")
                LabeledContent("Voices", value: "\(p.voices)")
                LabeledContent("Space on this phone", value: ModelStorage.label(p.bytes))
                if let hidden = StartingPointRules.hidden(p.hidden) { Label(hidden, systemImage: "lock") }
            } else if model.problem == nil {
                ProgressView()
            }
        }
    }

    @ViewBuilder private var changesSection: some View {
        if let plan = model.preview?.changes {
            if plan.isEmpty {
                Section("What changes") { Text("Nothing in the world or its looks changes.") }
            } else {
                CanonChangeRows(title: "New", items: plan.added)
                CanonChangeRows(title: "Changed", items: plan.changed)
                CanonChangeRows(title: "No longer in it", items: plan.removed)
                Section {
                    if plan.hiddenCount > 0 {
                        Text(plan.hiddenCount == 1 ? "1 hidden thing changes too." : "\(plan.hiddenCount) hidden things change too.")
                    }
                    Text("Stories started from the old one will be offered these changes. No story is changed now.")
                }
            }
        }
    }

    private var saveSection: some View {
        Section {
            Button(saving ? "Saving" : model.replaces ? "Replace starting point" : "Save starting point", systemImage: "flag", action: save)
                .pill(prominent: true)
                .disabled(saving || model.preview == nil)
            if let problem = model.problem { Text(problem).font(.footnote).foregroundStyle(.theme(.quietText)) }
        }
    }
}

// MARK: Shared with "Share universe"

/// What play ended, and the maker's choice for each.
struct ChangedInPlaySection: View {
    let choices: UniverseLibrary.Choices
    @Binding var options: UniverseLibrary.ExportOptions

    var body: some View {
        if !choices.changed.isEmpty || choices.changedHidden > 0 {
            Section {
                ForEach(choices.changed) { e in
                    Picker(e.name, selection: Binding(get: { options.changed[e.id] ?? .leaveOut }, set: { options.changed[e.id] = $0 })) {
                        ForEach(UniverseRules.ChangedChoice.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                if choices.changedHidden > 0 {
                    Text(choices.changedHidden == 1 ? "1 entry you haven't discovered yet is left out."
                                                    : "\(choices.changedHidden) entries you haven't discovered yet are left out.")
                        .foregroundStyle(.theme(.quietText))
                }
            } header: {
                Text("Changed in your story")
            } footer: {
                Text("These changed during play (a death, a fall). Left out by default, so the next story isn't spoiled. Set back makes them as they began.")
            }
        }
    }
}

/// The players' characters, each left out unless it's switched on.
struct ReadyMadeSection: View {
    let choices: UniverseLibrary.Choices
    @Binding var options: UniverseLibrary.ExportOptions

    var body: some View {
        if !choices.players.isEmpty {
            Section {
                ForEach(choices.players) { p in
                    Toggle("Include \(p.name) as a ready-made character", isOn: Binding(
                        get: { options.readyMade.contains(p.key) },
                        set: { if $0 { options.readyMade.insert(p.key) } else { options.readyMade.remove(p.key) } }))
                }
            } header: {
                Text("Player characters")
            } footer: {
                Text("Left out unless you include them. A ready-made character keeps their looks and dossier, nothing of the player.")
            }
        }
    }
}

struct LeftOutSection: View {
    let leftOut: [UniverseLibrary.LeftOut]

    var body: some View {
        if !leftOut.isEmpty {
            Section {
                ForEach(leftOut) { Label($0.line, systemImage: "hand.raised") }
            } header: {
                Text("Left out for privacy")
            } footer: {
                Text("Anything drawn from a real person never leaves your phone.")
            }
        }
    }
}

/// The names of what changed between two updates. Hidden ones are never in it: they're counted elsewhere.
struct CanonChangeRows: View {
    let title: String
    let items: [CanonRules.Change]
    var note: String? = nil

    var body: some View {
        let shown = items.filter { !$0.hidden }
        if !shown.isEmpty {
            Section {
                ForEach(shown) { c in Label(c.name ?? "", systemImage: UniverseUpdateList.icon(c.area)) }
            } header: {
                Text(title)
            } footer: {
                if let note { Text(note) }
            }
        }
    }
}
