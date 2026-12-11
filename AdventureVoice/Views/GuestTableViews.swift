import SwiftUI

// What a joined phone can see and do about the table, the same pages the host has: who is playing, the
// table's sound on this phone (the rules are TableRulesPage), and the player's own character in one place.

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

/// A joined phone's own sound choice on the Table rules page, while a shared screen in the room plays the sound.
struct GuestScreenSound: View {
    @Binding var inRoom: Bool                // this phone's "I'm in the room with the screen"

    var body: some View {
        Section {
            Toggle("I'm in the room with the screen", isOn: $inRoom)
        } header: { Text("Sound") } footer: {
            Text(inRoom ? "The shared screen plays the sound, so this phone stays quiet. You still feel a tap when it's your turn."
                        : "Playing from somewhere else: this phone reads the story aloud as usual.")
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
