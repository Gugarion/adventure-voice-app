import SwiftUI

/// Whether this app can read a story: looked at when the story is opened, and again once the PC has converted it.
@MainActor private final class StoryLook: ObservableObject {
    @Published private(set) var state: LookFile.State
    @Published private(set) var busy = false
    @Published private(set) var said: String?
    private let story: StoryMeta

    init(_ s: StoryMeta) {
        story = s
        state = StoryStore.shared.looksState(of: s)
        if state == .ready { LookHandover.dropOldFiles(in: StoryStore.shared.dir(s)) }
    }

    func convert(near service: URL?) async {
        guard TestBuild.isOn, state == .needsConverting, !busy else { return }
        busy = true
        said = nil
        said = await LookConversion.run(only: story.id, near: service).storyLine
        busy = false
        state = StoryStore.shared.looksState(of: story)
        guard state == .ready else { return }
        LookHandover.dropOldFiles(in: StoryStore.shared.dir(story))
        // The PC answers: the other stories and the universes needn't wait to be opened.
        Task { _ = await LookConversion.run(near: service) }
    }
}

/// Test copies only: older stories converted by the helper on the player's PC, one run at a time.
@MainActor enum LookConversion {
    private static var last: Task<LookHandover.Report, Never>?

    static func run(only: UUID? = nil, near service: URL?) async -> LookHandover.Report {
        let before = last
        let task = Task.detached(priority: .userInitiated) {
            _ = await before?.value
            return await LookHandover.run(.shared, only: only, fetch: { id in
                await PCHelper.get("convert/out", query: [URLQueryItem(name: "id", value: id.uuidString)], near: service)
            }, send: { data in
                await PCHelper.post("convert/in", json: data, near: service, timeout: 60)
            })
        }
        last = task
        return await task.value
    }
}

/// Opens a story, or says why this version of the app can't.
struct StoryDoor<Play: View>: View {
    private let story: StoryMeta
    private let play: () -> Play
    @EnvironmentObject private var s: AppSettings
    @StateObject private var look: StoryLook

    init(story: StoryMeta, @ViewBuilder play: @escaping () -> Play) {
        self.story = story
        self.play = play
        _look = StateObject(wrappedValue: StoryLook(story))
    }

    var body: some View {
        if look.state.isBlocked {
            let convert = { await look.convert(near: s.comfyBaseURL) }
            BlockedStoryView(title: story.title, state: look.state, busy: look.busy, said: look.said,
                             again: TestBuild.isOn && look.state == .needsConverting ? { Task { await convert() } } : nil)
                .task { await convert() }
        } else { play() }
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
                said = await LookConversion.run(near: service).line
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
        Text(said ?? "Only the descriptions of how characters look go to the helper on Your PC. An old story also does this when you open it.")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

struct BlockedStoryView: View {
    let title: String
    let state: LookFile.State
    var busy = false
    var said: String?
    var again: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title.bold()).foregroundStyle(.theme(.text)).accessibilityAddTraits(.isHeader)
                Text(state.reason("story") ?? "").foregroundStyle(.theme(.text))
                Text("Nothing in it is lost. You can still back it up or delete it from Home.").foregroundStyle(.theme(.quietText))
                if busy {
                    ProgressView("Converting it on your PC")
                } else if let again {
                    if let said { Text(said).foregroundStyle(.theme(.text)) }
                    Button("Convert on my PC", systemImage: "arrow.triangle.2.circlepath", action: again).pill()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.theme(.background))
        .navigationTitle("Can't open yet")
        .navigationBarTitleDisplayMode(.inline)
    }
}
