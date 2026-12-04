import SwiftUI

/// A Party choice round under the DM's turn, on the host's phone and on joined phones alike: tap an option to
/// vote (and again to change it), react with an emoji, and add one option of your own. Behind More: a private
/// Meanwhile move, letting the DM pick, and whose decision it is. How you go along if outvoted is asked only
/// once another option is ahead of yours. The host can go on without the rest.
/// In a Spotlight it's one player's call: the others' taps are leans, and they can commit a Help or Hinder line.
struct PartyChoiceCard: View {
    let choice: PartyChoice
    let me: UUID?                       // who votes from here (on the host's phone, the player whose turn it is)
    let names: [UUID: String]
    var busy = false
    var canGoOn = false                 // the host's "Go on without them"
    var face: (String, String) -> URL? = { _, _ in nil }   // a player's painted face for an emoji
    let send: (ChoiceAction) -> Void
    var goOn: () -> Void = {}

    @State private var writing = false
    @State private var optionText = ""
    @State private var meanwhileText = ""
    @State private var editingMeanwhile = false
    @State private var assistHelp: Bool?             // writing a Help (true) or Hinder (false) line
    @State private var assistText = ""

    private var myKey: String? { me?.uuidString }
    private var myVote: String? { myKey.flatMap { choice.votes[$0] } }
    private var mine: ChoiceOption? { me.flatMap { choice.added(by: $0) } }
    private func name(_ id: UUID) -> String { names[id] ?? "A player" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ForEach(choice.options) { o in optionRow(o) }
            dmPicksLine
            if let me, choice.voters.contains(me) || choice.decider == me { myControls(me) }
            let others = choice.writing.filter { $0 != me }
            if !others.isEmpty {
                Text(others.map(name).joined(separator: ", ") + (others.count == 1 ? " is" : " are") + " writing an option...")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if canGoOn {
                Button("Go on without them", systemImage: "forward.end") { goOn() }
                    .buttonStyle(.bordered)
                    .disabled(busy)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var header: some View {
        let waiting = choice.decider.map { d in choice.votes[d.uuidString] == nil ? [d] : [] }
            ?? choice.voters.filter { choice.votes[$0.uuidString] == nil }
        let title = choice.decider.map { $0 == me ? "Your decision. The table can lean." : "\(name($0)) decides. You can lean, help or hinder." }
            ?? "What does the party do?"
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.callout).bold()
                Spacer()
                if let ends = choice.ends { CountdownText(ends: ends).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            if let me, choice.voters.contains(me), names.count > 1, canGoOn {
                Text("Voting as \(name(me))").font(.caption).foregroundStyle(.secondary)
            }
            // Waiting on this player stands out in the primary colour; waiting on others stays quiet.
            let waitingOnMe = me.map { waiting.contains($0) } ?? false
            Text(waitingLine(waiting))
                .font(.caption).foregroundStyle(waitingOnMe ? Color.primary : Color.secondary)
            if choice.hidden { Text("Votes stay hidden until everyone has voted.").font(.caption).foregroundStyle(.secondary) }
        }
    }

    /// "Waiting for you and Ana", "Waiting for: Ana, Ben", or that everyone has voted. Split out so the compiler
    /// checks it quickly.
    private func waitingLine(_ waiting: [UUID]) -> String {
        if waiting.isEmpty { return choice.decider == nil ? "Everyone has voted." : "Decided." }
        guard let me, waiting.contains(me) else { return "Waiting for: " + waiting.map(name).joined(separator: ", ") }
        let others = waiting.filter { $0 != me }.map(name)
        return others.isEmpty ? "Waiting for you" : "Waiting for you and " + others.joined(separator: ", ")
    }

    private func backers(_ id: String) -> [UUID] {
        choice.votes.filter { $0.value == id }.compactMap { UUID(uuidString: $0.key) }
    }

    /// The option, with its react button to the right on the same row. Who backs it and the reactions it got
    /// go on a short line underneath, only once there are some.
    private func optionRow(_ o: ChoiceOption) -> some View {
        let voters = backers(o.id)
        let reactions = Array(choice.reactionsBy(o.id).prefix(8).enumerated())
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 4) {
                optionButton(o)
                if me != nil { reactMenu(o) }
            }
            if !voters.isEmpty || !reactions.isEmpty {
                HStack(spacing: 8) {
                    if !voters.isEmpty {
                        Text(voters.map(name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    ForEach(reactions, id: \.offset) { item in
                        ReactionFace(emoji: item.element.emoji, url: face(item.element.player, item.element.emoji), size: 22)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func optionButton(_ o: ChoiceOption) -> some View {
        let picked = myVote == o.id
        return Button { send(.vote(o.id)) } label: {
            HStack(alignment: .top) {
                Text(o.letter).bold().frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(o.text).multilineTextAlignment(.leading)
                    if let a = o.author { Text("\(name(a))'s idea").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if picked { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
            }
            .padding(10)
            .background(picked ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(me == nil || busy)
        .accessibilityValue(picked ? (choice.decider == nil || choice.decider == me ? "Your vote" : "Your lean") : "")
    }

    private func reactMenu(_ o: ChoiceOption) -> some View {
        Menu {
            ForEach(PartyChoice.quickReactions, id: \.self) { e in
                Button(ReactionFaceRules.menuTitle(e)) { send(.react(option: o.id, emoji: e)) }
            }
        } label: {
            Image(systemName: "face.smiling").foregroundStyle(.secondary).frame(width: 44, height: 44)
        }
        .accessibilityLabel("React to \(o.letter)")
    }

    /// Who let the DM pick, once anyone has (the choice itself is under More).
    @ViewBuilder private var dmPicksLine: some View {
        let voters = backers(PartyChoice.dmPicks)
        if !voters.isEmpty {
            Label("Let the DM pick: " + voters.map(name).joined(separator: ", "), systemImage: "dice")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// The rarer moves, kept behind one button: a private Meanwhile move, letting the DM pick, and fixing a
    /// wrong call ("This should be my call" makes it your Spotlight; "Let's all weigh in" makes it a table vote).
    private func moreMenu(_ me: UUID) -> some View {
        let dmPicked = myVote == PartyChoice.dmPicks
        return Menu {
            Button(choice.meanwhile[me.uuidString] == nil ? "Meanwhile..." : "Change my Meanwhile move", systemImage: "eye.slash") {
                meanwhileText = choice.meanwhile[me.uuidString] ?? ""
                editingMeanwhile = true
            }
            Button(dmPicked ? "Letting the DM pick ✓" : "Let the DM pick", systemImage: "dice") { send(.vote(PartyChoice.dmPicks)) }
                .disabled(busy)
            Section("Whose decision is this?") {
                if choice.decider != me { Button("This should be my call", systemImage: "person.fill.checkmark") { send(.claim) } }
                if choice.decider != nil { Button("Let's all weigh in", systemImage: "person.3.fill") { send(.weighIn) } }
            }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private func assistControls(_ me: UUID, decider: UUID) -> some View {
        if let help = assistHelp {
            HStack {
                TextField(help ? "How you help \(name(decider))" : "How you get in \(name(decider))'s way", text: $assistText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                Button("Commit") { send(.assist(help: help, text: assistText)); assistHelp = nil }
                    .disabled(assistText.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", role: .cancel) { assistHelp = nil }
            }
            .buttonStyle(.bordered)
        } else if let a = choice.assists[me.uuidString] {
            HStack {
                Label((a.help ? "You help: " : "You hinder: ") + a.text, systemImage: a.help ? "hand.raised" : "hand.thumbsdown")
                    .font(.caption)
                Spacer()
                Button("Take back") { send(.assist(help: a.help, text: "")) }.buttonStyle(.bordered)
            }
        } else {
            HStack {
                Button("Help", systemImage: "hand.raised") { assistText = ""; assistHelp = true }
                Button("Hinder", systemImage: "hand.thumbsdown") { assistText = ""; assistHelp = false }
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private func myControls(_ me: UUID) -> some View {
        if let d = choice.decider, d != me { assistControls(me, decider: d) }
        // Only worth asking once another option is ahead of yours.
        if choice.isBehind(me) {
            Picker("If the party picks something else", selection: Binding(
                get: { choice.stances[me.uuidString] ?? .along },
                set: { send(.stance($0)) })) {
                ForEach(Stance.allCases) { Text($0.label).tag($0) }
            }
        }
        if writing {
            HStack {
                TextField("Your option", text: $optionText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    send(.add(optionText))
                    writing = false
                }
                .disabled(optionText.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", role: .cancel) {
                    writing = false
                    send(.writing(false))
                }
            }
            .buttonStyle(.bordered)
        } else {
            HStack {
                Button(mine == nil ? "Add an option" : "Edit my option", systemImage: "plus.bubble") {
                    optionText = mine?.text ?? ""
                    writing = true
                    send(.writing(true))
                }
                if mine != nil { Button("Take it back", role: .destructive) { send(.withdraw) } }
                Spacer()
                moreMenu(me)
            }
            .buttonStyle(.bordered)
        }
        if editingMeanwhile {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("Meanwhile, I...", text: $meanwhileText, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        send(.meanwhile(meanwhileText))
                        editingMeanwhile = false
                    }
                    .buttonStyle(.bordered)
                }
                Text("Only the DM sees it, and works it into the same scene.").font(.caption).foregroundStyle(.secondary)
            }
        } else if let m = choice.meanwhile[me.uuidString] {
            Button { meanwhileText = m; editingMeanwhile = true } label: {
                Label("Meanwhile: \(m)", systemImage: "eye.slash").font(.callout).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
        }
    }
}
