import SwiftUI

/// "Paint everyone again": every character's reference sheet, or one people's, after a question that says how many
/// and how long. Each new sheet is a draft to compare; the pictures of the story stay as they are.
struct RepaintEveryoneButton: View {
    @ObservedObject var session: GameSession
    /// The people; nil: every character.
    var people: VisualEntry? = nil
    @Environment(\.windows) private var windows

    /// Whether there is anyone to paint, so a section around it can go too.
    static func isShown(_ session: GameSession, people: VisualEntry? = nil) -> Bool {
        let all = session.everyoneToRepaint(of: people?.key)
        return session.canMakeSheets && !(all.lineups.isEmpty && all.sheets.isEmpty)
    }

    var body: some View {
        if Self.isShown(session, people: people) {
            Button { ask(session.everyoneToRepaint(of: people?.key)) } label: {
                Label(people.map { "Paint all \($0.name) again" } ?? "Paint everyone again", systemImage: "person.2.crop.square.stack")
                    .rowLabel()
            }
        }
    }

    private func ask(_ all: (lineups: [String], sheets: [String])) {
        if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
        windows.ask(Question(
            title: RepaintOffer.question(sheets: all.sheets.count, lineups: all.lineups.count),
            message: "That takes \(session.painter) \(session.redrawEstimate(all.sheets.count + all.lineups.count))."
                + (all.sheets.isEmpty ? "" : " You compare each new sheet with the old one before it's used.")
                + (all.lineups.isEmpty ? "" : " A new line-up takes the old one's place."),
            choices: [Question.Choice(title: "Paint again") { session.repaintEveryone(of: people?.key) }, .cancel("Not now")],
            alert: true))
    }
}
