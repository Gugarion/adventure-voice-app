import SwiftUI

/// Before a story started with friends: who has joined, and the host's Invite and Start. Joined phones see the
/// same roster without the buttons.
struct LobbyCard: View {
    let players: [(name: String, here: Bool, ownPhone: Bool)]
    var invite: (() -> Void)? = nil        // nil on a joined phone
    var start: (() -> Void)? = nil
    @State private var confirmAlone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lobby").font(.headline)
            Text(start == nil
                 ? "The story starts when the host is ready. You'll set it up together by voting, then make your characters at the same time."
                 : "Invite your friends, then start whenever you like; anyone can join later too. You'll set up the story together by voting, make your characters at the same time on your own phones, then tie them together.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(players.indices, id: \.self) { i in
                let p = players[i]
                HStack {
                    Circle().fill(p.here ? Color.green : Color.secondary.opacity(0.4)).frame(width: 10, height: 10)
                        .accessibilityLabel(p.here ? "Ready" : "Not here")
                    Text(p.name)
                    if p.ownPhone { Image(systemName: "iphone").foregroundStyle(.secondary).accessibilityLabel("On their own phone") }
                }
            }
            if let invite, let start {
                HStack {
                    Button("Invite friends", systemImage: "person.badge.plus", action: invite).buttonStyle(.bordered)
                    Spacer()
                    Button("Start the story", systemImage: "play.fill") {
                        // Starting before anyone joined sets the story up alone, so check first.
                        if players.contains(where: \.ownPhone) { start() } else { confirmAlone = true }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .confirmationDialog("Nobody has joined yet. Start anyway?", isPresented: $confirmAlone, titleVisibility: .visible) {
                    Button("Start anyway", action: start)
                    Button("Wait for friends", role: .cancel) {}
                } message: {
                    Text("Friends can still join later.")
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// A player's private character interview with the DM, with the others' progress underneath. Answers go in the
/// story's own text box (or the mic), so there's only one place to type.
struct InterviewPanel: View {
    let player: String
    let lines: [InterviewLine]
    let thinking: Bool
    let done: Bool
    let creating: [String]            // everyone still making a character
    var choosePlayer: AnyView? = nil  // on a phone shared by several players: whose interview this is
    let send: (String) -> Void          // a suggested answer, tapped

    private var suggestions: [TurnOption] {
        guard let last = lines.last, last.dm, !done else { return [] }
        return TurnParser.parse(last.text).options
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(done ? "\(player)'s character is ready" : "\(player), make your character").font(.callout).bold()
                Spacer()
                choosePlayer
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines.indices, id: \.self) { i in
                        let l = lines[i]
                        Text(l.dm ? TurnParser.parse(l.text).body : l.text)
                            .padding(8)
                            .background(l.dm ? Color.secondary.opacity(0.12) : Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                            .frame(maxWidth: .infinity, alignment: l.dm ? .leading : .trailing)
                    }
                    if thinking { ProgressView().frame(maxWidth: .infinity) }
                }
            }
            .frame(maxHeight: 260)
            .defaultScrollAnchor(.bottom)
            if !done {
                ForEach(suggestions, id: \.letter) { o in
                    Button("\(o.letter)) \(o.text)") { send("\(o.letter)) \(o.text)") }
                        .buttonStyle(.bordered).disabled(thinking)
                }
                Label("Answer in the text box below, or with the mic.", systemImage: "arrow.down")
                    .font(.caption).foregroundStyle(.secondary)
            }
            let others = creating.filter { $0 != player }
            if !others.isEmpty {
                Text(others.joined(separator: ", ") + (others.count == 1 ? " is" : " are") + " still creating a character.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}
