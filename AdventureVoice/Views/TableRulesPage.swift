import SwiftUI

// One Table rules page, the same on every phone: turns and votes, the shared screen's sound, then the wizard's
// pages (Rules, Story, Challenge, Content, Table, Narration) with Your call, Open world and the table's content
// limits where they belong. The host changes everything here (a wizard page opens at that page); a joined phone
// sees the values and keeps its own controls (ask the table to change the style, I'm in the room).

/// What the page shows. Plain data, so the layout gallery can draw it without a table.
struct TableRulesValues {
    var rules: TableRules?
    var multiplayer: Bool
    var mode: Party.Mode
    var style: TableStyle
    var voteLimit: Int?
    var hiddenVotes: Bool
    var tableMood: Bool
    var turnHours: Int?              // nil: not shown (nobody plays on their own time)
    var yourCall: Bool
    var ceiling: [String: Int]       // the content limits for the whole table
}

extension TableRulesValues {
    /// A joined phone's values, as the host's table sends them.
    init(guest s: TableState) {
        self.init(rules: s.tableRules, multiplayer: true, mode: s.mode, style: s.style ?? .party, voteLimit: s.voteLimit,
                  hiddenVotes: s.hiddenVotes == true, tableMood: s.tableMood == true, turnHours: nil,
                  yourCall: s.yourCall != false, ceiling: s.ceiling ?? [:])
    }
}

/// The host's powers on the page. A joined phone has none of them.
struct TableRulesChanges {
    var mode: (Party.Mode) -> Void
    var voteLimit: (Int?) -> Void
    var hiddenVotes: (Bool) -> Void
    var tableMood: (Bool) -> Void
    var turnHours: (Int) -> Void
    var yourCall: (Bool) -> Void
    var ceiling: (ContentDial, Int?) -> Void
    var openWorld: (Bool) -> Void
    var save: (TableRules) -> Void
    var wizardClosed: () -> Void = {}       // the host may want the new rules used at once (Apply now)
}

struct TableRulesPage: View {
    let values: TableRulesValues
    let host: TableRulesChanges?            // nil on a joined phone
    let proposeStyle: (TableStyle) -> Void
    var sound: AnyView? = nil               // the shared screen's sound: the host's choice, or a guest's "I'm in the room"
    @State private var pickingStyle = false
    @State private var changing: TableRules.Page?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if values.multiplayer { turnsAndVotes }
                if let sound { sound }
                if rules == nil { noRulesYet }
                ForEach(TableRules.Page.allCases) { page in pageSection(page) }
                if host == nil {
                    Section {} footer: { Text("Only the host changes these.") }
                }
            }
            .navigationTitle("Table rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .window(isPresented: $pickingStyle) { StylePicker(current: values.style, propose: proposeStyle) }
            .window(item: $changing, onDismiss: host?.wizardClosed) { page in
                TableRulesWizard(rules: values.rules ?? TableRules(), start: page, save: host?.save ?? { _ in })
            }
        }
    }

    // MARK: Turns and votes (a table with friends)

    @ViewBuilder private var turnsAndVotes: some View {
        Section {
            if let host {
                Picker("Right now", selection: Binding(get: { values.mode }, set: host.mode)) {
                    ForEach(Party.Mode.allCases) { Text($0.label).tag($0) }
                }
            } else {
                LabeledContent("Right now", value: values.mode.label)
            }
        } header: {
            Text("Turns and votes")
        } footer: {
            Text(values.mode.explanation + " The DM changes this as the story needs.")
        }
        Section {
            Button { pickingStyle = true } label: {
                LabeledContent("Table style", value: values.style.label)
            }
            if let host {
                Picker("Time limit for votes", selection: Binding(get: { values.voteLimit }, set: host.voteLimit)) {
                    Text("None, wait for everyone").tag(Int?.none)
                    ForEach([2, 5, 10, 30], id: \.self) { Text("\($0) minutes").tag(Int?.some($0)) }
                }
                Toggle("Hide votes until everyone has voted", isOn: Binding(get: { values.hiddenVotes }, set: host.hiddenVotes))
                Toggle("Table mood line", isOn: Binding(get: { values.tableMood }, set: host.tableMood))
                if let hours = values.turnHours {
                    Picker("Each round, on their own time", selection: Binding(get: { hours }, set: host.turnHours)) {
                        ForEach(TableRoundRules.choices, id: \.self) { Text(TableRoundRules.label($0)).tag($0) }
                        if !TableRoundRules.choices.contains(hours) { Text(TableRoundRules.label(hours)).tag(hours) }
                    }
                }
            } else {
                LabeledContent("Time limit for votes", value: values.voteLimit.map { "\($0) minutes" } ?? "None, waits for everyone")
                LabeledContent("Votes", value: values.hiddenVotes ? "Hidden until everyone has voted" : "Shown as they come in")
                LabeledContent("Table mood line", value: values.tableMood ? "On" : "Off")
            }
        } footer: {
            Text(host != nil ? "A new style is put to the players first. You can always go on without anyone who hasn't voted."
                             : "You can ask the table to change the style.")
        }
    }

    // MARK: The wizard's pages

    /// The rules the table chose; a record holding only Open world is still "no rules yet".
    private var rules: TableRules? { TableRules.chosen(values.rules) }

    private var noRulesYet: some View {
        Section {
            Text("No table rules yet. The DM plays by its own judgement.").foregroundStyle(.secondary)
            if host != nil {
                Button("Set the table rules...") { changing = .rules }
            }
        }
    }

    @ViewBuilder private func pageSection(_ page: TableRules.Page) -> some View {
        if page == .table {
            Section {
                ruleRows(page)
                tableSettings
                changeButton(page)
            } header: {
                Text(page.title)
            } footer: {
                Text("Your call: before a character does something big their player didn't pick, the DM checks with that player first, and any player can have a passage revised. Open world: everyone sees what can be learned about every name in the world, not only what their own character knows. The DM's secrets stay hidden either way.")
            }
        } else if rules != nil {
            Section {
                ruleRows(page)
                changeButton(page)
            } header: {
                Text(page.title)
            } footer: {
                Text(TableRulesWizard.about(page))
            }
        }
        if page == .content { tableLimits }
    }

    /// The page's values and the table's own words for it.
    @ViewBuilder private func ruleRows(_ page: TableRules.Page) -> some View {
        if let rules {
            ForEach(rules.shown(page), id: \.title) { LabeledContent($0.title, value: $0.value) }
            let words = rules.words(page)
            if !words.isEmpty { Text(words).font(.callout) }
        }
    }

    /// The host opens the wizard at this page; its live values above change only through it.
    @ViewBuilder private func changeButton(_ page: TableRules.Page) -> some View {
        if host != nil, rules != nil {
            Button("Change...") { changing = page }
                .accessibilityLabel("Change \(page.title)")
        }
    }

    /// Your call and Open world: live switches on the host, values on a joined phone.
    @ViewBuilder private var tableSettings: some View {
        let open = values.rules?.isOpenWorld ?? false
        if let host {
            Toggle("Your call", isOn: Binding(get: { values.yourCall }, set: host.yourCall))
            Toggle("Open world", isOn: Binding(get: { open }, set: host.openWorld))
        } else {
            LabeledContent("Your call", value: values.yourCall ? "On" : "Off")
            LabeledContent("Open world", value: open ? "On" : "Off")
        }
    }

    /// The content limits for the whole table: the host sets them at a table with friends; a joined phone sees
    /// the ones that are set.
    @ViewBuilder private var tableLimits: some View {
        if let host, values.multiplayer {
            Section {
                ForEach(ContentDial.allCases) { d in
                    DialPicker(title: d.label, level: Binding(get: { values.ceiling[d.rawValue] }, set: { host.ceiling(d, $0) }),
                               unsetLabel: "No limit")
                }
            } header: {
                Text("Content limits for the whole table")
            } footer: {
                Text("The story plays at the strictest of these and the limits of the players who are here. Each player's own limits are under My character.")
            }
        } else if host == nil, !values.ceiling.isEmpty {
            Section {
                ForEach(ContentDial.allCases) { d in
                    if let level = values.ceiling[d.rawValue], ContentDial.levels.indices.contains(level) {
                        LabeledContent(d.label, value: ContentDial.levels[level].capitalized)
                    }
                }
            } header: {
                Text("Content limits for the whole table")
            } footer: {
                Text("Your own limits are under My character.")
            }
        }
    }
}
