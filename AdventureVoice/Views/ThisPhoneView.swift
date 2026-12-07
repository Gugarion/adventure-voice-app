import SwiftUI

/// Settings > On this phone: what this iPhone makes itself (natural voices, pictures, description tips), measured
/// from its own real runs; who runs the game (only "I run it" today); and what was used this month. Playing never
/// depends on any of it: a feature this phone doesn't make is skipped or made elsewhere, and the story goes on.
struct ThisPhoneView: View {
    @State private var facts = ThisPhone.facts
    @State private var trials = TrialStore.shared.trials(on: ThisPhone.facts.machine)
    @State private var usage = UsageStore.shared.usage()
    @State private var hosting = UsageStore.shared.hosting

    var body: some View {
        Form {
            Section {
                ForEach(OnDeviceFeature.allCases, id: \.self) { featureRow($0) }
            } header: { Text("Made on this phone") } footer: {
                Text("Times come from the voices and pictures this phone really makes, so they show up after its first few. Pictures painted smaller aren't timed. Playing never depends on this: when something isn't made here, the story carries on without it.")
            }
            Section("This phone") {
                LabeledContent("Memory", value: Self.gigabytes(facts.memoryMB))
                LabeledContent("Processors", value: "\(facts.processorCount)")
                LabeledContent("iOS", value: facts.osVersion)
                LabeledContent("Free storage", value: Self.gigabytes(facts.freeStorageMB))
            }
            Section {
                ForEach(HostingChoice.allCases, id: \.self) { hostingRow($0) }
            } header: { Text("Who runs the game") } footer: {
                Text("Only \"I run it\" is ready today. The others are coming later.")
            }
            Section {
                LabeledContent("Turns from the DM", value: "\(usage.turns)")
                LabeledContent("Pictures painted", value: "\(usage.pictures)")
                NavigationLink("Table stats") { TableStatsView(model: PhoneStats.model) }
            } header: { Text("This month") } footer: {
                Text("Counted on this phone, for your own information. Nothing is limited. Table stats has more, while you share stats (Settings > Privacy).")
            }
        }
        .navigationTitle("On this phone")
        .onAppear(perform: refresh)
    }

    private func refresh() {
        facts = ThisPhone.read()
        trials = TrialStore.shared.trials(on: facts.machine)
        usage = UsageStore.shared.usage()
        hosting = UsageStore.shared.hosting
    }

    // MARK: Features

    @ViewBuilder
    private func featureRow(_ f: OnDeviceFeature) -> some View {
        let a = ThisPhone.answer(f, facts: facts)
        let comingLater = f == .descriptionCheck && a.verdict != .notOnThisDevice     // no on-phone check exists yet
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(Self.name(f), value: comingLater ? "Coming later" : Self.verdict(a.verdict))
            if comingLater {
                note("Today the tips come from Claude over the internet.")
            } else {
                switch a.verdict {
                case .runsWell:
                    if let m = trials.timings.measured(f) { note(Self.measured(f, m)) }
                case .runsSlowly:
                    if let m = trials.timings.measured(f) { note(Self.measured(f, m)) }
                    note("It works, but slowly. Turn on \"Use it anyway\" to make it here; the story never waits for it.")
                case .notOnThisDevice:
                    note(a.reason.replacingOccurrences(of: "device", with: "phone"))
                    note("A host box can make it instead, and later a plan can too.")
                case .needsTrial:
                    note(a.reason.replacingOccurrences(of: "device", with: "phone"))
                    let n = trials.timings.count(f)
                    if n > 0 { note("Timed \(n) of \(MeasuredTimings.runsNeeded) so far.") }
                }
            }
        }
        if a.verdict == .runsSlowly {
            Toggle("Use it anyway", isOn: Binding(
                get: { trials.tryAnyway.contains(f) },
                set: { on in ThisPhone.setTryAnyway(f, on); refresh() }))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    static func name(_ f: OnDeviceFeature) -> String {
        switch f {
        case .neuralVoices: "Natural voices"
        case .pictures: "Pictures"
        case .descriptionCheck: "Description tips"
        }
    }

    static func verdict(_ v: CapabilityVerdict) -> String {
        switch v {
        case .runsWell: "Runs well"
        case .runsSlowly: "Runs slowly"
        case .notOnThisDevice: "Not on this phone"
        case .needsTrial: "Not timed yet"
        }
    }

    /// The measured time in plain words.
    static func measured(_ f: OnDeviceFeature, _ m: Double) -> String {
        switch f {
        case .neuralVoices:
            return m < 1
                ? "Makes speech about \(String(format: "%.1f", 1 / m)) times faster than it plays."
                : "Takes about \(String(format: "%.1f", m)) seconds to make each second of speech."
        case .pictures, .descriptionCheck:
            let s = Int(m.rounded())
            let each = f == .pictures ? "a picture" : "a check"
            return s >= 120 ? "About \(Int((m / 60).rounded())) minutes \(each)." : "About \(s) seconds \(each)."
        }
    }

    static func gigabytes(_ mb: Int) -> String { String(format: "%.1f GB", Double(mb) / 1024) }

    // MARK: Who runs the game

    @ViewBuilder
    private func hostingRow(_ choice: HostingChoice) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.hostingName(choice))
                Text(Self.hostingNote(choice)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if hosting == choice { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
        .foregroundStyle(choice.isAvailable ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
        .contentShape(Rectangle())
        .onTapGesture {
            guard choice.isAvailable else { return }
            UsageStore.shared.choose(choice)
            refresh()
        }
        .accessibilityAddTraits(choice.isAvailable ? AccessibilityTraits.isButton : AccessibilityTraits())
    }

    static func hostingName(_ c: HostingChoice) -> String {
        switch c {
        case .weRunIt: "We run it"
        case .mixed: "Mixed"
        case .iRunIt: "I run it"
        }
    }

    static func hostingNote(_ c: HostingChoice) -> String {
        switch c {
        case .weRunIt: "The app's own service runs the storyteller, pictures and voices for you. Coming later."
        case .mixed: "Your own equipment runs some parts and the app's service the rest. Coming later."
        case .iRunIt: "Your own key, this phone, and your PC or host box if you have one. How the app works today."
        }
    }
}

/// Settings > On this phone in a window of its own, for a notice that says something isn't made on this phone.
struct ThisPhoneWindow: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ThisPhoneView()
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}

extension Windows {
    /// A tap asked for something this phone doesn't make right now (on-phone pictures, a natural voice): says so in
    /// a short notice, with a way to Settings > On this phone. The story goes on behind it. Automatic pictures and
    /// voices never come here: they stay silent.
    @MainActor func explainHeld(_ feature: OnDeviceFeature) {
        ask(Question(title: "Not on this phone", message: feature.heldNotice,
                     choices: [.init(title: "Open On this phone") { show { ThisPhoneWindow() } }, .cancel("OK")],
                     alert: true))
    }
}
