import SwiftUI

/// What the stage shows for the part of the story being read. Plain values, so the layout gallery can show it too.
struct StageContent {
    struct Picture: Hashable {
        var url: URL
        var caption: String             // for VoiceOver: the public story text, never the painter's scene line
    }

    /// Someone who speaks in the part being read.
    struct Speaker: Identifiable {
        var id: String                  // their key
        var name: String
        var sheet: URL?
        var open: () -> Void            // their page
    }

    var picture: Picture?
    var title: String                   // on the title card, while the chapter has no picture yet
    var status: String?                 // what's being painted right now
    var actions = PictureActions()
    var speakers: [Speaker] = []        // only those this phone may know
    var openCodex: () -> Void = {}      // for the ones there's no room for
}

/// What can be done with a turn's picture, in the stage's menu and in the turn's own "..." menu.
struct PictureActions {
    var paint: (title: String, run: () -> Void)?
    var fromPC: (() -> Void)?
    /// A wide picture of a place with room for another view: keep it as one, everyone taken out (PlaceViews).
    var keepAsView: (() -> Void)?
    /// A new painting waits next to the one in use.
    var compare: (() -> Void)?

    /// What the menu shows, to tell whether it changed.
    var offers: [String] {
        [paint?.title, fromPC.map { _ in "pc" }, keepAsView.map { _ in "view" }, compare.map { _ in "compare" }].map { $0 ?? "" }
    }

    @MainActor @ViewBuilder var buttons: some View {
        if let compare { Button("Compare the new painting", systemImage: "square.on.square", action: compare) }
        if let paint { Button(paint.title, systemImage: "paintbrush", action: paint.run) }
        if let fromPC { Button("From my PC", systemImage: "desktopcomputer", action: fromPC) }
        if let keepAsView { Button("Keep as a view", systemImage: "binoculars", action: keepAsView) }
    }
}

/// The picture on top of the Play screen. It reaches up behind the status and navigation bars, blends into the page
/// below the way the theme likes (SceneStageRules.edge), and fades over when another part of the story is read.
struct SceneStageView: View {
    let content: StageContent
    let mode: SceneStageRules.Mode
    let width: CGFloat
    let height: CGFloat
    /// Pictures are decoded for the full stage, so typing never decodes one again.
    let fullHeight: CGFloat
    let bars: CGFloat
    /// A picture file that can't be read, so the caller can choose another.
    let failed: (PictureFile) -> Void

    /// The layout check finds the stage by these, and tells whether a picture is really drawn.
    static let pictureIdentifier = "storyStage.picture"
    static let cardIdentifier = "storyStage.card"

    @State private var shown: Shown?
    @AppStorage("smallPicture") private var small = false
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.windows) private var windows
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Shown {
        let file: PictureFile
        let image: UIImage
    }

    var body: some View {
        let request = self.request
        // An already decoded picture shows in the very first frame.
        let picture = shown ?? request.flatMap { r in PictureLoader.shared.cached(r).map { Shown(file: r.file, image: $0) } }
        ZStack {
            Rectangle().fill(.theme(.background))
            if request == nil {
                titleCard
            } else if let picture {
                Image(uiImage: picture.image).resizable().scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .id(picture.file)
                    .transition(.opacity)
            } else {
                Rectangle().fill(.theme(.card))
            }
            StageShade(bars: bars, edge: edge, height: height, soft: softEdge, fades: mode != .compact)
        }
        .frame(width: width, height: height)
        .modifier(StageEdge(edge: edge, bars: bars, soft: softEdge))
        .contentShape(Rectangle())
        .onTapGesture { openWhole() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.picture?.caption ?? content.title)
        .accessibilityAddTraits(content.picture == nil ? [] : [.isButton, .isImage])
        .accessibilityHint(content.picture == nil ? "" : "Opens the picture full screen")
        .accessibilityIdentifier(request != nil && picture != nil ? Self.pictureIdentifier : Self.cardIdentifier)
        .overlay(alignment: .bottom) { controls }
        .task(id: request) { await load(request) }
    }

    // MARK: The picture

    private var request: PictureRequest? {
        guard let url = content.picture?.url, let file = PictureLoader.shared.file(at: url),
              let size = PictureSizeRules.decodeSize(file: file.size, width: width, height: fullHeight,
                                                     scale: displayScale, fill: true) else { return nil }
        return PictureRequest(file: file, decode: size)
    }

    /// The new picture is decoded first and faded in after, so the stage never goes blank between two.
    private func load(_ request: PictureRequest?) async {
        guard let request else { shown = nil; return }
        guard shown?.file != request.file else { return }
        let first = shown == nil
        var image = await PictureLoader.shared.load(request)
        if image == nil {                              // one more try: memory may have been short for a moment
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            image = await PictureLoader.shared.load(request)
        }
        guard !Task.isCancelled else { return }
        guard let image else { failed(request.file); return }
        withAnimation(first || reduceMotion ? nil : .easeInOut(duration: SceneStageRules.crossFade)) {
            shown = Shown(file: request.file, image: image)
        }
    }

    private func openWhole() {
        // The viewer zooms, so it gets the whole file, not the copy decoded for the stage.
        guard let url = content.picture?.url, let whole = UIImage(contentsOfFile: url.path) else { return }
        windows.show { PictureViewer(image: whole) }
    }

    // MARK: Without a picture

    private var titleCard: some View {
        ZStack {
            Rectangle().fill(.theme(.card))
            VStack(spacing: 8) {
                ThemeEmblem(size: mode == .full ? 44 : 24)
                if mode == .full { Text(content.title).font(.title2.bold()).foregroundStyle(.theme(.text)) }
            }
            .padding(.top, bars)
        }
    }

    // MARK: Blending in

    private var edge: SceneStageRules.Edge { SceneStageRules.edge(theme.type) }

    /// The last points of a soft edge let the text show through as it scrolls under.
    private var softEdge: CGFloat { mode == .full ? 24 : 10 }

    // MARK: Its buttons

    /// On the full stage only: a small one has no room for them.
    private var speakers: [StageContent.Speaker] { mode == .full ? content.speakers : [] }
    private static let mostFaces = 4

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !speakers.isEmpty { news }
            HStack(alignment: .bottom, spacing: 0) {
                if speakers.isEmpty { news } else { faces }
                Spacer(minLength: 8)
                menu
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .frame(width: width)
    }

    private var faces: some View {
        HStack(spacing: 4) {
            ForEach(speakers.prefix(Self.mostFaces)) { s in
                Button(action: s.open) {
                    SpeakerFace(name: s.name, sheet: s.sheet)
                        .background(.theme(.background), in: Circle())
                        .padding(2)
                        .background(.theme(.background, 0.85), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.name)
                .accessibilityHint("Opens the Codex")          // at their page, when they have one
                .accessibilityIdentifier("stageFace")
            }
            if speakers.count > Self.mostFaces {
                Button(action: content.openCodex) {
                    Text("+\(speakers.count - Self.mostFaces)").font(.system(size: 15, weight: .semibold)).foregroundStyle(.theme(.text))
                        .frame(width: 44, height: 44)
                        .background(.theme(.background, 0.85), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(speakers.count - Self.mostFaces) more speaking")
                .accessibilityHint("Opens the Codex")
                .accessibilityIdentifier("stageFace")
            }
        }
    }

    /// What's being painted, or a new painting to look at.
    @ViewBuilder private var news: some View {
        if let status = content.status {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(status).font(.caption)
            }
            .stageChip()
        } else if let compare = content.actions.compare {
            Button(action: compare) { Label("New painting ready", systemImage: "square.on.square").font(.caption.bold()).stageChip() }
                .buttonStyle(.plain)
        }
    }

    private var menu: some View {
        Menu {
            if content.picture != nil {
                Button("See the whole picture", systemImage: "arrow.up.left.and.arrow.down.right") { openWhole() }
            }
            content.actions.buttons
            Toggle("Small picture", systemImage: "rectangle.compress.vertical", isOn: $small)
        } label: {
            Image(systemName: "photo").font(.system(size: 16)).foregroundStyle(.theme(.text))
                .frame(width: 36, height: 36)
                .background(.theme(.background, 0.85), in: Circle())
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Picture options")
    }
}

/// For masks, which use only how solid a colour is.
private func ink(_ solid: Double) -> Color { Color.black.opacity(solid) }    // any theme: a mask draws no colour

private extension View {
    /// Words on the picture, on a plate of the page's colour.
    func stageChip() -> some View {
        oneLine()
            .foregroundStyle(.theme(.text))
            .padding(.horizontal, 12).frame(minHeight: 36)
            .background(.theme(.background, 0.85), in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// The theme's emblem, where there's no picture yet.
struct ThemeEmblem: View {
    let size: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: name).font(.system(size: size)).foregroundStyle(.theme(.accent)).accessibilityHidden(true)
    }

    private var name: String {
        switch theme.type {
        case .standard: return "book.closed"
        case .storybook: return "book"
        case .rounded: return "sparkles"
        case .terminal: return "terminal"
        }
    }
}

/// What lies over a large picture, on the play screen and on Home: a shade that keeps the bar's title and buttons
/// readable, and the picture turning into the page.
struct StageShade: View {
    let bars: CGFloat
    let edge: SceneStageRules.Edge
    let height: CGFloat
    let soft: CGFloat
    var fades = true

    var body: some View {
        ZStack {
            if bars > 0 { barShade }
            if fades, edge != .hardLine { pageFade }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var barShade: some View {
        Rectangle().fill(.theme(.background)).mask {
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: ink(0.9), location: 0), .init(color: ink(0.7), location: 0.75),
                                       .init(color: ink(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: bars + 20)
                Spacer(minLength: 0)
            }
        }
    }

    private var pageFade: some View {
        let from: CGFloat = edge == .longFade ? 0.55 : 0.78
        let solid = min(1, max(from, (height - soft) / max(height, 1)))
        return Rectangle().fill(.theme(.background)).mask {
            LinearGradient(stops: [.init(color: ink(0), location: from), .init(color: ink(1), location: solid),
                                   .init(color: ink(1), location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// How a large picture's lower edge ends, by the theme's type.
struct StageEdge: ViewModifier {
    let edge: SceneStageRules.Edge
    let bars: CGFloat
    let soft: CGFloat

    func body(content: Content) -> some View {
        switch edge {
        case .longFade:
            content.mask { fading }
        case .framedFade:
            content
                .overlay {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(.theme(.text, 0.3), lineWidth: 1)
                        .padding(.horizontal, 8).padding(.top, bars).padding(.bottom, soft)
                }
                .mask { fading }
        case .roundedFade:
            content.clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 24, bottomTrailingRadius: 24))
        case .hardLine:
            content.overlay(alignment: .bottom) { Rectangle().fill(.theme(.accent)).frame(height: 1) }
        }
    }

    private var fading: some View {
        VStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [ink(1), ink(0)], startPoint: .top, endPoint: .bottom).frame(height: soft)
        }
    }
}
