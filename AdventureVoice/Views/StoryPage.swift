import SwiftUI

/// The story's page: the scene stage on top (SceneStageView) and the story scrolling away under it. The caller brings
/// the scroll view, with its rows marked by `stageRow` and all of them by `storyEnds`; this decides where its text
/// starts and tells the stage which part is being read.
struct StoryPage<Page: View, Floating: View>: View {
    let sections: [SceneStageRules.Section]
    /// The stage with nobody typing. It sets where the text starts, so the keyboard moves no line.
    let resting: SceneStageRules.Mode
    let typing: Bool
    let atBottom: Bool
    /// What the stage shows while a section is being read. The set holds the picture files that turned out not to
    /// be readable: a turn with only one of those has no picture.
    let stage: (SceneStageRules.Section?, Set<PictureFile>) -> StageContent
    @ViewBuilder let page: () -> Page
    /// Cards that must be seen at once, just under the stage: a phone asking to join, a redraw offer.
    @ViewBuilder let floating: () -> Floating

    /// Plain state on purpose: only the stage watches it, so reading on never redraws the story.
    @State private var model = StageModel()
    @State private var textArea: CGFloat = 0           // the page's height while nobody types
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let bars = geo.safeAreaInsets.top
            let mode = SceneStageRules.mode(resting: resting, typing: typing)
            let now = height(mode, geo)
            let start = max(0, height(resting, geo) - bars)
            let area = textArea > 0 ? textArea : geo.size.height
            page()
                // An inset, not padding: scrolling to a turn's top then stops below the stage.
                .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: start).allowsHitTesting(false) }
                .environment(\.stageReading, StageReading(model: model, line: start + SceneStageRules.readingLine * max(0, area - start)))
                .environment(\.storyWindow, StoryWindow(top: start, bottom: geo.size.height))
                .coordinateSpace(name: StageReading.space)
                .overlay(alignment: .top) {
                    if resting != .none {
                        StageHost(model: model, sections: sections, content: stage, mode: mode,
                                  width: geo.size.width, height: now, fullHeight: height(.full, geo), bars: bars)
                            .offset(y: -bars)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: now)
                    }
                }
                .overlay(alignment: .top) {
                    VStack(spacing: 8) { floating() }.padding(.top, max(0, now - bars))
                }
                .onChange(of: geo.size.height, initial: true) { _, h in if !typing || textArea == 0 { textArea = h } }
                .toolbarBackground(resting == .none ? .automatic : .hidden, for: .navigationBar)
        }
        .onChange(of: sections, initial: true) { _, s in model.set(sections: s) }
        .onChange(of: atBottom, initial: true) { _, b in model.set(atBottom: b) }
    }

    /// The app is portrait only, so the screen's own height is used: the page's shrinks for the keyboard.
    private func height(_ mode: SceneStageRules.Mode, _ geo: GeometryProxy) -> CGFloat {
        SceneStageRules.height(mode, width: geo.size.width, screen: UIScreen.main.bounds.height, bars: geo.safeAreaInsets.top)
    }
}

/// Which part of the story is being read, settled for a moment so a fling doesn't flash through pictures.
@MainActor
final class StageModel: ObservableObject {
    @Published private(set) var section: SceneStageRules.Section?
    private var sections: [SceneStageRules.Section] = []
    private var reports: [Int: SceneStageRules.Side] = [:]
    private var atTop = false
    private var atBottom = true
    private var settling: Task<Void, Never>?

    func set(sections new: [SceneStageRules.Section]) {
        sections = new
        let rows = Set(new.flatMap(\.rows))
        reports = reports.filter { rows.contains($0.key) }
        if let section, new.contains(where: { $0.id == section.id }) {
            settle()
        } else {
            settling?.cancel()
            choose()                                   // the part being read was undone, or nothing was chosen yet
        }
    }

    func set(atBottom b: Bool) {
        atBottom = b
        settle()
    }

    func set(atTop t: Bool) {
        guard t != atTop else { return }
        atTop = t
        settle()
    }

    func report(_ side: SceneStageRules.Side, row: Int) {
        let next = SceneStageRules.report(side, row: row, in: reports)
        guard next != reports else { return }
        reports = next
        settle()
    }

    private func settle() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(SceneStageRules.settle))
            guard !Task.isCancelled else { return }
            self?.choose()
        }
    }

    private func choose() {
        let now = SceneStageRules.current(sections, reports: reports, atTop: atTop, atBottom: atBottom)
        if now != section { section = now }
    }
}

/// The only view that watches the model.
private struct StageHost: View {
    @ObservedObject var model: StageModel
    let sections: [SceneStageRules.Section]
    let content: (SceneStageRules.Section?, Set<PictureFile>) -> StageContent
    let mode: SceneStageRules.Mode
    let width, height, fullHeight, bars: CGFloat
    @State private var faulty: Set<PictureFile> = []

    var body: some View {
        // An undone part is gone from `sections` before the model hears of it.
        let section = sections.first { $0.id == model.section?.id } ?? sections.last
        SceneStageView(content: content(section, faulty), mode: mode, width: width, height: height, fullHeight: fullHeight, bars: bars,
                       failed: { faulty.insert($0) })
    }
}

// MARK: Rows

/// What a row needs to report where it is.
struct StageReading: Equatable {
    static let space = "storyPage"
    let model: StageModel
    let line: Double

    static func == (a: StageReading, b: StageReading) -> Bool { a.model === b.model && a.line == b.line }
}

private struct StageReadingKey: EnvironmentKey { static let defaultValue: StageReading? = nil }

/// Where the story shows between the stage and the controls, from the page's top. The keyboard moves its bottom, so
/// it's kept apart from what every row reads.
struct StoryWindow: Equatable {
    var top: Double, bottom: Double
}

private struct StoryWindowKey: EnvironmentKey { static let defaultValue = StoryWindow(top: 0, bottom: 0) }

extension EnvironmentValues {
    var storyWindow: StoryWindow {
        get { self[StoryWindowKey.self] }
        set { self[StoryWindowKey.self] = newValue }
    }
    var stageReading: StageReading? {
        get { self[StageReadingKey.self] }
        set { self[StageReadingKey.self] = newValue }
    }
}

extension View {
    /// Marks a row of the story, so the stage knows when it's being read.
    func stageRow(_ id: Int) -> some View { modifier(StageRow(id: id)) }

    /// For the whole story inside its scroll view: keeps `atBottom`, and tells the stage when the story is at its top.
    /// `keepsUp` is whether the reader was at the end and hasn't moved: then what comes next is followed.
    /// `left` runs when the end goes out of view.
    ///
    /// The rows go in a plain VStack. A LazyVStack guesses the height of rows off screen, and scrolling back up to a
    /// long turn made it correct its guesses forever, which froze the screen.
    func storyEnds(atBottom: Binding<Bool>, keepsUp: Binding<Bool> = .constant(true), left: @escaping () -> Void = {}) -> some View {
        modifier(StoryEnds(atBottom: atBottom, keepsUp: keepsUp, left: left))
    }
}

private struct StoryEnds: ViewModifier {
    @Binding var atBottom: Bool
    @Binding var keepsUp: Bool
    let left: () -> Void
    @Environment(\.stageReading) private var reading
    @Environment(\.storyWindow) private var window
    @State private var rest = Rest()

    /// Where the story's top was when its end was last in view. A class, so scrolling redraws nothing.
    private final class Rest { var top: Double? }
    private struct Place: Equatable { var ends: SceneStageRules.Ends, top: Double }

    func body(content: Content) -> some View {
        let window = window
        content.onGeometryChange(for: Place.self) { geo in
            let story = geo.frame(in: .named(StageReading.space))
            return Place(ends: SceneStageRules.ends(storyTop: story.minY, storyBottom: story.maxY, top: window.top, bottom: window.bottom),
                         top: story.minY)
        } action: { now in
            reading?.model.set(atTop: now.ends.top)
            if now.ends.bottom { rest.top = now.top }
            let stays = SceneStageRules.staysAtBottom(was: keepsUp, reached: now.ends.bottom, storyTop: now.top, rest: rest.top)
            if stays != keepsUp { keepsUp = stays }
            guard now.ends.bottom != atBottom else { return }
            atBottom = now.ends.bottom
            if !now.ends.bottom { left() }
        }
    }
}

private struct StageRow: ViewModifier {
    let id: Int
    @Environment(\.stageReading) private var reading

    func body(content: Content) -> some View {
        let line = reading?.line ?? 0
        content
            .onGeometryChange(for: SceneStageRules.Side.self) { geo in
                SceneStageRules.side(rowTop: geo.frame(in: .named(StageReading.space)).minY, line: line)
            } action: { now in
                reading?.model.report(now, row: id)
            }
    }
}
