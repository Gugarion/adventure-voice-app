import SwiftUI

/// "Body" on a character's page: a line per trait, what is only suggested, and the player's own corrections
/// (Engine/BodyPage.swift).
struct BodySection: View {
    let rows: [BodyPage.Row]
    let edit: (BodyPage.Row) -> Void
    let use: () -> Void
    let confirmAge: () -> Void
    var paintAgain: (() -> Void)?
    @AppStorage(BodyUnitChoice.feet) private var feet = BodyUnitChoice.isImperial
    @AppStorage(BodyUnitChoice.pounds) private var pounds = BodyUnitChoice.isImperial

    private var asksAge: Bool { rows.contains { $0.canConfirm } }

    var body: some View {
        Section {
            ForEach(rows) { r in
                if r.canEdit {
                    Button { edit(r) } label: {
                        HStack {
                            line(r)
                            Image(systemName: "pencil").foregroundStyle(.theme(.accent))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Change \(r.label.lowercased()): \(r.shown(feet: feet, pounds: pounds))\(r.isSuggested ? ", suggested" : "")")
                } else {
                    line(r).accessibilityElement(children: .combine)
                }
            }
            if rows.contains(where: { $0.source == .proposed && $0.key != "age" }) {
                Button("Use these", systemImage: "checkmark", action: use)
            }
            if asksAge { Button("Confirm age", systemImage: "checkmark.seal", action: confirmAge) }
            if let paintAgain {
                Button("Paint the reference sheet again", systemImage: "paintbrush", action: paintAgain)
            }
        } header: {
            Text("Body")
        } footer: {
            if rows.contains(where: { $0.isSuggested }) || asksAge {
                Text("Nobody has said what's marked as suggested." + (asksAge ? " An age only counts once you confirm it." : ""))
            }
        }
    }

    private func line(_ r: BodyPage.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(r.label).font(.caption).foregroundStyle(.secondary)
            Text(r.shown(feet: feet, pounds: pounds)).foregroundStyle(r.value == nil ? .secondary : .primary)
            if r.isSuggested { Text("Suggested").font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The units heights and weights are shown and typed in: each its own choice, kept on this phone. Until one is made they
/// follow the phone's region.
enum BodyUnitChoice {
    static let feet = "body.heightInFeet", pounds = "body.weightInPounds"
    static var isImperial: Bool { Locale.current.measurementSystem == .us }
}

/// A height or a weight as numbers, in the player's own units. `text` is the value to save, empty while there is none.
private struct MeasureSection: View {
    let row: BodyPage.Row
    @Binding var text: String
    @Binding var imperial: Bool
    @State private var first = ""
    @State private var second = ""

    private var isHeight: Bool { row.key == "height" }

    var body: some View {
        Section {
            Picker("Unit", selection: $imperial) {
                Text(isHeight ? "cm" : "kg").tag(false)
                Text(isHeight ? "ft and in" : "lb").tag(true)
            }
            .pickerStyle(.segmented)
            if isHeight && imperial {
                number("Feet", $first)
                number("Inches", $second)
            } else {
                number(isHeight ? "Centimetres" : imperial ? "Pounds" : "Kilograms", $first)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let value = row.value, BodyUnits.fields(row.key, value, imperial: imperial) == nil { Text("Now: \(value)") }
                if text.isEmpty { Text(BodyFacts.hint(row.key)) }
            }
        }
        .onAppear(perform: fill)
        // The same value in the other unit; nothing is saved differently until a number is typed.
        .onChange(of: imperial) { fill() }
    }

    private func number(_ label: String, _ value: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField("0", text: Binding(get: { value.wrappedValue }, set: { new in
                guard new != value.wrappedValue else { return }
                value.wrappedValue = new
                text = BodyUnits.typed(row.key, first, second, imperial: imperial) ?? ""
            }))
            .keyboardType(isHeight ? .numberPad : .decimalPad)
            .multilineTextAlignment(.trailing)
            .accessibilityLabel(label)
        }
    }

    private func fill() {
        guard let f = BodyUnits.fields(row.key, text, imperial: imperial) else { first = ""; second = ""; return }
        first = f.first
        second = f.second
    }
}

/// One body trait: picked from a list, typed, or both.
struct BodyFactSheet: View {
    let row: BodyPage.Row
    /// Saves it, or says why it can't be.
    let save: (String) -> String?
    @State private var text = ""
    @State private var problem: String?
    @AppStorage(BodyUnitChoice.feet) private var feet = BodyUnitChoice.isImperial
    @AppStorage(BodyUnitChoice.pounds) private var pounds = BodyUnitChoice.isImperial
    @Environment(\.dismiss) private var dismiss

    init(row: BodyPage.Row, save: @escaping (String) -> String?) {
        self.row = row
        self.save = save
        _text = State(initialValue: row.value ?? "")
    }

    private var choices: [String] { BodyFacts.choices(row.key) }
    private var typed: Bool { choices.isEmpty || row.key == "build" }

    var body: some View {
        NavigationStack {
            Form {
                if !choices.isEmpty {
                    Section {
                        ForEach(choices, id: \.self) { c in
                            Button { text = c; problem = nil } label: {
                                HStack {
                                    Text(c.prefix(1).uppercased() + c.dropFirst()).frame(maxWidth: .infinity, alignment: .leading)
                                    if picked(c) { Image(systemName: "checkmark").foregroundStyle(.theme(.accent)) }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(picked(c) ? .isSelected : [])
                        }
                    }
                }
                if BodyUnits.keys.contains(row.key) {
                    MeasureSection(row: row, text: $text, imperial: row.key == "height" ? $feet : $pounds)
                } else if typed {
                    Section {
                        TextField(row.label, text: $text, axis: .vertical).lineLimit(1...8)
                    } header: {
                        if !choices.isEmpty { Text("Or in your own words") }
                    } footer: {
                        Text(BodyFacts.hint(row.key))
                    }
                }
                if let problem {
                    Section { Text(problem).foregroundStyle(.theme(.alert)) }
                }
            }
            .navigationTitle(row.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        problem = save(text)
                        if problem == nil { dismiss() }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func picked(_ choice: String) -> Bool {
        BodyFacts.checked(row.key, choice).map { $0 == BodyFacts.checked(row.key, text) } ?? false
    }
}

/// Every character with body suggestions left: the player leaves out who shouldn't get theirs and takes the rest at once.
struct BodySuggestionsSheet: View {
    let people: [BodyPage.Suggestions]
    let use: ([String]) -> Void
    @State private var left: Set<String> = []
    @AppStorage(BodyUnitChoice.feet) private var feet = BodyUnitChoice.isImperial
    @AppStorage(BodyUnitChoice.pounds) private var pounds = BodyUnitChoice.isImperial
    @Environment(\.dismiss) private var dismiss

    private var taken: [String] { people.map(\.key).filter { !left.contains($0) } }

    var body: some View {
        NavigationStack {
            List {
                if people.isEmpty { Text("Nothing is suggested now.").foregroundStyle(.secondary) }
                Section {
                    ForEach(people) { p in
                        Toggle(isOn: Binding(get: { !left.contains(p.key) },
                                             set: { if $0 { left.remove(p.key) } else { left.insert(p.key) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name)
                                ForEach(p.rows) { r in
                                    Text("\(r.label): \(r.shown(feet: feet, pounds: pounds))").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } footer: {
                    if !people.isEmpty {
                        Text("Nobody has said these. Ages aren't here: confirm those on each character's page. No picture is painted again.")
                    }
                }
            }
            .navigationTitle("Body suggestions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use") {
                        use(taken)
                        dismiss()
                    }
                    .disabled(taken.isEmpty)
                    .accessibilityLabel("Use the suggestions that are on")
                }
            }
        }
    }
}
