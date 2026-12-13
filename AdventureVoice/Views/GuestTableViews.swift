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
