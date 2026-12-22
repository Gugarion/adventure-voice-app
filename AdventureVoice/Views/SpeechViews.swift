import SwiftUI

/// A DM turn: narration as running text, and each character's words on their own lines with their face and name.
/// Worked out again only when something about the turn changes (use with `.equatable()`).
struct TurnText: View, Equatable {
    let text: String
    var speech: [SpeechMark] = []
    var names: [String: String] = [:]       // the speakers this phone may know, by key
    var links: [NameLink] = []              // world names this phone may open from the text
    let narrator: Narrator
    var active: Bool                        // the turn being read aloud, when anything is
    var identifier = ""                     // of its first text, for the layout checks

    static func == (a: Self, b: Self) -> Bool {
        a.text == b.text && a.speech == b.speech && a.names == b.names && a.links == b.links && a.narrator === b.narrator
            && a.active == b.active && a.identifier == b.identifier
    }

    var body: some View {
        TurnBlocks(blocks: SpeechLines.blocks(text, marks: speech), names: names, links: links, narrator: narrator,
                   active: active, identifier: identifier)
    }
}

/// Follows the voice through the turn. Only the block being read is drawn again as it goes.
private struct TurnBlocks: View {
    let blocks: [SpeechLines.Block]
    let names: [String: String]
    let links: [NameLink]
    @ObservedObject var narrator: Narrator
    let active: Bool
    let identifier: String
    @State private var place: SpeechLines.Place?
    @AppStorage("highlightReading") private var highlight = true
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// No highlighting under VoiceOver: redrawing the text many times a second makes its focus jump.
    private var follows: Bool { active && highlight && !voiceOver }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(blocks) { b in
                let read = follows && place?.block == b.id ? narrator.reading : nil
                SpeechBlock(block: b, name: b.speaker.flatMap { names[$0] }, links: links, reading: read,
                            range: read == nil ? nil : place?.range, identifier: b.id == 0 ? identifier : "")
                    .equatable()
            }
        }
        .onChange(of: follows ? narrator.reading?.id : nil, initial: true) { _, id in
            // Between two lines nothing is read for a moment: the place is kept, to search on from.
            guard id != nil, let line = narrator.reading?.text else { return }
            place = SpeechLines.place(of: line, in: blocks, after: place?.end ?? 0)
        }
    }
}

/// One stretch of the turn: narration, or a character's words beside their face.
private struct SpeechBlock: View, Equatable {
    let block: SpeechLines.Block
    let name: String?
    let links: [NameLink]
    let reading: Narrator.Reading?
    let range: NSRange?
    let identifier: String
    @Environment(\.dynamicTypeSize) private var textSize

    static func == (a: Self, b: Self) -> Bool {
        a.block == b.block && a.name == b.name && a.links == b.links && a.reading == b.reading && a.range == b.range
            && a.identifier == b.identifier
    }

    var body: some View {
        if block.speaker == nil {
            words
        } else if textSize.isAccessibilitySize {
            // Large text keeps the whole width: the face goes beside the name instead.
            VStack(alignment: .leading, spacing: 6) {
                if block.showsSpeaker {
                    HStack(spacing: 10) {
                        SpeakerFace(name: name)
                        nameLine
                    }
                }
                words
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                SpeakerFace(name: name).opacity(block.showsSpeaker ? 1 : 0)
                VStack(alignment: .leading, spacing: 2) {
                    if block.showsSpeaker { nameLine }
                    words
                }
            }
        }
    }

    @ViewBuilder private var nameLine: some View {
        if let name { Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.theme(.accent)) }
    }

    private var words: some View {
        ReadingText(text: block.text, links: links, reading: reading, range: range)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(identifier)
    }
}

/// A speaker's first letter in a circle; an empty circle for someone this phone may not know.
private struct SpeakerFace: View {
    let name: String?

    var body: some View {
        Circle()
            .fill(.theme(.accent, 0.18))
            .overlay {
                if let letter = name?.first(where: \.isLetter) {
                    Text(String(letter).uppercased()).font(.system(size: 18, weight: .semibold)).foregroundStyle(.theme(.accent))
                }
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
    }
}
