import SwiftUI

/// Whether this app can read a story, looked at once: when the story is opened.
@MainActor private final class StoryLook: ObservableObject {
    let state: LookFile.State
    init(_ s: StoryMeta) {
        state = StoryStore.shared.looksState(of: s)
        if state == .ready { LookHandover.dropOldFiles(in: StoryStore.shared.dir(s)) }
    }
}

/// Opens a story, or says why this version of the app can't.
struct StoryDoor<Play: View>: View {
    private let story: StoryMeta
    private let play: () -> Play
    @StateObject private var look: StoryLook

    init(story: StoryMeta, @ViewBuilder play: @escaping () -> Play) {
        self.story = story
        self.play = play
        _look = StateObject(wrappedValue: StoryLook(story))
    }

    var body: some View {
        if look.state.isBlocked { BlockedStoryView(title: story.title, state: look.state) } else { play() }
    }
}

/// Test copies only: sends the looks of older stories to the player's PC, and takes back what it has converted.
struct ConvertLooksButton: View {
    @EnvironmentObject private var s: AppSettings
    @State private var busy = false
    @State private var said: String?

    var body: some View {
        Button {
            busy = true
            said = nil
            let service = s.comfyBaseURL
            Task {
                let report = await Task.detached(priority: .userInitiated) {
                    await LookHandover.run(.shared, fetch: { id in
                        await PCHelper.get("convert/out", query: [URLQueryItem(name: "id", value: id.uuidString)], near: service)
                    }, send: { data in
                        await PCHelper.post("convert/in", json: data, near: service, timeout: 60)
                    })
                }.value
                said = report.line
                busy = false
            }
        } label: {
            HStack {
                Text("Convert old stories on my PC").multilineTextAlignment(.leading)
                Spacer()
                if busy { ProgressView() }
            }
        }
        .disabled(busy)
        Text(said ?? "Only the descriptions of how characters look go to the helper on Your PC. Press again later to take them back.")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

struct BlockedStoryView: View {
    let title: String
    let state: LookFile.State

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title.bold()).foregroundStyle(.theme(.text)).accessibilityAddTraits(.isHeader)
                Text(state.reason("story") ?? "").foregroundStyle(.theme(.text))
                Text("Nothing in it is lost. You can still back it up or delete it from Home.").foregroundStyle(.theme(.quietText))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.theme(.background))
        .navigationTitle("Can't open yet")
        .navigationBarTitleDisplayMode(.inline)
    }
}
