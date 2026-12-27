import SwiftUI

/// A Party choice round under the DM's turn, on the host's phone and on joined phones alike: tap an option to
/// vote (another option to change it, the same one again to take the vote back), react with an emoji, and add one option of your own. Behind More: a private
/// Meanwhile move, letting the DM pick, and whose decision it is. How you go along if outvoted is asked only
/// once another option is ahead of yours. The host can go on without the rest.
/// In a Spotlight it's one player's call: the others' taps are leans, and they can commit a Help or Hinder line.
struct PartyChoiceCard: View {
    let choice: PartyChoice
    let me: UUID?                       // who votes from here (on the host's phone, the player whose turn it is)
    let names: [UUID: String]
    var busy = false
    var canGoOn = false                 // the host's "Go on without them"
    var face: (String) -> FaceRecipe? = { _ in nil }       // a player's reaction face recipe, by player id
    let submit: (ChoiceAction) -> Bool      // false: it couldn't go, and the words stay in their field
    var goOn: () -> Void = {}

    @State private var writing = false
    @State private var optionText = ""
    @State private var meanwhileText = ""
    @State private var editingMeanwhile = false
    @State private var assistHelp: Bool?             // writing a Help (true) or Hinder (false) line
    @State private var assistText = ""
    @State private var expanded: Set<String> = []     // long options shown whole

    @discardableResult private func send(_ a: ChoiceAction) -> Bool { submit(a) }
    private var myKey: String? { me?.uuidString }
    private var myVote: String? { myKey.flatMap { choice.votes[$0] } }
    private var mine: ChoiceOption? { me.flatMap { choice.added(by: $0) } }
    private func name(_ id: UUID) -> String { names[id] ?? "A player" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ForEach(choice.options) { o in optionRow(o) }
            // A ghost row where each option being written will appear, with dots, like someone typing in Messages.
            ForEach(choice.ghosts(except: me), id: \.player) { g in ghostRow(letter: g.letter, writer: g.player) }
            dmPicksLine
            if let me, choice.voters.contains(me) || choice.decider == me { myControls(me) }
            if canGoOn {
                Button { goOn() } label: { FitLabel.goOn() }
                    .pill()
                    .disabled(busy)
            }
        }
        .padding(10)
        .background(.theme(.accent, 0.08), in: RoundedRectangle(cornerRadius: 12))
        .waitingGlow(me.map { WaitingCue.choiceWaits(choice, on: [$0]) } ?? false)
        .animation(.easeInOut(duration: 0.2), value: choice.writing)
        // Leaving with an option half written: the others' dots stop too.
        .onDisappear { if writing { send(.writing(false)) } }
        // Still writing: say so again every minute, so the others' dots aren't let go as stale (TypingRules).
        .task(id: writing) {
            while writing && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(TypingRules.renewEvery * 1_000_000_000))
                if writing && !Task.isCancelled { send(.writing(true)) }
            }
        }
    }

    private var header: some View {
        let waiting = choice.decider.map { d in choice.votes[d.uuidString] == nil ? [d] : [] }
            ?? choice.voters.filter { choice.votes[$0.uuidString] == nil }
        let title = choice.callName(name).map { who in
            choice.decider == me ? "Your decision. The table can lean." : "\(who) decides. You can lean, help or hinder."
        } ?? "What does the party do?"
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
                .font(.caption).foregroundStyle(waitingOnMe ? .theme(.text) : .theme(.quietText))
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
            if o.isLong { WholeTextToggle(expanded: $expanded, id: o.id) }
            if !voters.isEmpty || !reactions.isEmpty {
                HStack(spacing: 8) {
                    if !voters.isEmpty {
                        Text(voters.map(name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    ForEach(reactions, id: \.offset) { item in
                        ReactionFace(emoji: item.element.emoji, recipe: face(item.element.player), size: 26,
                                     who: UUID(uuidString: item.element.player).map(name))
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    /// An option still being written: dimmed, with a dashed outline, in the spot it will take.
    private func ghostRow(letter: String, writer: UUID) -> some View {
        HStack(alignment: .center) {
            OptionLetter(letter).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                TypingDots()
                Text("\(name(writer)) is writing an option").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.theme(.quietText, 0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .padding(.trailing, me == nil ? 0 : 48)          // lines up with the option rows beside their react button
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Option \(letter): \(name(writer)) is writing it")
        .transition(.opacity)
    }

    private func optionButton(_ o: ChoiceOption) -> some View {
        let picked = myVote == o.id
        return Button { send(picked ? .unvote : .vote(o.id)) } label: {
            HStack(alignment: .top) {
                OptionLetter(o.letter)
                VStack(alignment: .leading, spacing: 2) {
                    Text(expanded.contains(o.id) ? o.text : o.shown).multilineTextAlignment(.leading)
                    if let a = o.author {
                        HStack(spacing: 6) {
                            Text("\(name(a))'s idea").font(.caption).foregroundStyle(.secondary)
                            if choice.editing(except: me).contains(a) { TypingDots().scaleEffect(0.8) }
                        }
                    }
                }
                Spacer()
                if picked { Image(systemName: "checkmark.circle.fill").foregroundStyle(.theme(.accent)) }
            }
            .padding(10)
            .background(picked ? .theme(.accent, 0.22) : .theme(.quietText, 0.15), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(me == nil || busy)
        .accessibilityValue(picked ? (choice.decider == nil || choice.decider == me ? "Your vote" : "Your lean") : "")
        .accessibilityHint(picked ? "Tap again to take it back" : "")
    }

    private func reactMenu(_ o: ChoiceOption) -> some View {
        Menu {
            ForEach(PartyChoice.quickReactions, id: \.self) { e in
                ReactionMenuButton(emoji: e, recipe: myKey.flatMap { face($0) }) { send(.react(option: o.id, emoji: e)) }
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
            Button(dmPicked ? "Letting the DM pick ✓" : "Let the DM pick", systemImage: "dice") { send(dmPicked ? .unvote : .vote(PartyChoice.dmPicks)) }
                .disabled(busy)
            Section("Whose decision is this?") {
                if choice.decider != me { Button("This should be my call", systemImage: "person.fill.checkmark") { send(.claim) } }
                if choice.decider != nil { Button("Let's all weigh in", systemImage: "person.3.fill") { send(.weighIn) } }
            }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .pill()
    }

    @ViewBuilder
    private func assistControls(_ me: UUID, decider: UUID) -> some View {
        if let help = assistHelp {
            HStack {
                TextField(help ? "How you help \(name(decider))" : "How you get in \(name(decider))'s way", text: $assistText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                // Styled one by one: a one-line limit on the row would squash the text field too.
                Button("Commit") { if send(.assist(help: help, text: assistText)) { assistHelp = nil } }
                    .pill()
                    .disabled(assistText.trimmingCharacters(in: .whitespaces).isEmpty || TypedText.isOverLimit(assistText))
                Button("Cancel", role: .cancel) { assistHelp = nil }.pill()
            }
            TurnLimitCounter(text: assistText)
        } else if let a = choice.assists[me.uuidString] {
            HStack {
                Label((a.help ? "You help: " : "You hinder: ") + a.text, systemImage: a.help ? "hand.raised" : "hand.thumbsdown")
                    .font(.caption)
                Spacer()
                Button("Take back") { send(.assist(help: a.help, text: "")) }.pill()
            }
        } else {
            ButtonRow {
                Button("Help", systemImage: "hand.raised") { assistText = ""; assistHelp = true }
                Button("Hinder", systemImage: "hand.thumbsdown") { assistText = ""; assistHelp = false }
            }
            .pill()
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
                // Styled one by one: a one-line limit on the row would squash the text field too.
                Button("Add") {
                    if send(.add(optionText)) { writing = false }
                }
                .pill()
                .disabled(optionText.trimmingCharacters(in: .whitespaces).isEmpty || TypedText.isOverLimit(optionText))
                Button("Cancel", role: .cancel) {
                    writing = false
                    send(.writing(false))
                }
                .pill()
            }
            TurnLimitCounter(text: optionText)
        } else {
            ButtonRow {
                Button(mine == nil ? "Add an option" : "Edit my option", systemImage: "plus.bubble") {
                    optionText = mine?.text ?? ""
                    writing = true
                    send(.writing(true))
                }
                if mine != nil { Button("Take it back", role: .destructive) { send(.withdraw) } }
                moreMenu(me)
            }
            .pill()
        }
        if editingMeanwhile {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("Meanwhile, I...", text: $meanwhileText, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        if send(.meanwhile(meanwhileText)) { editingMeanwhile = false }
                    }
                    .pill()
                    .disabled(TypedText.isOverLimit(meanwhileText))
                }
                TurnLimitCounter(text: meanwhileText)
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

/// Three dots that rise and fade in turn, as in Messages when someone is typing. Still with Reduce Motion.
struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: reduceMotion)) { t in
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in dot(i, at: t.date) }
            }
        }
        .padding(.horizontal, 11).padding(.vertical, 8)
        .background(.theme(.quietText, 0.18), in: Capsule())
        .accessibilityHidden(true)
    }

    private func dot(_ i: Int, at date: Date) -> some View {
        let lift = reduceMotion ? 0 : Self.lift(i, at: date.timeIntervalSinceReferenceDate)
        return Circle()
            .frame(width: 7, height: 7)
            .foregroundStyle(.secondary)
            .opacity(0.4 + 0.6 * lift)
            .offset(y: -3 * lift)
    }

    /// 0 to 1 and back for each dot in turn, one round every 1.2 seconds.
    private static func lift(_ i: Int, at seconds: Double) -> Double {
        let phase = (seconds / 1.2 - Double(i) * 0.2).truncatingRemainder(dividingBy: 1)
        let p = phase < 0 ? phase + 1 : phase
        return p < 0.4 ? sin(p / 0.4 * .pi) : 0
    }
}

/// A closed Party choice or Spotlight in the story, the same on every phone: the options in the same style as
/// while voting, each once, with who voted, the emoji, the vote count and the one that went ahead marked,
/// then one line saying how it was decided.
struct ChoiceResultCard: View {
    let result: ChoiceResult
    @State private var expanded: Set<String> = []
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(result.decider.map { "\($0)'s call" } ?? "The table voted").font(.callout).bold()
            ForEach(result.rows) { row in rowView(row) }
            if !result.dmPick.isEmpty {
                Label("Let the DM pick: " + result.dmPick.joined(separator: ", "), systemImage: "dice")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(result.outcome).font(.callout).bold()
        }
        .padding(10)
        .background(.theme(.accent, 0.08), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private func rowView(_ row: ChoiceResult.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                OptionLetter(row.letter)
                VStack(alignment: .leading, spacing: 2) {
                    Text(expanded.contains(row.id) ? (row.full ?? row.text) : row.text).multilineTextAlignment(.leading)
                    if let a = row.author { Text("\(a)'s idea").font(.caption).foregroundStyle(.secondary) }
                    // At the largest text sizes the count and tick go under the text, so it keeps the width.
                    if dynamicType.isAccessibilitySize { marks(row) }
                }
                Spacer(minLength: 0)
                if !dynamicType.isAccessibilitySize { marks(row) }
            }
            .padding(10)
            .background(row.won ? .theme(.accent, 0.22) : .theme(.quietText, 0.15), in: RoundedRectangle(cornerRadius: 10))
            .opacity(row.won || !row.voters.isEmpty ? 1 : 0.6)
            if row.full != nil { WholeTextToggle(expanded: $expanded, id: row.id) }
            if !row.voters.isEmpty || !row.reactions.isEmpty {
                HStack(spacing: 8) {
                    if !row.voters.isEmpty {
                        Text(row.voters.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    ForEach(row.reactions, id: \.emoji) { r in
                        Text(r.count > 1 ? "\(r.emoji)\u{00D7}\(r.count)" : r.emoji).font(.caption)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }
}

extension ChoiceResultCard {
    /// The vote count and, on the one that went ahead, a tick.
    @ViewBuilder func marks(_ row: ChoiceResult.Row) -> some View {
        HStack(spacing: 6) {
            if !row.voters.isEmpty {
                Text("\(row.voters.count)")
                    .font(.caption.bold().monospacedDigit())
                    .oneLine()
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(.theme(.quietText, 0.2), in: Capsule())
                    .accessibilityLabel("\(row.voters.count) vote\(row.voters.count == 1 ? "" : "s")")
            }
            if row.won { Image(systemName: "checkmark.circle.fill").foregroundStyle(.theme(.accent)) }
        }
    }
}

/// Under a long option, which shows as its summary: "Show the whole option" / "Show less".
struct WholeTextToggle: View {
    @Binding var expanded: Set<String>
    let id: String
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 32

    var body: some View {
        let open = expanded.contains(id)
        Button(open ? "Show less" : "Show the whole option", systemImage: open ? "chevron.up" : "chevron.down") {
            withAnimation(.easeInOut(duration: 0.2)) {
                if open { expanded.remove(id) } else { expanded.insert(id) }
            }
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .oneLine()
        .padding(.leading, indent)                      // under the option's text, past its letter
    }
}
