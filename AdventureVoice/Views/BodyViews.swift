import SwiftUI

/// The look on a character's page: a line per fact, which of them nobody has said, and the player's own corrections
/// (Engine/LookPage.swift).
struct LookSection: View {
    let rows: [LookPage.Row]
    let edit: (LookPage.Row) -> Void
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
                    .accessibilityLabel("Change \(r.label.lowercased()): \(r.shown(feet: feet, pounds: pounds))\(r.mark.map { ", " + $0.lowercased() } ?? "")")
                } else {
                    line(r).accessibilityElement(children: .combine)
                }
            }
            if asksAge { Button("Confirm age", systemImage: "checkmark.seal", action: confirmAge) }
            if let paintAgain {
                Button("Paint the reference sheet again", systemImage: "paintbrush", action: paintAgain)
            }
        } header: {
            Text("Look when first met")
        } footer: {
            if rows.contains(where: { $0.mark != nil }) || asksAge {
                Text("The app filled in what's marked as suggested. Tap a line to change it." + (asksAge ? " An age only counts once you confirm it." : ""))
            }
        }
    }

    private func line(_ r: LookPage.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(r.label).font(.caption).foregroundStyle(.secondary)
            Text(r.shown(feet: feet, pounds: pounds)).foregroundStyle(r.value == nil ? .secondary : .primary)
            if let mark = r.mark { Text(mark).font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What saving a description would change, line by line, before it's saved.
struct LookPreviewSection: View {
    let preview: LookPage.Preview
    @Binding var placed: [String: String]

    private static let places = LookFacts.keys.filter { !BodyFacts.keys.contains($0) }

    var body: some View {
        Section {
            ForEach(preview.lines) { l in
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.label).font(.caption).foregroundStyle(.secondary)
                    Text(l.now ?? "Taken away").foregroundStyle(l.now == nil ? .secondary : .primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            ForEach(preview.left, id: \.self) { words in
                Picker(selection: Binding(get: { placed[words] ?? "marks" }, set: { placed[words] = $0 })) {
                    ForEach(Self.places, id: \.self) { Text(LookPage.Row(key: $0, source: .stated, canEdit: false).label).tag($0) }
                    Text("Leave out").tag("")
                } label: {
                    Text(words)
                }
            }
        } header: {
            Text("What this changes")
        } footer: {
            if !preview.left.isEmpty { Text("Choose where the words with a menu belong.") }
        }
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
    let row: LookPage.Row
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

/// One line of a look: picked from a list, typed, or both.
struct LookLineSheet: View {
    let row: LookPage.Row
    /// Saves it, or says why it can't be.
    let save: (String) -> String?
    @State private var text = ""
    @State private var problem: String?
    @AppStorage(BodyUnitChoice.feet) private var feet = BodyUnitChoice.isImperial
    @AppStorage(BodyUnitChoice.pounds) private var pounds = BodyUnitChoice.isImperial
    @Environment(\.dismiss) private var dismiss

    init(row: LookPage.Row, save: @escaping (String) -> String?) {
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
                        Text(row.isBody ? BodyFacts.hint(row.key) : "Only this, in plain words for the painter. Leave it empty to take it away.")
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
                    .disabled(row.isBody && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func picked(_ choice: String) -> Bool {
        BodyFacts.checked(row.key, choice).map { $0 == BodyFacts.checked(row.key, text) } ?? false
    }
}
