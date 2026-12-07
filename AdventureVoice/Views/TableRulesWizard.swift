import SwiftUI

/// The table rules a page at a time: a slider for each rule, stopping only on its named stops, and a box on every
/// page for anything else in the player's own words. Offered (never required) when a new story is set up, and
/// opened again from the story's menu. Nothing is kept until Save; Cancel leaves the rules as they were.
/// Only the host's phone has it: a joined phone doesn't run the story, so it has nothing to change.
struct TableRulesWizard: View {
    let save: (TableRules) -> Void
    @State private var rules: TableRules
    @State private var words: [TableRules.Page: String]     // typed freely; tidied when saved
    @State private var page = 0
    @Environment(\.dismiss) private var dismiss

    init(rules: TableRules, save: @escaping (TableRules) -> Void) {
        self.save = save
        _rules = State(initialValue: rules)
        _words = State(initialValue: Dictionary(uniqueKeysWithValues: TableRules.Page.allCases.map { ($0, rules.note($0)) }))
    }

    private let pages = TableRules.Page.allCases
    private var current: TableRules.Page { pages[page] }

    var body: some View {
        NavigationStack {
            Form {
                let dials = TableRules.dials.filter { $0.page == current }
                if !dials.isEmpty {
                    Section {
                        ForEach(dials) { d in
                            DialSlider(dial: d, stop: Binding(get: { rules.stop(d.id) }, set: { rules.set(d.id, to: $0) }))
                        }
                    } footer: {
                        Text(Self.about(current))
                    }
                }
                Section {
                    TextField("Anything else, in your own words", text: Binding(
                        get: { words[current] ?? "" },
                        set: { words[current] = String($0.prefix(TableRules.maxNoteLength)) }), axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("In your words")
                } footer: {
                    if dials.isEmpty { Text(Self.about(current)) }
                }
            }
            .navigationTitle(current.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: finish) }
            }
            .safeAreaInset(edge: .bottom) { pager }
        }
    }

    /// Back and Next between the pages; the last page saves.
    private var pager: some View {
        HStack {
            Button("Back") { page -= 1 }
                .pill()
                .disabled(page == 0)
            Spacer()
            Text("\(page + 1) of \(pages.count)").font(.footnote).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.5)          // gives way to the buttons at large text
            Spacer()
            if page < pages.count - 1 {
                Button("Next") { page += 1 }.pill(prominent: true)
            } else {
                Button("Save", action: finish).pill(prominent: true)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func finish() {
        var r = rules
        for p in pages { r.setNote(words[p] ?? "", for: p) }
        save(r)
        dismiss()
    }

    /// What each page is about, in a line.
    static func about(_ page: TableRules.Page) -> String {
        switch page {
        case .story: "How the story moves and feels, and who steers it."
        case .challenge: "How hard things are, and what going wrong costs."
        case .content: "Anything to keep out of the story, or to handle gently. Each player's own limits are under My character."
        case .table: "How the DM plays a table of several players."
        case .narration: "How the DM writes each turn."
        }
    }
}

/// One rule: its name and current stop, and a slider that only stops on the named stops.
private struct DialSlider: View {
    let dial: TableRules.Dial
    @Binding var stop: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(dial.title, value: dial.stops[stop])
            Slider(value: Binding(get: { Double(stop) }, set: { stop = Int($0.rounded()) }),
                   in: 0...Double(dial.stops.count - 1), step: 1)
                .accessibilityLabel(dial.title)
                .accessibilityValue(dial.stops[stop])
            HStack(alignment: .top) {
                Text(dial.stops[0])
                Spacer(minLength: 16)
                Text(dial.stops[dial.stops.count - 1]).multilineTextAlignment(.trailing)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }
}
