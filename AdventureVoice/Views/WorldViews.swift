import SwiftUI

// A world entry's row in the Codex's lists (CodexViews.swift). Each opens its name's page (NamePageViews.swift).
// (Open world is in Table rules.)

/// One entry in a list: its name, what this person knows of it, and a mark when it's still a player's claim.
struct WorldRow: View {
    let name: String
    let text: String
    var claim = false
    var unlocked = false
    var status: String? = nil      // "Dead" or "Gone", as far as this person knows

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline)
            if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            if !text.isEmpty { Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if claim { ClaimMark() }
            if unlocked { Label("Spoiler: you chose to see this", systemImage: "eye").labelStyle(.snug).font(.caption2).foregroundStyle(.theme(.accent)) }
        }
    }
}

/// Said by a player, not confirmed by the story yet.
struct ClaimMark: View {
    var body: some View {
        Label("Not confirmed by the story yet", systemImage: "questionmark.circle").labelStyle(.snug).font(.caption2).foregroundStyle(.secondary)
    }
}
