import SwiftUI

/// "Go back further": every restore point, newest first, with when it was and the move it came before.
struct RewindListView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var choice: RewindEntry?
    @State private var reason = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(session.rewindList.reversed()) { e in
                        Button { choice = e } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.label).lineLimit(2)
                                Text(e.created.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(!session.canUndo)
                    }
                } footer: {
                    Text("Goes back to just before that move. Everything after it is removed, and there's no redo. Pictures from those turns are kept until Free up space.")
                }
            }
            .overlay {
                if session.rewindList.isEmpty {
                    ContentUnavailableView("Nothing to go back to", systemImage: "clock.arrow.circlepath",
                                           description: Text("Each turn from now on can be undone."))
                }
            }
            .navigationTitle("Go back")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .alert("Go back to before this move?", isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }),
                   presenting: choice) { e in
                TextField("Why? (optional, helps the DM)", text: $reason)
                Button("Go back", role: .destructive) {
                    // Close this sheet first and step back once the alert and sheet have finished animating
                    // away: rebuilding the whole story mid-dismissal could leave the screen unresponsive.
                    let id = e.id, why = reason
                    reason = ""
                    dismiss()
                    PhoneStats.used(.rewind)
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        session.requestUndo(to: id, reason: why)
                    }
                }
                Button("Cancel", role: .cancel) { reason = "" }
            } message: { e in
                let later = session.rewindList.count - (session.rewindList.firstIndex(of: e) ?? 0) - 1
                Text("\u{201C}\(e.label)\u{201D}" + (later > 0 ? " and \(later) later turn\(later == 1 ? "" : "s") will be removed." : " will be removed."))
            }
        }
    }
}

/// A countdown to `ends`, or nothing once it has passed. Takes "now" once, so the range can't run backwards
/// (a range whose start is after its end closes the app).
struct CountdownText: View {
    var ends: Date

    var body: some View {
        let now = Date()
        if ends > now { Text(timerInterval: now...ends, countsDown: true) }
    }
}
