import SwiftUI

// The story's rows that no longer change, on the host's phone and on friends' phones. A long chapter has every turn on
// the page, so these hold only values and are drawn again only when one of them changes (use with `.equatable()`).

/// A player's move, or how a vote ended.
struct MoveView: View, Equatable {
    let text: String
    let result: ChoiceResult?
    let fate: FateOutcome?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let result {
                ChoiceResultCard(result: result)
            } else {
                Text(text)
                    .padding(10)
                    .background(.theme(.accent, 0.18), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            // The fate check the host's phone drew for this move, before the DM wrote what happened.
            if let fate {
                Text(FateCheck.shown(fate))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

/// An earlier DM turn.
struct PastTurnView: View, Equatable {
    let id: Int
    let text: String
    let speech: [SpeechMark]
    let notes: [String]
    let identifier: String
    let names: [String: String]
    let sheets: [String: URL]
    let links: [NameLink]
    let narrator: Narrator
    let options: [TurnOption]
    let reply: String?                      // the move that answered it
    let revised: Bool
    let reviseTitle: String?
    let reactions: [String: [String]]       // the ones left on this turn's options
    let players: [UUID: String]
    let faces: [String: FaceRecipe]
    let drawn: AnyHashable                  // its pictures: what `pictures` works on
    let pictures: PictureActions
    let ask: () -> Void
    let retouch: () -> Void
    let readAgain: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.text == b.text && a.speech == b.speech && a.notes == b.notes && a.identifier == b.identifier
            && a.names == b.names && a.sheets == b.sheets && a.links == b.links && a.narrator === b.narrator
            && a.options == b.options && a.reply == b.reply && a.revised == b.revised && a.reviseTitle == b.reviseTitle
            && a.reactions == b.reactions && a.players == b.players && a.faces == b.faces && a.drawn == b.drawn
            && a.pictures.offers == b.pictures.offers
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TurnText(text: text, speech: speech, names: names, sheets: sheets, links: links,
                     narrator: narrator, active: false, identifier: identifier)
                .equatable()
                .passageMenu(text, ask: ask, revise: revise, pictures: pictures)
            DMNoteLines(notes: notes)
            TurnActionsMenu(ask: ask, copy: { UIPasteboard.general.string = text }, revise: revise,
                            pictures: pictures, readAgain: readAgain, report: text)
            if revised { RevisedLabel() }
            if let picked = reply.flatMap({ TurnOption.picked(options, reply: $0) }) {
                // Older turns keep only what was picked, as one line.
                Label("\(picked.letter)) \(picked.text)", systemImage: "checkmark")
                    .font(.callout).foregroundStyle(.secondary)
            }
            PastOptionReactions(all: reactions, turn: id, names: players, face: { faces[$0] })
        }
    }

    private var revise: (title: String, run: () -> Void)? { reviseTitle.map { (title: $0, run: retouch) } }
}

struct RevisedLabel: View {
    var body: some View {
        Label("Revised", systemImage: "pencil.line").font(.caption2).foregroundStyle(.secondary)
    }
}

extension View {
    /// What a long press on a DM turn's text offers.
    func passageMenu(_ passage: String, ask: @escaping () -> Void, revise: (title: String, run: () -> Void)?,
                     pictures: PictureActions) -> some View {
        // Exempt from row actions (RowActionRulesTests): the visible TurnActionsMenu carries the same actions.
        self.contextMenu {
            Button("Ask about this", systemImage: "questionmark.bubble", action: ask)
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = passage }
            pictures.buttons
            if let revise { Button(revise.title, systemImage: "pencil.line", action: revise.run) }
        }
    }
}
