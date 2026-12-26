import SwiftUI

/// What's being painted, in order, with Cancel on each.
struct PaintQueueView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if session.artJobs.isEmpty { Text("Nothing is being painted.").foregroundStyle(.secondary) }
                if session.onPC && session.pcUnreachable && !session.artJobs.isEmpty {
                    Label(PCReachRules.long, systemImage: "wifi.exclamationmark").font(.callout)
                }
                ForEach(Array(session.artJobs.enumerated()), id: \.element.id) { i, job in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(job.key.flatMap { session.sheetName($0) }.map { "Reference sheet: \($0)" } ?? job.label)
                                .font(.callout).lineLimit(2)
                            Text(session.onPC && session.pcUnreachable ? "Waiting for your PC"
                                 : session.sheetsBeingChecked.contains(job.id) ? "Checking the picture"
                                 : i > 0 ? "Queued (\(GameSession.ordinal(i + 1)))"
                                 : PictureCheckRules.tryName(repaints: job.repaints).map { "Painting it again (\($0))" } ?? "Painting")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Cancel", role: .destructive) { session.cancelArt(job) }
                            .pill()
                    }
                }
            }
            .navigationTitle("Painting now")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
