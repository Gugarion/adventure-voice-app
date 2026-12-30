import SwiftUI

// Changes over time on a look (Core/Dossier.swift): the look editor shows the look as first met, and below it each
// change in the story (an injury, a spell, ageing, a new outfit) with when it applies. A change is added here
// instead of rewriting the whole look, so earlier pictures and the DM's narration stay right.

/// The changes on one entry's timeline, with ending, making permanent and removing.
struct DossierChangesSection: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    @Binding var adding: Bool
    @Environment(\.windows) private var windows

    var body: some View {
        let current = session.visualGuide.entry(entry.key)
        let layers = (current?.layers ?? []).filter { $0.secret != true }.sorted { $0.start < $1.start }   // a DM secret is a spoiler
        let now = session.storyNow
        Section {
            ForEach(layers) { l in
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.label).font(.caption.bold())
                    Text("\(l.type.label), \(l.lasts.label.lowercased()). \(DossierRules.span(l)).")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let words = Self.words(l) { Text(words).font(.caption) }
                    if session.sheetFailed(entry.key, layer: l.id) {
                        Text("Its picture didn't come out right.").font(.caption.bold()).foregroundStyle(.theme(.alert))
                    }
                }
                .rowActions(l.label, actions(l, now: now))
            }
            Button("Add a change", systemImage: "plus") { adding = true }
        } header: {
            Text("Changes over time")
        } footer: {
            if layers.isEmpty {
                Text("An injury, a spell, ageing or a new outfit goes here, from the moment it happens. Earlier pictures keep the look above.")
            }
        }
    }

    /// Paint again after a failed sheet; End now and Make it lasting while a change applies and has no end yet;
    /// Remove always.
    private func actions(_ l: LookLayer, now: StoryMoment) -> [RowAction] {
        var out: [RowAction] = []
        if session.sheetFailed(entry.key, layer: l.id) {
            out.append(RowAction(title: "Paint again", systemImage: "paintbrush") {
                if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
                session.paintAgain(entry.key, layer: l.id)
            })
        }
        if l.applies(at: now) && l.end == nil && l.lasts != .permanent {
            out.append(RowAction(title: "End now", systemImage: "stop.circle") { session.endLayer(l.id, on: entry.key) })
            out.append(RowAction(title: "Make it lasting", systemImage: "pin") { session.makeLayerPermanent(l.id, on: entry.key) })
        }
        out.append(.remove(ask: "Remove this change?", message: "Use this for a mistake. To stop a change from now on, use End now.") {
            session.removeLayer(l.id, on: entry.key)
        })
        return out
    }

    /// What a change paints, in a line.
    static func words(_ l: LookLayer) -> String? {
        switch l.paint {
        case .swap: return (l.sets ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
        case .replace:
            let keeps = (l.keeps ?? []).isEmpty ? "" : " Keeps: \((l.keeps ?? []).joined(separator: ", "))."
            return (l.text ?? "") + keeps
        case .onTop: return l.text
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
        let keys = (session.visualGuide.entry(entry.key)?.traits ?? []).map(\.key).filter { $0 != "look" && $0 != "chest" }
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
                    case .replace:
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
        case .replace: return "A different body (a beast, a statue). Only what it keeps carries over. It gets its own reference sheet."
        }
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var l = LookLayer(id: "", label: label.trimmingCharacters(in: .whitespaces), type: type, start: session.storyNow,
                          lasts: lasts, paint: paint)
        if lasts == .until, !until.trimmingCharacters(in: .whitespaces).isEmpty { l.until = until.trimmingCharacters(in: .whitespaces) }
        switch paint {
        case .swap: l.sets = DossierRules.sets(fromLines: setLines)
        case .replace:
            l.text = t
            l.keeps = keeps.isEmpty ? nil : traitKeys.filter { keeps.contains($0) }
        case .onTop: l.text = t
        }
        session.setLayer(l, on: entry.key)
        dismiss()
    }
}

/// How someone looks at any moment of the story: a chapter stepper over their timeline, showing the look the
/// pictures use then and the changes in effect.
struct DossierTimelineSection: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    @State private var chapter: Int?

    var body: some View {
        let current = session.visualGuide.entry(entry.key) ?? entry
        let now = session.storyNow
        let first = current.firstMet?.chapter ?? 1
        let shown = chapter ?? now.chapter
        let moment = shown == now.chapter ? now : StoryMoment(chapter: shown, turn: 999)
        let r = session.visualGuide.resolved(current, at: moment)
        Section {
            Stepper(value: Binding(get: { shown }, set: { chapter = $0 }), in: max(1, first)...max(now.chapter, first)) {
                Text(shown == now.chapter ? "Now (chapter \(shown))" : "End of chapter \(shown)").oneLine()
            }
            Text(DossierRules.pictureText(r, designs: [])).font(.caption)
            if let age = r.age, current.ageHidden != true { Text("Age \(age)").font(.caption2).foregroundStyle(.secondary) }
            if !r.layers.isEmpty {
                Text("In effect: " + r.layers.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary)
            }
        } header: {
            Text("Look over time")
        } footer: {
            Text("What pictures of each chapter are painted from. First met in chapter \(first).")
        }
    }
}

/// A people's card: where its rules come from, what every member shows, what varies between members, and what
/// isn't decided yet. Host only, like the look itself.
struct KindCardSection: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    /// The look above has words that aren't saved yet: the buttons here would write over them.
    var isLookUnsaved = false
    @State private var typed = Fields(nil)
    @State private var loaded = false

    /// The card as the three text fields show it.
    private struct Fields: Equatable {
        var source: String, mustShow: String, varies: String

        init(_ card: KindCard?) {
            source = card?.source ?? ""
            mustShow = (card?.mustShow ?? []).joined(separator: "\n")
            varies = (card?.varies ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
        }
    }

    var body: some View {
        let current = session.visualGuide.entry(entry.key), card = current?.card
        let isUnsaved = isLookUnsaved || typed != Fields(card)
        Section {
            TextField("Rules from, such as: classic fantasy dwarves, or new", text: $typed.source)
            TextField("Every member shows (one per line)", text: $typed.mustShow, axis: .vertical).lineLimit(2...6)
            TextField("Members differ in, one per line, such as\nhair: black, auburn or silver", text: $typed.varies, axis: .vertical).lineLimit(2...6)
            Button("Save the card", systemImage: "checkmark") { save() }
            ForEach(current?.cardConflicts ?? []) { c in conflictRow(c, isUnsaved: isUnsaved) }
            ForEach(current?.cardMoves ?? [], id: \.self) { m in movedRow(m, isUnsaved: isUnsaved) }
            ForEach(card?.questions ?? [], id: \.question) { q in
                VStack(alignment: .leading, spacing: 2) {
                    Text(q.question).font(.caption.bold())
                    Text(q.secret == true ? "The DM decides, kept secret until the story shows it."
                         : q.answer ?? (q.asks.map { "\($0) decides." } ?? "Not decided yet."))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("What makes a \(entry.name)")
        } footer: {
            Text("Every member's picture shows these marks, and each member gets their own pick of what varies, so no two look alike.")
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            typed = Fields(card)
        }
        // A button here or the DM changed the card: a field with unsaved words keeps them.
        .onChange(of: Fields(card)) { old, new in
            if typed.source == old.source { typed.source = new.source }
            if typed.mustShow == old.mustShow { typed.mustShow = new.mustShow }
            if typed.varies == old.varies { typed.varies = new.varies }
        }
    }

    /// Something every member has and members also differ in: one of the two has to go.
    private func conflictRow(_ c: KindCardConflict, isUnsaved: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(c.title) is in both lists.").font(.callout.bold())
            Text("Shared by all: \(c.shared). Members differ in: \(c.range).").font(.caption).foregroundStyle(.secondary)
            if c.same == nil, c.differ == nil {
                Text("Take it out of one of them above, then save.").font(.caption)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack { choices(c) }
                    VStack(alignment: .leading) { choices(c) }
                }
                .disabled(isUnsaved)
                if isUnsaved { saveFirst }
            }
        }
    }

    /// Pills, so each is a button of its own and not the whole row.
    @ViewBuilder private func choices(_ c: KindCardConflict) -> some View {
        if c.same != nil {
            Button("All the same") { session.settleKindCard(entry.key, c, differs: false) }.pill()
        }
        if c.differ != nil {
            Button("They differ") { session.settleKindCard(entry.key, c, differs: true) }.pill()
        }
    }

    /// What left one of the lists, with one tap to put it back.
    private func movedRow(_ m: KindCard.Moved, isUnsaved: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(m.from == .varies ? "Used to differ: \(m.trait) (\(m.full))" : "Was shared: \(session.visualGuide.entry(entry.key)?.wordsMoved(m) ?? m.was)").font(.callout)
            Button("Put it back", systemImage: "arrow.uturn.backward") { session.putBackKindWords(entry.key, m) }
                .pill()
                .disabled(isUnsaved)
            if isUnsaved { saveFirst }
        }
    }

    private var saveFirst: some View {
        Text("Save what you typed first.").font(.caption2).foregroundStyle(.secondary)
    }

    private func save() {
        let marks = typed.mustShow.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        session.setKindCard(entry.key, source: typed.source, mustShow: marks, varies: DossierRules.sets(fromLines: typed.varies))
        typed = Fields(session.visualGuide.entry(entry.key)?.card)
    }
}
