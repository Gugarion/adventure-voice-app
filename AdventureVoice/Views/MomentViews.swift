import SwiftUI

/// "What is Mara really thinking?" A Confessional goes to the DM alone and is never shown to the table.
struct ConfessionalSheet: View {
    let character: String
    let send: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What \(character) is really thinking or feeling", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                } footer: {
                    Text("Only the DM sees this. It colours \(character)'s scenes and arc without being said out loud.")
                }
            }
            .navigationTitle("Confessional")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tell the DM") { send(text); dismiss() }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Under a Snap turn: only one player answers this split-second moment.
struct SnapBadge: View {
    let name: String
    let mine: Bool

    var body: some View {
        Label(mine ? "Snap: your move, no time to talk it over" : "Snap: \(name)'s move alone", systemImage: "bolt.fill")
            .font(.caption).foregroundStyle(.orange)
    }
}
