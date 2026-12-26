import SwiftUI

/// "Body" on a character's page: a line per trait, what is only suggested, and the player's own corrections
/// (Engine/BodyPage.swift).
struct BodySection: View {
    let rows: [BodyPage.Row]
    let edit: (BodyPage.Row) -> Void
    let use: () -> Void
    let confirmAge: () -> Void
    var paintAgain: (() -> Void)?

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
                    .accessibilityLabel("Change \(r.label.lowercased()): \(r.shown)\(r.isSuggested ? ", suggested" : "")")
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
            Text(r.shown).foregroundStyle(r.value == nil ? .secondary : .primary)
            if r.isSuggested { Text("Suggested").font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One body trait: picked from a list, typed, or both.
struct BodyFactSheet: View {
    let row: BodyPage.Row
    /// Saves it, or says why it can't be.
    let save: (String) -> String?
    @State private var text = ""
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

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
                if typed {
                    Section {
                        TextField(row.label, text: $text, axis: .vertical).lineLimit(1...3)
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
            .onAppear { if text.isEmpty { text = row.value ?? "" } }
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
