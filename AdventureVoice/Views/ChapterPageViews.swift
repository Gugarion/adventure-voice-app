import SwiftUI

// A chapter's page and the pages of its pictures (Core/ChapterPages.swift says what's on them). The views take plain
// values, so the Codex, Home and the layout gallery show the same ones; the two at the end read a chapter for them.

/// A chapter in the Codex's contents: its cover, small, beside its number and how many pictures it has.
struct ChapterRow: View {
    let row: ChapterPages.Row
    let cover: URL?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            // Decoration: the words beside it say it all.
            CoverPicture(url: cover, corner: 8).frame(width: 72, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Chapter \(row.number)")
                if let about = row.about { Text(about).font(.caption).foregroundStyle(.theme(.quietText)) }
            }
        }
    }
}

/// A chapter's page: its cover, what happened, its pictures in story order, the choices made and the highlights.
struct ChapterPageView: View {
    let page: ChapterPages.Page
    /// Whether its words, choices and highlights have been read. Until then an empty page doesn't say so.
    var complete = true
    /// Under the pictures: that there are more than this phone has.
    var more: String? = nil
    let picture: (String) -> URL
    var links: [NameLink] = []
    /// Opens a picture's page.
    let open: (ChapterPages.Turn) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let cover = page.cover { coverPicture(cover) }
                if !page.happened.isEmpty { happened }
                if !page.scenes.isEmpty { pictures }
                if let more { Text(more).foregroundStyle(.theme(.quietText)) }
                if !page.choices.isEmpty { choices }
                if !page.highlights.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        title("Highlights")
                        HighlightLines(lines: page.highlights).foregroundStyle(.theme(.text))
                    }
                }
                if page.isEmpty && complete && more == nil {
                    Text(page.now ? "Its pictures show here as they're painted." : "Nothing was kept for this chapter.")
                        .foregroundStyle(.theme(.quietText))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.theme(.background))
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func coverPicture(_ file: String) -> some View {
        let scene = page.scenes.first { $0.file == file }
        Button { if let scene { open(scene.turn) } } label: {
            StoredImage(url: picture(file), description: "The chapter's cover").aspectRatio(16.0 / 9, contentMode: .fit)
        }
        .buttonStyle(.plain)
    }

    private var happened: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("What happened")
            ForEach(Array(page.happened.enumerated()), id: \.offset) { _, line in
                Text(GameSession.linked(line, links: links)).foregroundStyle(.theme(.text))
            }
        }
    }

    private var pictures: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Pictures", count: page.scenes.count)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize >= .xxxLarge ? 1 : 3), spacing: 8) {
                ForEach(Array(page.scenes.enumerated()), id: \.element.id) { i, scene in
                    Button { open(scene.turn) } label: {
                        StoredImage(url: picture(scene.file),
                                    description: ["Picture \(i + 1)", scene.caption].compactMap { $0 }.joined(separator: ". "), corner: 8)
                            .aspectRatio(textSize >= .xxxLarge ? 16.0 / 9 : 4.0 / 3, contentMode: .fit)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var choices: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            title("Choices", count: page.choices.count)
            ForEach(page.choices) { ChoiceTaken(choice: $0) }
        }
    }

    private func title(_ words: String) -> some View {
        Text(words).font(.title3.bold()).foregroundStyle(.theme(.text)).accessibilityAddTraits(.isHeader)
    }

    private func title(_ words: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            title(words)
            Text(count, format: .number).foregroundStyle(.theme(.quietText)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// A choice the table was given: where it was made, the options, and the one taken or what was done instead.
struct ChoiceTaken: View {
    let choice: ChapterPages.Choice
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(choice.told).foregroundStyle(.theme(.text)).padding(.bottom, 4)
            ForEach(choice.options, id: \.letter) { option($0, taken: $0.letter == choice.chosen) }
            if let line = choice.outcome { note(line) }
            if let move = choice.instead {
                note("Went another way:")
                Text(move).foregroundStyle(.theme(.text)).padding(.horizontal, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func option(_ o: TurnOption, taken: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            OptionLetter(o.letter)
            VStack(alignment: .leading, spacing: 4) {
                Text(o.text)
                // At the largest text sizes it goes under the option, so the option keeps the width.
                if taken && textSize.isAccessibilitySize { mark }
            }
            Spacer(minLength: 0)
            if taken && !textSize.isAccessibilitySize { mark }
        }
        .foregroundStyle(.theme(taken ? .text : .quietText))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.theme(.accent, taken ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 10))
    }

    /// A word and a tick: which one was taken never hangs on colour alone.
    private var mark: some View {
        Label("Chosen", systemImage: "checkmark").font(.subheadline.bold()).fixedSize()
    }

    private func note(_ words: String) -> some View {
        Text(words).font(.subheadline).foregroundStyle(.theme(.quietText)).padding(.horizontal, 10).padding(.top, 4)
    }
}

/// A picture with the words it was painted for, and the chapter's other pictures before and after it.
struct ChapterPictureView: View {
    let page: ChapterPages.Page
    var names: [String: String] = [:]
    var sheets: [String: URL] = [:]
    var links: [NameLink] = []
    let picture: (String) -> URL
    @State private var turn: ChapterPages.Turn

    init(page: ChapterPages.Page, start: ChapterPages.Turn, names: [String: String] = [:], sheets: [String: URL] = [:],
         links: [NameLink] = [], picture: @escaping (String) -> URL) {
        self.page = page
        self.names = names
        self.sheets = sheets
        self.links = links
        self.picture = picture
        _turn = State(initialValue: start)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let i = page.place(of: turn) {
                    let scene = page.scenes[i]
                    // The whole picture, always in the same room, so the buttons stay put from one to the next.
                    StoredImage(url: picture(scene.file), fit: true, viewable: true, description: scene.caption)
                        .aspectRatio(16.0 / 9, contentMode: .fit)
                    Text("\(i + 1) of \(page.scenes.count)").font(.subheadline).foregroundStyle(.theme(.quietText)).monospacedDigit()
                        .accessibilityLabel("Picture \(i + 1) of \(page.scenes.count)")
                    if page.scenes.count > 1 {
                        ButtonRow {
                            Button("Previous", systemImage: "chevron.left") { go(to: i - 1) }.pill().disabled(i == 0)
                            Button("Next", systemImage: "chevron.right") { go(to: i + 1) }.labelStyle(.snugIconLast).pill()
                                .disabled(i == page.scenes.count - 1)
                        }
                    }
                    if let words = scene.words {
                        TurnBlocks(blocks: SpeechLines.blocks(words.body, marks: words.speech), names: names, sheets: sheets,
                                   links: links, identifier: "")
                    }
                } else {
                    Text("This picture is gone. The story stepped back, or it was deleted.").foregroundStyle(.theme(.quietText))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.theme(.background))
        .navigationTitle(page.now ? "Chapter \(page.chapter)" : page.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func go(to i: Int) {
        if page.scenes.indices.contains(i) { turn = page.scenes[i].turn }
    }
}

// MARK: Reading a chapter

/// A chapter of the open story, for the Codex: what's in memory shows at once, an earlier chapter's words and the
/// highlights as soon as they're read. It follows the story while it's open and never closes by itself.
struct ChapterReader<Content: View>: View {
    @ObservedObject var session: GameSession
    let chapter: Int
    /// The window's, so a chapter's page and its pictures' pages read the chapter once between them.
    @Binding var readings: ChapterReadings
    /// The page, whether it's all there, and who its words may name.
    @ViewBuilder let content: (ChapterPages.Page, Bool, ChapterNames) -> Content

    var body: some View {
        let cards = session.hostWorldCards
        let speakers = session.speakers(for: cards)
        let over = chapter < session.story.chapter || session.story.chapterComplete
        let key = ChapterReadings.Key(playing: session.story.chapter, over: over, names: speakers.names)
        let reading = readings.read[chapter]?.reading
        Group {
            if let page = session.chapterPage(chapter, reading: reading, names: speakers.names) {
                content(page, !over || reading != nil,
                        ChapterNames(speakers: speakers.names, sheets: speakers.sheets.mapValues { session.imageURL(file: $0) },
                                     links: WorldWire.nameLinks(cards)))
            } else {
                Text("The story stepped back. This chapter is gone.").foregroundStyle(.theme(.quietText)).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(.theme(.background))
            }
        }
        .task(id: key) {
            guard over else { return readings.read[chapter] = nil }
            guard readings.read[chapter]?.key != key else { return }
            let story = session.story, store = session.store, number = chapter, maySee = session.maySee
            let read = await Task.detached(priority: .userInitiated) {
                ChapterPages.read(number, of: story, store: store, names: key.names, maySee: maySee)
            }.value
            if !Task.isCancelled { readings.read[chapter] = ChapterReadings.Kept(key: key, reading: read) }
        }
    }
}

/// Who a chapter's words may name: the speakers, the sheets their faces are cut from, and the names that open a page.
struct ChapterNames {
    let speakers: [String: String]
    let sheets: [String: URL]
    let links: [NameLink]
}

/// The finished chapters read while a window is open.
struct ChapterReadings {
    fileprivate var read: [Int: Kept] = [:]

    fileprivate struct Kept {
        let key: Key
        let reading: ChapterPages.Reading
    }

    /// What an earlier chapter's words hang on: who may be named, and whether the chapter is over.
    fileprivate struct Key: Hashable {
        let playing: Int
        let over: Bool
        let names: [String: String]
    }
}

/// A chapter opened from Home, where its story isn't open: all of it from the story's files, in a window of its own.
struct StoredChapterView: View {
    let story: StoryMeta
    let chapter: Int
    @Environment(\.dismiss) private var dismiss
    @State private var found: (page: ChapterPages.Page?, names: [String: String], sheets: [String: URL])?
    @State private var path: [ChapterPages.Turn] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let page = found?.page {
                    ChapterPageView(page: page, picture: url) { path.append($0) }
                        .navigationDestination(for: ChapterPages.Turn.self) { turn in
                            ChapterPictureView(page: page, start: turn, names: found?.names ?? [:], sheets: found?.sheets ?? [:], picture: url)
                        }
                } else if found != nil {
                    Text("The story stepped back. This chapter is gone.").foregroundStyle(.theme(.quietText)).padding()
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.theme(.background))
            .toolbar { Button("Done") { dismiss() } }
        }
        .task {
            let s = story, n = chapter
            found = await Task.detached(priority: .userInitiated) { ChapterPages.fromFiles(n, of: s, store: .shared, maySee: ChapterPages.everything) }.value
        }
    }

    private func url(_ file: String) -> URL { StoryStore.shared.imageURL(file, story: story) }
}
