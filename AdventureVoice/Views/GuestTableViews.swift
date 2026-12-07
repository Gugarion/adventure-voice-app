import SwiftUI

// What a joined phone can see and do about the table, the same pages the host has: who is playing, the
// table's rules (read-only, with a style proposal), and the player's own character in one place.

/// Who is at the table, read-only.
struct GuestPlayersView: View {
    let seats: [TableSeat]
    let me: UUID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(seats) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(s.character.isEmpty ? s.name : "\(s.name) (\(s.character))").font(.headline)
                            if s.id == me { Text("You").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if s.host == true { Text("Host").font(.caption).foregroundStyle(.secondary) }
                        }
                        Text(TableSeatRules.status(present: s.present, ownTime: s.ownTime == true))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle("Players")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// The table's rules as the host set them. Only the style can be changed from here, by asking the table.
struct GuestTableRulesView: View {
    let state: TableState
    @Binding var inRoom: Bool                // this phone's "I'm in the room with the screen"
    let propose: (TableStyle) -> Void
    @State private var picking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Right now", value: state.mode.label)
                } footer: { Text(state.mode.explanation) }
                Section {
                    Button { picking = true } label: {
                        LabeledContent("Table style", value: (state.style ?? .party).label)
                    }
                    LabeledContent("Time limit for votes", value: state.voteLimit.map { "\($0) minutes" } ?? "None, waits for everyone")
                    LabeledContent("Votes", value: state.hiddenVotes == true ? "Hidden until everyone has voted" : "Shown as they come in")
                    LabeledContent("Table mood line", value: state.tableMood == true ? "On" : "Off")
                    LabeledContent("Your call", value: state.yourCall == false ? "Off" : "On")
                } header: { Text("Turns and votes") } footer: {
                    Text("Only the host changes these. You can ask the table to change the style.")
                }
                if state.screenPlaysSound == true {
                    Section {
                        Toggle("I'm in the room with the screen", isOn: $inRoom)
                    } header: { Text("Sound") } footer: {
                        Text(inRoom ? "The shared screen plays the sound, so this phone stays quiet. You still feel a tap when it's your turn."
                                    : "Playing from somewhere else: this phone reads the story aloud as usual.")
                    }
                }
                let limits = state.ceiling ?? [:]
                if !limits.isEmpty {
                    Section("Content limits for the whole table") {
                        ForEach(ContentDial.allCases) { d in
                            if let level = limits[d.rawValue], ContentDial.levels.indices.contains(level) {
                                LabeledContent(d.label, value: ContentDial.levels[level].capitalized)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Turns and votes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .window(isPresented: $picking) { StylePicker(current: state.style ?? .party, propose: propose) }
        }
    }
}

/// The story's table rules as the host set them (the wizard's pages, read-only), with Open world.
struct GuestStoryRulesView: View {
    let rules: TableRules?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let rules {
                    Section(TableRules.Page.rules.title) {
                        LabeledContent("Rules", value: rules.choice.title)
                        if rules.choice == .fateChecks, let d = TableRules.dial("fate") {
                            LabeledContent("How often", value: d.stops[rules.stop(d.id)])
                        }
                        if rules.choice == .houseRules, !rules.houseRulesText.isEmpty {
                            Text(rules.houseRulesText).font(.callout)
                        }
                    }
                    ForEach(TableRules.Page.allCases.filter { $0 != .rules }) { page in
                        let dials = TableRules.dials.filter { $0.page == page }
                        if !dials.isEmpty || !rules.note(page).isEmpty {
                            Section(page.title) {
                                ForEach(dials) { d in LabeledContent(d.title, value: d.stops[rules.stop(d.id)]) }
                                if !rules.note(page).isEmpty { Text(rules.note(page)).font(.callout) }
                            }
                        }
                    }
                    Section {
                        LabeledContent("Open world", value: rules.isOpenWorld ? "On" : "Off")
                    } footer: {
                        Text(rules.isOpenWorld ? "Everyone sees what can be learned about every name in the world, not only what their own character knows."
                                               : "You see what your own character knows about the world.")
                    }
                } else {
                    Text("The host hasn't set table rules for this story yet.").foregroundStyle(.secondary)
                }
                Section {} footer: { Text("Only the host changes these.") }
            }
            .navigationTitle("Table rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Everything about the player's own character: look and photo, reaction faces, arc card, limits and autopilot,
/// how the name is said, and stepping away.
struct GuestMyCharacterView: View {
    @ObservedObject var guest: TableGuest
    @State private var editingArc = false
    @State private var sounds = ""
    @State private var sentSounds = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let state = guest.state, let me = state.you {
                    let here = me.present || me.ownTime
                    Section {
                        NavigationLink("Look, photo and reaction faces") { GuestLookView(guest: guest, character: me.character) }
                        if !me.character.isEmpty {
                            Button(me.arc == nil ? "Fill in the arc card" : "Arc card") { editingArc = true }
                        }
                        NavigationLink("Limits and autopilot") { GuestLimits(guest: guest, player: me) }
                        Button(here ? "Step away" : "I'm back", systemImage: "figure.walk") { guest.send(.present(!here)) }
                    } footer: {
                        Text(here ? "While you're away, your character stays with the group on autopilot, and big personal choices wait for you."
                                  : "You're away: your character is on autopilot.")
                    }
                    if !me.character.isEmpty {
                        Section {
                            TextField("e.g. mah-RAH", text: $sounds)
                            Button("Send to the host", systemImage: "paperplane") {
                                guest.send(.pronounce(sounds))
                                sounds = ""
                                sentSounds = true
                            }
                            .disabled(sounds.trimmingCharacters(in: .whitespaces).isEmpty)
                            if sentSounds { Label("Every voice says it this way from now on", systemImage: "checkmark.circle").foregroundStyle(.theme(.success)) }
                        } header: {
                            Text("How \(me.character) is said")
                        } footer: {
                            Text("Syllables split by hyphens, the stressed one in capitals.")
                        }
                    }
                } else {
                    Text("Pick who you're playing first.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle(guest.state?.you.map { $0.character.isEmpty ? "My character" : $0.character } ?? "My character")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .window(isPresented: $editingArc) { arcEditor }
        }
    }

    @ViewBuilder private var arcEditor: some View {
        if let state = guest.state, let me = state.you {
            ArcCardEditor(character: me.character,
                          others: state.seats.filter { $0.id != me.id }.map { (id: $0.id, name: $0.character.isEmpty ? $0.name : $0.character) },
                          card: me.arc ?? ArcCard(), suggested: state.arcSuggestion) { guest.send(.arc($0)) }
        }
    }
}
