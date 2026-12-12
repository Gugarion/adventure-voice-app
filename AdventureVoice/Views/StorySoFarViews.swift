import SwiftUI

/// Story so far, the Codex's first page, the same on every phone: what the DM remembers that the players may see,
/// built by Core/StorySoFar.swift, never anything from the DM Vault. Plain rows in a list, so every line wraps at
/// any text size. The Codex (CodexViews.swift) opens it on the host's phone and on joined ones.
struct StorySoFarList: View {
    let page: StorySoFar.Page
    let table: Bool
    var waiting: [StoryCorrection] = []
    var waitingTitle = "Waiting to go to the DM"
    var remove: ((UUID) -> Void)? = nil
    /// The host's (or solo player's) Apply now: everything waiting goes to the DM at once. Nil on joined phones.
    var apply: (() -> Void)? = nil
    var applyBlocked: String? = nil         // why Apply now can't be used right now
    var emptyText: String? = nil
    /// World names this phone may open, linked where the page mentions them, and what opens one.
    var links: [NameLink] = []
    var openLore: ((String) -> Void)? = nil
    let correct: () -> Void

    var body: some View {
        List {
            if page.isEmpty {
                Section {
                    Text(emptyText ?? "Nothing here yet. It fills in as the story goes.").foregroundStyle(.secondary)
                }
            }
            lines("About this story", page.about)
            if !page.chapters.isEmpty {
                Section("What has happened") {
                    ForEach(page.chapters.indices, id: \.self) { i in
                        let recap = page.chapters[i]
                        VStack(alignment: .leading, spacing: 4) {
                            if let n = recap.chapter { Text("Chapter \(n)").font(.headline) }
                            ForEach(recap.lines.indices, id: \.self) { j in linked(recap.lines[j]) }
                        }
                    }
                }
            }
            lines("Where things stand", page.now)
            lines("Still open", page.threads)
            if !waiting.isEmpty {
                Section {
                    ForEach(waiting) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.text)
                            if !c.name.isEmpty { Text(c.name).font(.caption).foregroundStyle(.secondary) }
                        }
                        .rowActions("this correction", remove.map { remove in
                            [.remove(ask: "Remove this correction?", message: "It won't go to the DM.") { remove(c.id) }]
                        } ?? [])
                    }
                    if let apply {
                        Button(action: apply) {
                            Label("Apply now", systemImage: "paperplane").oneLine()
                        }
                        .disabled(applyBlocked != nil)
                    }
                } header: {
                    Text(waitingTitle)
                } footer: {
                    Text(waitingFooter)
                }
            }
            Section {
                Button(action: correct) {
                    Label("That's not right", systemImage: "exclamationmark.bubble").oneLine()
                }
            } footer: {
                Text(table ? "Something wrong or forgotten? Tell the DM. It goes with the next move, and the host can see it."
                           : "Something wrong or forgotten? Tell the DM. It goes with the next move.")
            }
            Section {} footer: {
                Text("Only what your characters know. The DM's secret plans are never shown here.")
            }
        }
        // A world name on the page opens its card.
        .environment(\.openURL, OpenURLAction { url in
            guard let id = GameSession.loreID(url), let openLore else { return .systemAction }
            openLore(id)
            return .handled
        })
    }

    /// When the waiting notes go, said plainly.
    private var waitingFooter: String {
        guard apply != nil else { return "Goes to the DM with the next move, or sooner if the host sends it." }
        var t = "Goes to the DM with the next move, or tap Apply now to send everything waiting at once. The options change only if they need to."
        if let applyBlocked { t += "\n" + applyBlocked }
        return t
    }

    /// A line with the world names in it linked to their cards (the first mention of each).
    private func linked(_ text: String) -> Text {
        Text(GameSession.linked(text, links: openLore == nil ? [] : links))
    }

    @ViewBuilder private func lines(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items.indices, id: \.self) { i in linked(items[i]) }
            }
        }
    }
}

/// "That's not right": a short note for the DM on what the story got wrong or forgot.
struct StoryCorrectionSheet: View {
    let table: Bool
    let send: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What's wrong or missing?", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .onChange(of: text) { _, new in
                            if new.count > StorySoFar.maxCorrectionLength { text = String(new.prefix(StorySoFar.maxCorrectionLength)) }
                        }
                } footer: {
                    Text("For example: \u{201C}Kit still has the lantern. She never gave it away.\u{201D} "
                         + (table ? "The DM gets it with the next move, and the host can see it." : "The DM gets it with the next move."))
                }
            }
            .navigationTitle("That's not right")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { send(text); dismiss() }
                        .disabled(StorySoFar.cleanCorrection(text) == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
