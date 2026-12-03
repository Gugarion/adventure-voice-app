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

/// Emoji on the DM's latest turn, when the host has the table-mood line on. A few per player count.
struct MoodRow: View {
    let mood: [String: [String]]
    let me: UUID?
    let react: (String) -> Void

    var body: some View {
        let mine = me.flatMap { mood[$0.uuidString] } ?? []
        let all = mood.values.flatMap { $0.prefix(Crawl.moodPerPlayer) }
        HStack(spacing: 6) {
            ForEach(PartyChoice.quickReactions, id: \.self) { e in
                let n = all.filter { $0 == e }.count
                Button { react(e) } label: {
                    Text(n > 0 ? "\(e)\(n)" : e).font(.callout)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.secondary.opacity(mine.contains(e) ? 0.25 : 0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(me == nil || mine.count >= Crawl.moodPerPlayer)
            }
        }
        .accessibilityLabel("React to this turn")
    }
}

/// The end-of-chapter Crawl: a few light awards from how the table played.
struct CrawlCard: View {
    let chapter: Int
    let awards: [String]

    var body: some View {
        if !awards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Chapter \(chapter) Crawl", systemImage: "trophy").font(.headline)
                ForEach(awards, id: \.self) { Text($0).font(.callout) }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
