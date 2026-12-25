import SwiftUI

/// "Update from universe", from the story menu on the host's phone: what a newer update of the story's universe
/// would bring in, and the host's choice where the story and the universe both changed something. Nothing
/// changes until Update; one Undo lasts until the next turn (Engine/StoryPlanting.swift).
struct UniverseUpdateView: View {
    @ObservedObject var session: GameSession
    @State private var update: GameSession.UniverseUpdate?
    @State private var eraGone = false

    var body: some View {
        UniverseUpdateList(update: update, canUndo: session.canUndoUniverseUpdate,
                           apply: { session.updateFromUniverse(useTheirs: $0); refresh() },
                           undo: { session.undoUniverseUpdate(); refresh() },
                           busy: !session.canChangeFromUniverse, eraGone: eraGone)
            .onAppear(perform: refresh)
            .onChange(of: session.turnRunning) { refresh() }
    }

    private func refresh() {
        update = session.universeUpdate()
        eraGone = update == nil && session.universeEraGone
        if let update { session.noteUpToDate(with: update) }   // nothing to bring in: the badge goes
    }
}

/// The update window's contents, from plain values so the layout gallery can show it.
struct UniverseUpdateList: View {
    let update: GameSession.UniverseUpdate?
    let canUndo: Bool
    let apply: (Set<String>) -> Void
    let undo: () -> Void
    /// A turn is on its way: Update and Undo wait for it.
    var busy = false
    /// The universe no longer has the era this story started in.
    var eraGone = false
    @Environment(\.dismiss) private var dismiss
    @State private var useTheirs: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                if let update {
                    Section {
                        Text(Self.versions(update))
                    } footer: {
                        Text("Only what the universe changed comes in. What changed in this story stays, and nothing made in play is taken away.")
                    }
                    if update.isEmpty {
                        Section { Text("This story already has everything from \(update.universe).") }
                    } else {
                        changes(update.plan)
                        if update.notesAreNewer { Section { Text("The storyteller's notes are newer too.") } }
                        Section {
                            Button("Update", systemImage: "arrow.down.circle") { apply(useTheirs); useTheirs = [] }
                                .pill(prominent: true)
                                .disabled(busy)
                        } footer: {
                            Text(busy ? "Wait for the turn to finish." : "You can undo it until the next turn.")
                        }
                    }
                }
                if update == nil && canUndo { Section { Text(nothingToUpdate) } }
                if canUndo {
                    Section {
                        Button("Undo", systemImage: "arrow.uturn.backward") { undo() }.pill().disabled(busy)
                    } footer: {
                        Text("Undoes the last update: the world, looks and voices go back as they were before it. Changes made to them since then are undone too.")
                    }
                }
            }
            .overlay {
                if update == nil && !canUndo {      // with an Undo to show, the list says it instead
                    ContentUnavailableView("No universe to update from", systemImage: "globe", description: Text(nothingToUpdate))
                }
            }
            .navigationTitle("Update from universe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } } }
        }
    }

    private var nothingToUpdate: String {
        eraGone ? "The universe's newest update no longer has the era this story takes place in. The story keeps everything it has."
                : "This story wasn't started from a shared universe."
    }

    @ViewBuilder private func changes(_ plan: CanonRules.Plan) -> some View {
        rows("New in the universe", plan.added, note: "These come into the story.")
        rows("Changed in the universe", plan.changed, note: "The universe's version comes in. Where play has got to stays.")
        if plan.conflicts.contains(where: { !$0.hidden }) {
            Section {
                ForEach(plan.conflicts.filter { !$0.hidden }) { c in
                    Toggle(isOn: Binding(get: { useTheirs.contains(c.id) },
                                         set: { if $0 { useTheirs.insert(c.id) } else { useTheirs.remove(c.id) } })) {
                        Label(c.name ?? "", systemImage: Self.icon(c.area))
                    }
                }
            } header: {
                Text("Changed in both")
            } footer: {
                Text("The story keeps its own version unless you switch on \u{201C}Use the universe's\u{201D} for it.")
            }
        }
        rows("No longer in the universe", plan.removed, note: "These stay in the story.")
        if plan.hiddenCount > 0 {
            Section {
                Text(plan.hiddenCount == 1 ? "Plus 1 entry you haven't discovered yet."
                                           : "Plus \(plan.hiddenCount) entries you haven't discovered yet.")
                    .foregroundStyle(.secondary)
            } footer: {
                Text("They're not named here, so the story keeps its secrets. Where one changed in both, the story's version stays.")
            }
        }
    }

    @ViewBuilder private func rows(_ title: String, _ items: [CanonRules.Change], note: String) -> some View {
        let shown = items.filter { !$0.hidden }
        if !shown.isEmpty {
            Section {
                ForEach(shown) { c in Label(c.name ?? "", systemImage: Self.icon(c.area)) }
            } header: {
                Text(title)
            } footer: {
                Text(note)
            }
        }
    }

    static func icon(_ area: CanonRules.Area) -> String {
        switch area {
        case .world: "globe"
        case .look: "person.crop.square"
        case .style: "paintpalette"
        }
    }

    static func versions(_ u: GameSession.UniverseUpdate) -> String {
        switch (u.from, u.to) {
        case let (from?, to?) where from == to: "\(u.universe), update \(to)."
        case let (from?, to?): "\(u.universe): this story has update \(from), the universe is at update \(to)."
        case let (nil, to?): "\(u.universe), update \(to). This story was started before updates were counted, so every difference is yours to choose."
        default: "\(u.universe)."
        }
    }
}
