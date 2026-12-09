import SwiftUI

// Changes over time on a look (Core/Dossier.swift): the look editor shows the look as first met, and below it each
// change in the story (an injury, a spell, ageing, a new outfit) with when it applies. A change is added here
// instead of rewriting the whole look, so earlier pictures and the DM's narration stay right.

/// The changes on one entry's timeline, with ending, making permanent and removing.
struct DossierChangesSection: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    @Binding var adding: Bool

    var body: some View {
        let current = session.visualGuide.entry(entry.key)
        let layers = (current?.layers ?? []).sorted { $0.start < $1.start }
        let now = session.storyNow
        Section {
            ForEach(layers) { l in
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.label).font(.caption.bold())
                    Text("\(l.type.label), \(l.lasts.label.lowercased()). \(DossierRules.span(l)).")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let words = Self.words(l) { Text(words).font(.caption) }
                    if l.pending == true {
                        Text("Waiting for the DM to show it in the story.").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button("Remove", systemImage: "trash", role: .destructive) { session.removeLayer(l.id, on: entry.key) }
                    if l.applies(at: now) && l.end == nil && l.lasts != .permanent {
                        Button("End now", systemImage: "stop.circle") { session.endLayer(l.id, on: entry.key) }
                        Button("Lasting", systemImage: "pin") { session.makeLayerPermanent(l.id, on: entry.key) }
                    }
                }
            }
            Button("Add a change", systemImage: "plus") { adding = true }
        } header: {
            Text("Changes over time")
        } footer: {
            Text(layers.isEmpty
                 ? "An injury, a spell, ageing or a new outfit goes here, from the moment it happens. Earlier pictures keep the look above."
                 : "Swipe a change to end it now, make it lasting, or remove it if it was a mistake.")
        }
    }

    /// What a change paints, in a line.
    static func words(_ l: LookLayer) -> String? {
        switch l.paint {
        case .swap: return (l.sets ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
        case .replace:
            let keeps = (l.keeps ?? []).isEmpty ? "" : " Keeps: \((l.keeps ?? []).joined(separator: ", "))."
            return (l.text ?? "") + keeps
        case .onTop, .restated: return l.text
        }
    }
}

/// A new change on someone's timeline, from now on.
struct AddChangeSheet: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    @State private var label = ""
    @State private var type: LookLayer.Kind = .injury
    @State private var lasts: LookLayer.Lasting = .temporary
    @State private var until = ""
    @State private var paint: LookLayer.Paint = .onTop
    @State private var text = ""
    @State private var setLines = ""
    @State private var keeps: Set<String> = []
    @Environment(\.dismiss) private var dismiss

    private var traitKeys: [String] {
        let keys = (session.visualGuide.entry(entry.key)?.anchorTraits ?? []).map(\.key).filter { $0 != "look" }
        return keys.isEmpty ? ["eyes", "hair", "face", "marks", "voice"] : keys
    }

    private var ready: Bool {
        guard !label.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        switch paint {
        case .swap: return !DossierRules.sets(fromLines: setLines).isEmpty
        default: return !text.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What happened") {
                    TextField("Such as: wolf bite on the left arm", text: $label)
                    Picker("Kind of change", selection: $type) {
                        ForEach(LookLayer.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    Picker("Lasts", selection: $lasts) {
                        ForEach(LookLayer.Lasting.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if lasts == .until { TextField("Until, such as: the curse is lifted", text: $until) }
                } footer: {
                    Text("Starts \(session.storyNow.label.lowercased()). End it or make it lasting later from the list.")
                }
                Section {
                    Picker("How it shows", selection: $paint) {
                        ForEach([LookLayer.Paint.onTop, .swap, .replace], id: \.self) { Text($0.label).tag($0) }
                    }
                    switch paint {
                    case .onTop:
                        TextField("Such as: a bloodied bandage on the left forearm", text: $text, axis: .vertical).lineLimit(2...5)
                    case .swap:
                        TextField("One per line, such as\neyes: amber wolf eyes", text: $setLines, axis: .vertical).lineLimit(2...6)
                    case .replace, .restated:
                        TextField("The whole new body, such as: a large black raven", text: $text, axis: .vertical).lineLimit(2...5)
                        ForEach(traitKeys, id: \.self) { key in
                            Toggle("Keeps the \(key)", isOn: Binding(get: { keeps.contains(key) },
                                                                     set: { if $0 { keeps.insert(key) } else { keeps.remove(key) } }))
                        }
                    }
                } footer: {
                    Text(Self.paintNote(paint))
                }
            }
            .navigationTitle("Add a change")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { add() }.disabled(!ready) }
            }
        }
    }

    static func paintNote(_ p: LookLayer.Paint) -> String {
        switch p {
        case .onTop: return "Added to the look as it is, such as a bandage, mud or a cloak."
        case .swap: return "Replaces only those parts of the look, so the rest stays exactly the same. It gets its own reference sheet."
        case .replace, .restated: return "A different body (a beast, a statue). Only what it keeps carries over. It gets its own reference sheet."
        }
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var l = LookLayer(id: "", label: label.trimmingCharacters(in: .whitespaces), type: type, start: session.storyNow,
                          lasts: lasts, paint: paint)
        if lasts == .until, !until.trimmingCharacters(in: .whitespaces).isEmpty { l.until = until.trimmingCharacters(in: .whitespaces) }
        switch paint {
        case .swap: l.sets = DossierRules.sets(fromLines: setLines)
        case .replace, .restated:
            l.text = t
            l.keeps = keeps.isEmpty ? nil : traitKeys.filter { keeps.contains($0) }
        case .onTop: l.text = t
        }
        session.setLayer(l, on: entry.key)
        dismiss()
    }
}
