import SwiftUI

// The anonymous stats screens: the one-time question, Settings > Privacy, "See what's shared" and the host's
// Table stats. What is counted and sent is in Core/TelemetryEvents.swift and Engine/Telemetry.swift.
// Each phone answers for itself (joined phones and test builds too). The question is asked once, after the
// player's first chapter, and never again on its own; nothing is counted before a yes, and saying no changes
// nothing else in the app.

/// Keeps the screens in step with the stats file.
@MainActor
final class StatsModel: ObservableObject {
    let stats: LocalTelemetry
    @Published private(set) var consent: StatsConsent

    init(stats: LocalTelemetry) {
        self.stats = stats
        consent = stats.consent
    }

    var sharing: Bool {
        get { consent == .sharing }
        set { answer(newValue ? .sharing : .notSharing) }
    }

    func answer(_ c: StatsConsent) {
        stats.setConsent(c)
        consent = c
    }

    func deleteLocal() {
        stats.deleteLocal()
        objectWillChange.send()
    }
}

/// The one-time question. Two equal buttons; it closes only when the player answers.
struct StatsQuestionView: View {
    @ObservedObject var model: StatsModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Help tune Adventure Together?")
                        .font(.title2.bold())
                    Text("Share anonymous stats, like how long pictures take and which settings you use. Never your story, names or pictures, and nothing that says who you are.")
                    Text("You can change this any time in Settings > Privacy.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    NavigationLink("See what's shared") { SharedStatsView(model: model) }
                    ButtonRow {
                        // The same size and look for both: neither answer is the "right" one.
                        Button { choose(.sharing) } label: { Text("Share stats").frame(maxWidth: .infinity) }
                            .pill()
                        Button { choose(.notSharing) } label: { Text("Don't share").frame(maxWidth: .infinity) }
                            .pill()
                    }
                }
                .padding()
            }
            .interactiveDismissDisabled()
        }
    }

    private func choose(_ c: StatsConsent) {
        model.answer(c)
        dismiss()
    }
}

/// Settings > Privacy.
struct PrivacySettingsView: View {
    @ObservedObject var model: StatsModel
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.windows) private var windows

    var body: some View {
        Form {
            Section {
                Toggle("Share stats", isOn: Binding(get: { model.sharing }, set: { model.sharing = $0 }))
                NavigationLink("See what's shared") { SharedStatsView(model: model) }
            } footer: {
                Text("Anonymous counts and rough timings only: which settings are used, how long pictures, replies and voices take, and what fails. Never your story, names, pictures or voice, and no ID. Nothing is counted while this is off, and turning it off deletes anything still waiting to be sent. Stats already sent can't be traced back to you, so they can't be picked out and deleted.")
            }
            if model.sharing {
                Section {
                    TextField("Address, like http://192.168.1.20:8791", text: $settings.statsAddress)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Send stats to") } footer: {
                    Text("Left empty, stats stay on this phone. Testers: the address you were given for the stats service.")
                }
            }
            Section {
                Button("Delete local stats", role: .destructive) {
                    windows.ask(Question(title: "Delete this phone's stats?",
                                         message: "Table stats start again from zero. Your answer about sharing stays.",
                                         choices: [.init(title: "Delete", role: .destructive) { model.deleteLocal() }, .cancel()]))
                }
            } footer: {
                Text("This phone keeps its own counts for 90 days, for Table stats.")
            }
        }
        .navigationTitle("Privacy")
    }
}

/// Exactly what was last sent, or what today would send so far.
struct SharedStatsView: View {
    @ObservedObject var model: StatsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(intro)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(shown)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("What's shared")
    }

    private var intro: String {
        let real = model.stats.shownAsShared() != nil
        switch (model.consent, real) {
        case (.sharing, true): return "The last day this phone sent (or today's so far), word for word. One summary is sent per day."
        case (.sharing, false): return "Nothing counted yet. A day looks like this made-up one: a short list of counts, nothing else."
        case (_, true): return "Nothing is counted or sent from this phone now. This is the last day it counted, word for word."
        case (_, false): return "Nothing is counted or sent from this phone. Shared, a day looks like this made-up one: a short list of counts, nothing else."
        }
    }

    private var shown: String {
        let batch = model.stats.shownAsShared() ?? model.stats.sample()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(batch)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

/// The host's own numbers from this phone, last 30 days: counted only while the phone shares stats.
struct TableStatsView: View {
    @ObservedObject var model: StatsModel

    /// What each table shows, in plain words.
    static let shown: [(title: String, event: StatsEvent, field: String)] = [
        ("Picture time", .picture, "paint"),
        ("Waiting for the picture queue", .picture, "wait"),
        ("Pictures by kind", .picture, "kind"),
        ("How pictures ended", .picture, "outcome"),
        ("Time to the DM's first words", .dmTurn, "firstWords"),
        ("Whole DM reply", .dmTurn, "total"),
        ("How DM replies ended", .dmTurn, "outcome"),
        ("Voice ready in", .voice, "ready"),
        ("How voices loaded", .voice, "outcome"),
        ("Features used", .feature, "name"),
    ]

    var body: some View {
        List {
            ForEach(Self.shown.indices, id: \.self) { i in
                let item = Self.shown[i]
                let rows = model.stats.breakdown(item.event, item.field)
                if !rows.isEmpty {
                    Section(item.title) {
                        ForEach(rows, id: \.value) { row in
                            LabeledContent(row.value, value: "\(row.count)")
                        }
                    }
                }
            }
        }
        .overlay {
            if Self.shown.allSatisfy({ model.stats.breakdown($0.event, $0.field).isEmpty }) {
                Text(model.consent == .sharing ? "Nothing counted in the last 30 days." : "Nothing is counted while Share stats is off (Settings > Privacy).")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Table stats")
    }
}
