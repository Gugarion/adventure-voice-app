import SwiftUI

/// A new reference sheet next to the one in use, in a look's editor: the host keeps it (with the look updated to
/// match), fixes another detail on it, paints it again, or keeps the old one. Nothing changes until they choose.
struct SheetDraftSection: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    let draft: SheetDraft
    let current: String?
    var fixAnother: () -> Void

    var body: some View {
        let busy = session.fixingSheets.contains(entry.key) ? "Working out the fix..."
            : session.paintingSheets.contains(entry.key) ? (session.onPC && session.pcUnreachable ? PCReachRules.short : "\(session.painterAtStart) is painting the sheet...")
            : nil
        SheetCompareSection(name: entry.name, current: current.map { session.imageURL(file: $0) },
                            new: session.imageURL(file: draft.file), changes: draft.changes,
                            startLook: draft.look, lookUpdated: draft.look != draft.lookBefore, busy: busy,
                            keep: { session.acceptDraft(entry.key, look: $0) }, fixAnother: fixAnother,
                            again: { session.retryDraft(entry.key) }, discard: { session.discardDraft(entry.key) })
    }
}

/// The comparison itself, with plain values so the layout gallery can show it.
struct SheetCompareSection: View {
    let name: String
    let current: URL?
    let new: URL
    let changes: [String]
    let startLook: String
    let lookUpdated: Bool
    let busy: String?                   // what's happening while it's being painted again
    var keep: (String) -> Void
    var fixAnother: () -> Void
    var again: () -> Void
    var discard: () -> Void
    @State private var look = ""

    var body: some View {
        Section {
            if let current { compareRow("In use now", current) }
            compareRow("New", new)
            if !changes.isEmpty {
                Text("Asked: " + changes.joined(separator: "; ")).font(.caption)
            }
            if let busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(busy).font(.caption)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Look to save with it").font(.caption.bold())
                    TextField("Look", text: $look, axis: .vertical).lineLimit(2...8)
                    if lookUpdated {
                        Text("Updated to match the fix, so new scenes and repaints keep it.").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Button("Keep the new sheet", systemImage: "checkmark.circle") { keep(look) }
                Button("Fix another detail", systemImage: "wand.and.stars") { fixAnother() }
                Button("Paint it again", systemImage: "arrow.clockwise") { again() }
                Button("Keep the old one", systemImage: "xmark.circle", role: .destructive) { discard() }
            }
        } header: {
            Text("New sheet to compare")
        } footer: {
            Text("Tap a sheet to look closely. The one in use stays until you keep the new one; the one you don't keep is deleted.")
        }
        .onAppear { look = startLook }
        .onChange(of: startLook) { _, new in look = new }
    }

    private func compareRow(_ title: String, _ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold())
            StoredImage(url: url, fit: true, viewable: true, description: "\(title) reference sheet of \(name)")
                .frame(maxWidth: .infinity).frame(height: 200)
        }
    }
}

/// What's happening to a sheet in use: the asking model reading it, or the painter at work (or waiting for the PC).
struct SheetPaintingRow: View {
    @ObservedObject var session: GameSession
    let key: String

    var body: some View {
        HStack {
            ProgressView().controlSize(.small)
            Text(words).font(.caption)
        }
    }

    private var words: String {
        if session.fixingSheets.contains(key) { return "Working out the fix..." }
        if session.onPC && session.pcUnreachable { return PCReachRules.short }
        let again = PictureCheckRules.tryName(repaints: session.artJobs.first { $0.key == key }?.repaints)
        return "\(session.painterAtStart) is painting the sheet" + (again.map { " again (\($0))..." } ?? "...")
    }
}

/// A sheet that failed the picture check every time: what happened, and one more go.
struct SheetFailedRows: View {
    /// The look has an older sheet, which stays in use.
    let hasOlder: Bool
    var again: () -> Void

    var body: some View {
        Text(hasOlder ? "The new picture didn't come out right, so this one stays." : "This picture didn't come out right.")
            .font(.callout)
        Button("Paint again", systemImage: "paintbrush", action: again)
    }
}
