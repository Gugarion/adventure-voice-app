import SwiftUI

/// One of a turn's options with no table vote on it: the option to pick, a react button beside it at a table
/// with friends, and the reactions it has under it. Reactions stay with the turn, so a friend who wasn't here
/// finds them when they open the story. The same on the host's phone and a joined player's.
struct ReactableOption: View {
    let option: TurnOption
    let disabled: Bool
    var reactions: [(player: String, emoji: String)] = []
    var names: [UUID: String] = [:]
    var face: (String) -> FaceRecipe? = { _ in nil }     // a player's reaction face recipe, by player id
    var me: UUID?                                        // who reacts from this phone (nil: no react button)
    let pick: () -> Void
    var react: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 4) {
                Button(action: pick) {
                    HStack(alignment: .top) {
                        OptionLetter(option.letter)
                        Text(option.text).multilineTextAlignment(.leading)
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(disabled)
                if let me {
                    Menu {
                        ForEach(PartyChoice.quickReactions, id: \.self) { e in
                            ReactionMenuButton(emoji: e, recipe: face(me.uuidString)) { react(e) }
                        }
                    } label: {
                        Image(systemName: "face.smiling").foregroundStyle(.secondary).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("React to \(option.letter)")
                }
            }
            if !reactions.isEmpty {
                OptionReactionFaces(reactions: reactions, names: names, face: face).padding(.horizontal, 4)
            }
        }
    }
}

/// The reactions on one option, each as its player's own face.
struct OptionReactionFaces: View {
    let reactions: [(player: String, emoji: String)]
    var names: [UUID: String] = [:]
    var face: (String) -> FaceRecipe? = { _ in nil }

    var body: some View {
        let shown = Array(reactions.prefix(8).enumerated())
        HStack(spacing: 8) {
            ForEach(shown, id: \.offset) { item in
                ReactionFace(emoji: item.element.emoji, recipe: face(item.element.player), size: 26,
                             who: UUID(uuidString: item.element.player).flatMap { names[$0] })
            }
        }
    }
}

/// Under an older turn, where only the picked option is still shown: the reactions its options got, by letter.
struct PastOptionReactions: View {
    let all: [String: [String]]                          // the table's reactions, "<turn>:<letter>" -> taps
    let turn: Int
    var names: [UUID: String] = [:]
    var face: (String) -> FaceRecipe? = { _ in nil }

    var body: some View {
        let letters = OptionReactions.letters(all, turn: turn)
        if !letters.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(letters, id: \.self) { letter in
                    HStack(spacing: 8) {
                        Text(letter).font(.caption).bold().foregroundStyle(.secondary)
                            .accessibilityLabel("Reactions to \(letter)")
                        OptionReactionFaces(reactions: OptionReactions.by(all, turn: turn, letter: letter), names: names, face: face)
                    }
                }
            }
        }
    }
}
