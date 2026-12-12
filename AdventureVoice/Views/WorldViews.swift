import SwiftUI

// A world entry as the host may see it (WorldRules.view for .host), and its rows. The lists are in the Codex
// (CodexViews.swift). (Open world is in Table rules.)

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
