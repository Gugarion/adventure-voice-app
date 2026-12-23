import SwiftUI

/// A check-in under the DM's turn: "Mara is about to dive behind the wall." The player says OK, picks an
/// alternative or says what their character does instead. Everyone else sees whose call it is.
struct YourCallCard: View {
    let character: String
    let player: String
    let text: String
    let alternatives: [TurnOption]
    let mine: Bool
    var busy = false
    var canGoOn = false
    let answer: (String) -> Bool                // false: it couldn't go, and typed words stay in the box
    var goOn: () -> Void = {}
    @State private var instead = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(mine ? "Your call" : "\(player)'s call").font(.caption).bold().foregroundStyle(.secondary)
            Text(text).font(.callout)
            if mine {
                Button("OK", systemImage: "checkmark") { _ = answer("OK") }
                    .pill(prominent: true)
                    .disabled(busy)
                ForEach(alternatives, id: \.letter) { o in
                    Button { _ = answer("\(o.letter)) \(o.text)") } label: {
                        HStack(alignment: .top) {
                            OptionLetter(o.letter)
                            Text(o.text).multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(10)
                        .background(.theme(.quietText, 0.15), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                HStack {
                    TextField("Or what \(character) does instead", text: $instead, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                    Button("Send") { if answer(instead) { instead = "" } }
                        .disabled(busy || instead.trimmingCharacters(in: .whitespaces).isEmpty || TypedText.isOverLimit(instead))
                }
                .font(.callout)
                TurnLimitCounter(text: instead)
            } else {
                Text("The story waits for \(player) to decide.").font(.caption).foregroundStyle(.secondary)
                if canGoOn {
                    Button { goOn() } label: { FitLabel.goOn() }
                        .pill().disabled(busy)
                }
            }
        }
        .padding(10)
        .background(.theme(.accent, 0.1), in: RoundedRectangle(cornerRadius: 12))
        .waitingGlow(mine && !busy)
    }
}

/// "That's not what Mara would do." A fix to how they were written applies at once; a fix to what happened
/// works only on the latest turn, before anyone has acted on it.
struct RetouchSheet: View {
    let character: String
    let canChangeOutcome: Bool
    let send: (_ fix: String, _ outcome: Bool) -> Bool      // false: it couldn't go, and the words stay on screen
    @Environment(\.dismiss) private var dismiss
    @State private var fix = ""
    @State private var outcome = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Mara would never beg; she'd stay cold and polite", text: $fix, axis: .vertical)
                        .lineLimit(2...6)
                    TurnLimitCounter(text: fix)
                } header: {
                    Text("What would \(character) do or be like?")
                }
                Section {
                    Picker("Fix", selection: $outcome) {
                        Text("How it's told (words, manner, motive)").tag(false)
                        Text("What happened").tag(true)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .disabled(!canChangeOutcome)
                } footer: {
                    Text(canChangeOutcome
                         ? "How it's told is revised at once and marked as revised. What happened can change only on the latest turn: the DM writes it again, and anyone whose move it takes back is asked first."
                         : "This passage is revised at once and marked as revised. What happened can change only on the latest turn before anyone acts on it; for anything older, the DM carries the fix forward, or the host can step back.")
                }
            }
            .navigationTitle("Revise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { if send(fix, outcome && canChangeOutcome) { dismiss() } }
                        .disabled(fix.trimmingCharacters(in: .whitespaces).isEmpty || TypedText.isOverLimit(fix))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A character's arc card: want, flaw or fear, a line they won't cross, a bond with each other character.
/// Offered when a character is made (skippable), and editable by its player at any time.
struct ArcCardEditor: View {
    let character: String
    let others: [(id: UUID, name: String)]
    let card: ArcCard?
    var suggested: ArcCard? = nil       // from their character interview, until they write their own
    let save: (ArcCard?) -> Bool         // false: it couldn't go, and the card stays open
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ArcCard()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What \(character) wants most", text: $draft.want, axis: .vertical)
                    TextField("A flaw or a fear", text: $draft.flaw, axis: .vertical)
                    TextField("A line they won't cross, e.g. never kills", text: $draft.line, axis: .vertical)
                    if TableMove.arc(draft).isOverLimit {
                        Text(TypedText.tooLong).font(.footnote).foregroundStyle(.theme(.alert))
                    }
                } footer: {
                    Text("About once a chapter the DM puts one of these to the test, with options to hold, bend or sidestep. If \(character) acts against the card, the DM asks once whether they're changing or it was a slip. Only you change the card.")
                }
                if !others.isEmpty {
                    Section("Bonds") {
                        ForEach(others, id: \.id) { o in
                            TextField("With \(o.name)", text: Binding(
                                get: { draft.bonds[o.id.uuidString] ?? "" },
                                set: { draft.bonds[o.id.uuidString] = $0.isEmpty ? nil : $0 }), axis: .vertical)
                        }
                    }
                }
            }
            .navigationTitle("\(character)'s arc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(card == nil ? "Skip for now" : "Cancel") {
                        if card == nil { _ = save(nil) }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if save(draft) { dismiss() } }
                        .disabled(TableMove.arc(draft).isOverLimit)
                }
            }
            .onAppear { draft = card ?? suggested ?? ArcCard() }
        }
        .interactiveDismissDisabled(card == nil)
    }
}
