import SwiftUI

/// Starts a new story: standalone, in an existing universe, or in a brand-new universe.
struct NewStorySheet: View {
    let initialUniverse: UniverseMeta?
    let universes: [UniverseMeta]
    var onCreate: (StoryMeta) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var choice = "none"          // "none", "new", or a universe id
    @State private var newUniverseName = ""
    @State private var notesOnly = false             // the chosen universe has stories, and no starting point yet
    @State private var eras: [UniverseEra] = []      // the chosen universe's, when there are two or more
    @State private var era = ""
    @State private var blocked: String?             // why no story can begin in the chosen universe
    @State private var quickStart = false
    @State private var withFriends = false
    @State private var rules: TableRules?         // set in the optional wizard, saved with the new story
    @State private var settingRules = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Working title (optional)", text: $title)
                }
                Section {
                    Picker("Universe", selection: $choice) {
                        Text("None (standalone)").tag("none")
                        ForEach(universes) { Text($0.name).tag($0.id.uuidString) }
                        Text("New universe...").tag("new")
                    }
                    if choice == "new" {
                        TextField("Universe name", text: $newUniverseName)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Stories in the same universe share a world, its history and its characters. The DM weaves in what happened in the other stories.")
                        if let blocked { Text(blocked).foregroundStyle(.theme(.text)) }
                        if notesOnly { Text("No starting point yet, so this story begins from the universe's notes only.") }
                    }
                }
                if !eras.isEmpty { EraPicker(eras: eras, choice: $era) }
                Section {
                    Toggle("Start with friends", isOn: $withFriends)
                } footer: {
                    Text(withFriends
                         ? "The story opens in a lobby: invite friends, then start. You set up the story together by voting, everyone makes their character at the same time on their own phone, then the DM ties the characters together."
                         : "Play on your own, or add friends at any time.")
                }
                Section {
                    Picker("Setup", selection: $quickStart) {
                        Text("Full setup (about 10 questions)").tag(false)
                        Text("Quick start (3 questions)").tag(true)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("How the DM sets it up")
                } footer: {
                    Text(quickStart
                         ? "The DM asks only the essentials (your character, hard lines, length) and fills in the rest."
                         : "The DM walks you through a full session zero: your character, genre, inspirations, the opening, must-haves, hard lines, moments you hope for, how dangerous and puzzling it should be, and how long. Then it asks a few questions to shape the plot.")
                }
                Section {
                    Button(rules == nil ? "Set table rules" : "Change table rules", systemImage: "slider.horizontal.below.rectangle") {
                        settingRules = true
                    }
                } footer: {
                    Text(rules == nil
                         ? "Optional. Pace, tone, difficulty and more, with sliders. Skip it and the DM asks you instead. You can change them any time from the story's menu."
                         : "Set. The DM won't ask about these again. You can change them any time from the story's menu.")
                }
            }
            .navigationTitle("New story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { create() }
                        .disabled(blocked != nil || choice == "new" && newUniverseName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if let u = initialUniverse { choice = u.id.uuidString } }
            .onChange(of: choice) {
                let store = StoryStore.shared, chosen = universes.first { $0.id.uuidString == choice }
                eras = chosen.map { store.timeline(for: $0).choices } ?? []
                notesOnly = chosen.map { !store.hasSeed($0) && store.isMadeHere($0) && !store.stories(in: $0).isEmpty } ?? false
                era = eras.first?.id ?? ""
                blocked = chosen.flatMap { store.seedState(of: $0).reason("universe") }
            }
            .window(isPresented: $settingRules) { TableRulesWizard(rules: rules ?? TableRules()) { rules = $0 } }
        }
    }

    private func create() {
        let store = StoryStore.shared
        var universe: UniverseMeta?
        if choice == "new" {
            universe = store.createUniverse(name: newUniverseName.trimmingCharacters(in: .whitespaces))
        } else if choice != "none" {
            universe = universes.first { $0.id.uuidString == choice }
        }
        var story = store.createStory(
            title: title.trimmingCharacters(in: .whitespaces).isEmpty ? "New adventure" : title,
            bible: "", universe: universe, era: era.isEmpty ? nil : era,
            openingNote: quickStart ? "Quick start." : nil)
        if withFriends { story.lobby = true; store.save(story) }
        if let rules { store.saveTableRules(rules, for: story) }
        dismiss()
        onCreate(story)
    }
}
