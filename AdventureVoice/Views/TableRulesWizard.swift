import SwiftUI

/// The table rules a page at a time: first what decides outcomes (story only, fate checks or house rules), then a
/// slider for each rule, stopping only on its named stops, and a box on every page for anything else in the
/// player's own words. Offered (never required) when a new story is set up, and opened again at any page from
/// the Table rules page (TableRulesPage). Nothing is kept until Save; Cancel leaves the rules as they were.
/// Only the host's phone has it: a joined phone doesn't run the story, so it has nothing to change.
struct TableRulesWizard: View {
    let save: (TableRules) -> Void
    @State private var rules: TableRules
    @State private var words: [TableRules.Page: String]     // typed freely; tidied when saved
    @State private var page = 0
    @State private var houseRules: String                    // typed freely; never cut, Save waits until it fits
    @Environment(\.dismiss) private var dismiss

    /// `start`: the page it opens on (the Table rules page opens it at the section the host is changing).
    init(rules: TableRules, start: TableRules.Page = .rules, save: @escaping (TableRules) -> Void) {
        self.save = save
        _rules = State(initialValue: rules)
        _page = State(initialValue: TableRules.Page.allCases.firstIndex(of: start) ?? 0)
        _words = State(initialValue: Dictionary(uniqueKeysWithValues: TableRules.notePages.map { ($0, rules.note($0)) }))
        _houseRules = State(initialValue: rules.houseRulesText)
    }

    /// The house rules are too long to keep, so Save waits until they're shortened.
    private var houseRulesTooLong: Bool {
        rules.choice == .houseRules && houseRules.trimmingCharacters(in: .whitespacesAndNewlines).count > TableRules.maxHouseRulesLength
    }

    private let pages = TableRules.Page.allCases
    private var current: TableRules.Page { pages[page] }

    var body: some View {
        NavigationStack {
            Form {
                if current == .rules { rulesPage } else { dialsPage }
            }
            .navigationTitle(current.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: finish).disabled(cantSave) }
            }
            .safeAreaInset(edge: .bottom) { pager }
        }
    }

    /// The Rules page: one choice, then what that choice needs (how often fate is drawn, or the house rules).
    @ViewBuilder private var rulesPage: some View {
        Section {
            Picker("Rules", selection: Binding(get: { rules.choice }, set: { rules.choose($0) })) {
                ForEach(TableRules.System.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("What decides how things turn out")
        } footer: {
            Text(rules.choice.about)
        }
        if rules.choice == .fateChecks, let fate = TableRules.dial("fate") {
            Section {
                Picker("How often", selection: Binding(get: { rules.stop(fate.id) }, set: { rules.set(fate.id, to: $0) })) {
                    ForEach(1..<fate.stops.count, id: \.self) { Text(fate.stops[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("How often")
            } footer: {
                Text("Big moments: only when a lot is at stake. Often: whenever the outcome is in doubt. Everyone sees what was drawn under the move.")
            }
        }
        if rules.choice == .houseRules {
            Section {
                TextField("e.g. Anyone can spend a token once a session to change one detail of a scene.", text: $houseRules, axis: .vertical)
                    .lineLimit(4...12)
                HouseRulesCounter(count: houseRules.trimmingCharacters(in: .whitespacesAndNewlines).count)
            } header: {
                Text("Your house rules")
            } footer: {
                Text("The DM follows these with every turn.")
            }
        }
    }

    /// Any other page: its sliders and a box for the table's own words.
    @ViewBuilder private var dialsPage: some View {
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
            TextField("Type here, or tap an idea below", text: Binding(
                get: { words[current] ?? "" }, set: { words[current] = $0 }), axis: .vertical)
                .lineLimit(3...8)
            TurnLimitCounter(text: words[current] ?? "", limit: TableRules.maxNoteLength)
        } header: {
            Text(TableRuleHints.question(current))
        } footer: {
            if dials.isEmpty { Text(Self.about(current)) }
        }
        let ideas = TableRuleHints.ideas(current).filter { !(words[current] ?? "").contains($0) }
        if !ideas.isEmpty {
            Section {
                ForEach(ideas, id: \.self) { idea in
                    Button { words[current] = TableRuleHints.adding(idea, to: words[current] ?? "") } label: {
                        Label(idea, systemImage: "plus.circle").multilineTextAlignment(.leading)
                    }
                }
            } header: {
                Text("Ideas")
            } footer: {
                Text("Tap one to add it to your words, then change it however you like. Leave the box empty to let the DM decide.")
            }
        }
    }

    /// The pages whose words are too long to save.
    private var tooLongPages: [TableRules.Page] {
        TableRules.notePages.filter {
            TypedText.isOverLimit((words[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines), limit: TableRules.maxNoteLength)
        }
    }

    private var cantSave: Bool { houseRulesTooLong || !tooLongPages.isEmpty }

    /// Which other page keeps Save off; the open page's own counter says so for itself.
    private var tooLongElsewhere: String? {
        let first: [TableRules.Page] = houseRulesTooLong ? [.rules] : []
        let titles = (first + tooLongPages).filter { $0 != current }.map(\.title)
        return titles.isEmpty ? nil : "Too long to save: \(titles.joined(separator: ", ")). Shorten the words there first."
    }

    /// Back and Next between the pages; the last page saves.
    private var pager: some View {
        VStack(spacing: 6) {
            if let tooLongElsewhere {
                Text(tooLongElsewhere).font(.footnote).foregroundStyle(.theme(.alert))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            pagerButtons
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var pagerButtons: some View {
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
                Button("Save", action: finish).pill(prominent: true).disabled(cantSave)
            }
        }
    }

    private func finish() {
        var r = rules
        for p in TableRules.notePages { r.setNote(words[p] ?? "", for: p) }
        // Too long: with House rules chosen, Save is off until they're shortened; otherwise the saved ones stay.
        if !r.setHouseRules(houseRules) && r.choice == .houseRules { return }
        save(r)
        dismiss()
    }

    /// What each page is about, in a line.
    static func about(_ page: TableRules.Page) -> String {
        switch page {
        case .rules: "What decides how things turn out."
        case .story: "How the story moves and feels, and who steers it."
        case .challenge: "How hard things are, and what going wrong costs."
        case .content: "Anything to keep out of the story, or to handle gently. Each player's own limits are under My character."
        case .table: "How the DM plays a table of several players."
        case .narration: "How the DM writes each turn."
        }
    }
}

/// How long the house rules are, out of how long they may be; past that, how much to cut. Nothing is cut for them.
private struct HouseRulesCounter: View {
    let count: Int

    var body: some View {
        let over = count - TableRules.maxHouseRulesLength
        Text(over > 0 ? "\(over.formatted()) characters too long: shorten them to save."
                      : "\(count.formatted()) of \(TableRules.maxHouseRulesLength.formatted()) characters")
            .font(.caption)
            .foregroundStyle(over > 0 ? .theme(.alert) : .theme(.quietText))
            .frame(maxWidth: .infinity, alignment: .trailing)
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
