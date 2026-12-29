import SwiftUI

/// Whether this app can read a story, looked at once: when the story is opened.
@MainActor private final class StoryLook: ObservableObject {
    let state: LookFile.State
    init(_ s: StoryMeta) { state = StoryStore.shared.looksState(of: s) }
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
