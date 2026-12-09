import SwiftUI

/// Story so far on the host's phone (or in a story with one player): what the DM remembers that the players may
/// see, built by Core/StorySoFar.swift. Never anything from the DM Vault.
struct StorySoFarView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var correcting = false
    @State private var loreShown: PlayView.LoreLink?

    var body: some View {
        NavigationStack {
            StorySoFarList(page: session.storySoFar, table: session.party.isMultiplayer,
                           waiting: session.party.corrections, remove: { session.removeCorrection($0) },
                           apply: { session.applyNow(); dismiss() }, applyBlocked: session.applyNowBlocked,
                           links: session.worldLinks, openLore: { loreShown = PlayView.LoreLink(id: $0) }) { correcting = true }
                .navigationTitle("Story so far")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
        .window(item: $loreShown) { LoreSheet(session: session, id: $0.id) }
        .window(isPresented: $correcting) {
            StoryCorrectionSheet(table: session.party.isMultiplayer) {
                session.addCorrection($0, by: session.retoucher?.id ?? session.party.hostID)
            }
        }
    }
}

/// Story so far on a joined phone, from what the host's phone already sends it: the story notes (without the DM
/// Vault) and the world as this player's character knows it. A correction goes to the host's phone, which shows it
/// to the host, passes it to the DM, and shows it back here until it has gone.
struct GuestStorySoFarView: View {
    @ObservedObject var guest: TableGuest
    @Environment(\.dismiss) private var dismiss
    @State private var correcting = false
    @State private var loreShown: PlayView.LoreLink?

    var body: some View {
        let waiting = (guest.state?.corrections ?? []).map { StoryCorrection(text: $0) }
        NavigationStack {
            StorySoFarList(page: StorySoFar.page(notes: guest.notes, world: guest.world), table: true,
                           waiting: waiting, waitingTitle: "You told the DM",
                           emptyText: guest.notes.isEmpty ? "The host's phone hasn't sent the story so far yet." : nil,
                           links: WorldWire.nameLinks(guest.world), openLore: { loreShown = PlayView.LoreLink(id: $0) }) { correcting = true }
                .navigationTitle("Story so far")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
        .window(item: $loreShown) { GuestLoreView(guest: guest, open: $0.id) }
        .window(isPresented: $correcting) {
            StoryCorrectionSheet(table: true) { raw in
                guard let text = StorySoFar.cleanCorrection(raw) else { return }
                guest.send(.correct(text))
                guest.notice = "Sent. The host can see it, and the DM gets it with the next move."
            }
        }
    }
}

/// The page itself, the same on every phone. Plain rows in a list, so every line wraps at any text size.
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
            names("People you've met", page.people)
            names("Places", page.places)
            ForEach(page.others) { g in names(g.title, g.names) }
            lines("Still open", page.threads)
            if !waiting.isEmpty {
                Section {
                    ForEach(waiting) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.text)
                            if !c.name.isEmpty { Text(c.name).font(.caption).foregroundStyle(.secondary) }
                        }
                        .swipeActions {
                            if let remove { Button("Remove", role: .destructive) { remove(c.id) } }
                        }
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
        if remove != nil { t += " Swipe left on a note to take it back." }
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

    @ViewBuilder private func names(_ title: String, _ items: [StorySoFar.Name]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        linked(items[i].name).font(.headline)
                        if !items[i].about.isEmpty { linked(items[i].about) }
                        if items[i].claim { ClaimMark() }
                    }
                }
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
