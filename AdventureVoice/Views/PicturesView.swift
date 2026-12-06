import SwiftUI

/// One place for a story's pictures: the timeline of kept pictures, the looks they're painted from (characters,
/// places and the art style), and what's painting now. Paint stays under each turn.
struct PicturesView: View {
    enum Tab: Hashable, Identifiable {
        case timeline, looks, painting
        var id: Self { self }
    }

    @ObservedObject var session: GameSession
    @State var tab: Tab

    var body: some View {
        TabView(selection: $tab) {
            MemoriesView(session: session)
                .tabItem { Label("Timeline", systemImage: "photo.stack") }.tag(Tab.timeline)
            VisualGuideView(session: session)
                .tabItem { Label("Looks", systemImage: "paintpalette") }.tag(Tab.looks)
            PaintQueueView(session: session)
                .tabItem { Label("Painting now", systemImage: "paintbrush") }
                .badge(session.artJobs.count)
                .tag(Tab.painting)
        }
    }
}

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
                            Text(job.key.flatMap { session.visualGuide.entry($0)?.name }.map { "Reference sheet: \($0)" } ?? job.label)
                                .font(.callout).lineLimit(2)
                            Text(session.onPC && session.pcUnreachable ? "Waiting for your PC"
                                 : i == 0 ? "Painting" : "Queued (\(GameSession.ordinal(i + 1)))")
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
