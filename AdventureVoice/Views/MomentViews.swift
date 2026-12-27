import SwiftUI

/// "What is Mara really thinking?" A Confessional goes to the DM alone and is never shown to the table.
struct ConfessionalSheet: View {
    let character: String
    var earlier: [String] = []           // this chapter's confessionals from this player, oldest first
    @Binding var text: String            // kept outside: words that couldn't go wait here
    let send: (String) -> Bool           // false: it couldn't go, and the words stay on screen
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What \(character) is really thinking or feeling", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                    TurnLimitCounter(text: text)
                } footer: {
                    Text("Only the DM sees this. It colours \(character)'s scenes and arc without being said out loud.")
                }
                if !earlier.isEmpty {
                    Section("Told the DM this chapter") {
                        ForEach(earlier.indices, id: \.self) { i in Text(earlier[i]).foregroundStyle(.secondary) }
                    }
                }
            }
            .navigationTitle("Confessional")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { text = ""; dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tell the DM") { if send(text) { text = ""; dismiss() } }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || TypedText.isOverLimit(text))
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
            .font(.caption).foregroundStyle(.theme(.accent))
    }
}

/// Reactions to the DM's latest turn, when the host has the table-mood line on: each player's own drawn face for
/// the emoji at a table. A few per player count.
struct MoodRow: View {
    let mood: [String: [String]]
    let me: UUID?
    var names: [UUID: String] = [:]                      // for VoiceOver: whose reaction each one is
    var face: (String) -> FaceRecipe? = { _ in nil }     // a player's reaction face recipe, by player id
    let react: (String) -> Void

    private var shown: [(player: String, emoji: String)] {
        var out: [(player: String, emoji: String)] = []
        for player in mood.keys.sorted() {
            for e in (mood[player] ?? []).prefix(Crawl.moodPerPlayer) { out.append((player: player, emoji: e)) }
        }
        return out
    }

    var body: some View {
        let mine = me.flatMap { mood[$0.uuidString] } ?? []
        let items = Array(shown.enumerated())
        HStack(spacing: 6) {
            ForEach(items, id: \.offset) { item in
                ReactionFace(emoji: item.element.emoji, recipe: face(item.element.player), size: 26,
                             who: UUID(uuidString: item.element.player).flatMap { names[$0] })
            }
            Menu {
                ForEach(PartyChoice.quickReactions, id: \.self) { e in
                    ReactionMenuButton(emoji: e, recipe: me.flatMap { face($0.uuidString) }) { react(e) }
                }
            } label: {
                Image(systemName: "face.smiling").font(.callout)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(.theme(.quietText, 0.1), in: Capsule())
            }
            .disabled(me == nil || mine.count >= Crawl.moodPerPlayer)
            .accessibilityLabel("React to this turn")
            // Why the button greys out: a few reactions each per turn.
            if me != nil && !mine.isEmpty {
                Text("\(min(mine.count, Crawl.moodPerPlayer)) of \(Crawl.moodPerPlayer)").font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("\(mine.count) of \(Crawl.moodPerPlayer) reactions used")
            }
        }
    }
}

/// The end of a chapter: its cover, how many pictures and choices it has, the highlights of how the table played, the way
/// back into it, and on the host's phone the way on to the next.
struct ChapterEndCard: View {
    let chapter: Int
    var cover: URL? = nil
    var pictures = 0
    var choices = 0
    let highlights: [String]
    var lookBack: (() -> Void)? = nil
    /// Nil on a joined phone: the host begins a chapter.
    var begin: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Chapter \(chapter) is done").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if let cover {
                StoredImage(url: cover, description: "The chapter's cover").aspectRatio(16.0 / 9, contentMode: .fit)
            }
            if let counts = ChapterPages.counts(pictures: pictures, choices: choices) {
                Text(counts).font(.subheadline).foregroundStyle(.theme(.quietText))
            }
            if !highlights.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Highlights", systemImage: "trophy").font(.headline)
                    HighlightLines(lines: highlights)
                }
            }
            if let begin {
                ButtonRow {
                    if let lookBack { Button("Look back", action: lookBack).pill() }
                    Button("Begin Chapter \(chapter + 1)", action: begin).pill(prominent: true)
                }
            } else {
                if let lookBack { Button("Look back", action: lookBack).pill() }
                Text("Chapter \(chapter + 1) starts when the host begins it.").font(.subheadline).foregroundStyle(.theme(.quietText))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.theme(.accent, 0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// A few light awards from how the table played a chapter (Core/Crawl.swift).
struct HighlightLines: View {
    let lines: [String]

    var body: some View {
        ForEach(lines, id: \.self) { Text($0).font(.callout) }
    }
}

/// The row a new chapter starts with: a way back to the one before it.
struct PreviouslyRow: View {
    let chapter: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                FitLabel(long: "Previously: Chapter \(chapter)", short: "Chapter \(chapter)").font(.headline)
                Image(systemName: "chevron.right").font(.caption.bold())
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .oneLine()
        .foregroundStyle(.theme(.quietText))
    }
}

/// "Switch to Storybook?" A vote on changing the table style, with no clock.
struct StyleVoteCard: View {
    let style: TableStyle
    let vote: SkipVote
    let me: UUID?
    var canDecide = false              // the host can decide with the votes that are in
    let send: (Bool) -> Void
    var decide: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Switch the table style to \(style.label)?").font(.caption).bold()
            Text(style.explanation).font(.caption).foregroundStyle(.secondary)
            Text("\(vote.yes) yes, \(vote.no) no, \(vote.voters.count - vote.votes.count) still to vote").font(.caption).foregroundStyle(.secondary)
            ButtonRow {
                if let me, vote.voters.contains(me) {
                    let mine = vote.votes[me.uuidString]
                    Button(mine == true ? "Yes ✓" : "Yes") { send(true) }
                    Button(mine == false ? "No ✓" : "No") { send(false) }
                }
                if canDecide { Button(action: decide) { FitLabel.goOn(icon: false) } }
            }
            .pill()
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.theme(.quietText, 0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Picking a table style to propose to the table.
struct StylePicker: View {
    let current: TableStyle
    let propose: (TableStyle) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(TableStyle.allCases) { s in
                    Button { if s != current { propose(s) }; dismiss() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(s.label).font(.headline); if s == current { Image(systemName: "checkmark") } }
                            Text(s.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Table style")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}
