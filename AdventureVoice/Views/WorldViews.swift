import SwiftUI

// The host's World screen: the story's world as the host may see it (WorldRules.view for .host), with a look-up,
// Open world for the table, and each hidden entry listed only as there, which the host can choose to see.

/// One entry in a list: its name, what this person knows of it, and a mark when it's still a player's claim.
struct WorldRow: View {
    let name: String
    let text: String
    var claim = false
    var unlocked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline)
            if !text.isEmpty { Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if claim { ClaimMark() }
            if unlocked { Label("Spoiler: you chose to see this", systemImage: "eye").font(.caption2).foregroundStyle(.theme(.accent)) }
        }
    }
}

/// Said by a player, not confirmed by the story yet.
struct ClaimMark: View {
    var body: some View {
        Label("Not confirmed by the story yet", systemImage: "questionmark.circle").font(.caption2).foregroundStyle(.secondary)
    }
}

/// The list itself, from plain data, so the layout gallery can show it without a story.
struct WorldList: View {
    let seen: [WorldRules.Seen]
    let hidden: [WorldEntry]
    let unlocked: Set<String>
    let openWorld: Bool
    let setOpenWorld: (Bool) -> Void
    let reveal: (WorldEntry) -> Void
    var lookUp: AnyView? = nil
    var card: (String) -> AnyView = { _ in AnyView(EmptyView()) }

    var body: some View {
        List {
            if let lookUp { lookUp }
            Section {
                Toggle("Open world", isOn: Binding(get: { openWorld }, set: setOpenWorld))
            } footer: {
                Text("On: everyone at the table sees what can be learned about every entry, not only what their own character knows. The DM's secrets stay hidden either way.")
            }
            Section {
                if seen.isEmpty {
                    Text("No lore yet. The DM adds names and places here as you meet them.").foregroundStyle(.secondary)
                }
                ForEach(seen, id: \.id) { s in
                    NavigationLink { card(s.id) } label: {
                        WorldRow(name: s.name, text: s.text, claim: s.claim, unlocked: unlocked.contains(s.id))
                    }
                }
            } header: {
                Text("What you know")
            }
            if !hidden.isEmpty {
                Section {
                    ForEach(hidden, id: \.id) { e in
                        Button { reveal(e) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.revealed ? e.name : "Hidden entry").foregroundStyle(.primary)
                                Label("Reveal to me (spoiler)", systemImage: "eye").font(.caption).oneLine()
                            }
                        }
                    }
                } header: {
                    Text("Hidden from you")
                } footer: {
                    Text("Things your character hasn't learned. Revealing one shows you everything the DM knows about it, on this phone only.")
                }
            }
        }
    }
}

/// The host's World screen, a tab of the Story guide.
struct WorldListView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windows) private var windows
    @State private var search = ""
    @State private var lookingUp = false
    @State private var lookupAnswer: String?

    var body: some View {
        NavigationStack {
            WorldList(seen: filtered, hidden: session.hiddenFromHost, unlocked: session.worldSpoilers,
                      openWorld: session.openWorld, setOpenWorld: { session.setOpenWorld($0) }, reveal: ask,
                      lookUp: AnyView(lookUpSection), card: { AnyView(WorldCardView(session: session, id: $0)) })
                .navigationTitle("World")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }

    private var lookUpSection: some View {
        Section {
            HStack {
                TextField("Look up a name or term", text: $search)
                    .autocorrectionDisabled()
                    .onSubmit(lookUp)
                if lookingUp { ProgressView() }
                else {
                    Button("Look up", action: lookUp)
                        .disabled(search.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let lookupAnswer { Text(lookupAnswer).font(.callout) }
        } footer: {
            Text("The DM explains it from what you've seen, and adds it here. Names in the story with a dotted underline open their entry.")
        }
    }

    private var filtered: [WorldRules.Seen] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let all = session.hostWorldView.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !q.isEmpty else { return all }
        let aliases = Dictionary(session.world.entries.map { ($0.id, $0.aliases) }, uniquingKeysWith: { a, _ in a })
        return all.filter { s in
            ([s.name] + (aliases[s.id] ?? [])).contains { $0.localizedCaseInsensitiveContains(q) } || s.text.localizedCaseInsensitiveContains(q)
        }
    }

    private func ask(_ e: WorldEntry) {
        windows.ask(Question(
            title: "Reveal this to you?",
            message: "You'll see everything the DM knows about it, secrets included. This can spoil the story for you. Nobody else sees it.",
            choices: [Question.Choice(title: "Reveal to me", role: .destructive) { session.revealToHost(e.id) }, .cancel()],
            alert: true))
    }

    private func lookUp() {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !lookingUp else { return }
        lookingUp = true
        lookupAnswer = nil
        Task {
            do { lookupAnswer = try await session.askDM("", term: term) }
            catch { lookupAnswer = error.localizedDescription }
            lookingUp = false
        }
    }
}

/// One entry as the host may see it: what's known, its picture (painted on request), and, for an entry they
/// chose to reveal, what only the DM knows.
struct WorldCardView: View {
    @ObservedObject var session: GameSession
    let id: String
    @Environment(\.windows) private var windows

    var body: some View {
        if let s = session.hostWorldView.first(where: { $0.id == id }), let e = session.world.entry(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let url = session.worldPictureURL(id), FileManager.default.fileExists(atPath: url.path) {
                        StoredImage(url: url, fit: true, viewable: true).frame(height: 260)
                    }
                    if s.claim { ClaimMark() }
                    if !s.text.isEmpty { Text(s.text) }
                    if DMDescribe.isThin(s.text) { describeRow(e) }
                    if !e.aliases.isEmpty {
                        Text("Also called " + e.aliases.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                    if let secret = s.secret, !secret.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Only the DM knows").font(.headline)
                            Text(secret)
                        }
                        Button("Hide this again", systemImage: "eye.slash") { session.hideFromHost(id) }
                            .pill()
                    }
                    if session.lorePainting.contains(id) {
                        HStack { ProgressView().controlSize(.small); Text("Painting...").font(.caption) }
                    } else if session.canPaintLore {
                        Button(e.picture == nil ? "Paint it" : "Paint again", systemImage: "paintbrush") {
                            if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
                            session.paintLore(id)
                        }
                            .pill()
                    }
                    NavigationLink {
                        AskDMView(session: session, request: AskRequest(question: "Tell me more about \(s.name)."))
                    } label: {
                        Label("Ask the DM about this", systemImage: "questionmark.bubble")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(s.name)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            Text("This entry is hidden from you.").foregroundStyle(.secondary)
        }
    }
}

extension WorldCardView {
    /// Nothing (or only a few words) is known about this entry yet: the DM can describe it with the next turn.
    /// The real DM writes it, since what the players learn is story and only it knows the secrets to stay true to.
    @ViewBuilder func describeRow(_ e: WorldEntry) -> some View {
        if session.describeAsked(e.id) {
            Label("The DM describes it with the next move.", systemImage: "sparkles")
                .font(.caption).foregroundStyle(.secondary)
            if session.applyNowBlocked == nil {
                Button("Apply now", systemImage: "paperplane") { session.applyNow() }
                    .pill()
            }
        } else {
            Button("Ask the DM to describe it", systemImage: "sparkles") { session.askDMToDescribe(e.id) }
                .pill()
        }
    }
}

/// A world entry opened from a name in the story.
struct LoreSheet: View {
    @ObservedObject var session: GameSession
    let id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WorldCardView(session: session, id: id)
                .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
