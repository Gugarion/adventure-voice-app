import SwiftUI

/// Before a story started with friends: who has joined, and the host's Start.
struct LobbyCard: View {
    let players: [(name: String, here: Bool, ownPhone: Bool)]
    let invite: () -> Void
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lobby").font(.headline)
            Text("Invite your friends, then start whenever you like; anyone can join later too. You'll set up the story together by voting, make your characters at the same time on your own phones, then tie them together.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(players.indices, id: \.self) { i in
                let p = players[i]
                HStack {
                    Circle().fill(p.here ? Color.green : Color.secondary.opacity(0.4)).frame(width: 10, height: 10)
                        .accessibilityLabel(p.here ? "Ready" : "Not here")
                    Text(p.name)
                    if p.ownPhone { Image(systemName: "iphone").foregroundStyle(.secondary) }
                }
            }
            HStack {
                Button("Invite friends", systemImage: "person.badge.plus", action: invite).buttonStyle(.bordered)
                Spacer()
                Button("Start the story", systemImage: "play.fill", action: start).buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// A player's private character interview with the DM, with the others' progress underneath.
struct InterviewPanel: View {
    let player: String
    let lines: [InterviewLine]
    let thinking: Bool
    let done: Bool
    let creating: [String]            // everyone still making a character
    var choosePlayer: AnyView? = nil  // on a phone shared by several players: whose interview this is
    let send: (String) -> Void
    @State private var answer = ""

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
                        .font(.caption).buttonStyle(.bordered).disabled(thinking)
                }
                HStack {
                    TextField("Your answer", text: $answer, axis: .vertical).textFieldStyle(.roundedBorder)
                    Button("Send") { send(answer); answer = "" }
                        .disabled(thinking || answer.trimmingCharacters(in: .whitespaces).isEmpty)
                }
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
