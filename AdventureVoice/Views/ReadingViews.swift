import SwiftUI

/// Story text that lights up the line being read aloud, and the word the voice is on.
/// Everything happens on the phone, so it costs nothing.
struct ReadingText: View {
    let text: String
    let links: [NameLink]               // world names this phone may open from the text
    let lit: Lit?                       // the line being read, when some of it is in this text
    @Environment(\.themePalette) private var palette

    /// The line being read aloud, as a stretch of the whole turn: it can start before this text or run on past it.
    struct Lit: Equatable {
        var reading: Narrator.Reading
        var line: NSRange               // in `turn`
        var turn: String
        var start: Int                  // where this text begins in `turn`
    }

    var body: some View {
        if let lit {
            // Neural voices with word timings need a quick refresh; Apple voices report each word themselves.
            TimelineView(.periodic(from: .now, by: lit.reading.words == nil ? 1 : 0.08)) { context in
                Text(Self.marked(text, lit: lit, links: links, now: context.date, light: Color(palette.rgb(.accent))))
            }
        } else {
            Text(GameSession.linked(text, links: links))
        }
    }

    static func marked(_ text: String, lit: Lit, links: [NameLink], now: Date, light: Color) -> AttributedString {
        var a = GameSession.linked(text, links: links)
        let r = lit.reading, line = lit.line, ns = lit.turn as NSString, length = text.utf16.count
        guard line.length > 0, NSMaxRange(line) <= ns.length else { return a }
        func shine(_ range: NSRange, _ strength: Double) {
            guard let part = SpeechLines.part(of: range, start: lit.start, length: length),
                  let here = Range(part, in: text), let ar = Range<AttributedString.Index>(here, in: a) else { return }
            a[ar].backgroundColor = light.opacity(strength)
        }
        shine(line, 0.16)
        // The word, only when it's known: Apple voices say which characters they're on, and neural voices
        // have word timings from speech recognition. Otherwise just the line stays lit.
        if let times = r.words {
            let elapsed = now.timeIntervalSince(r.started)
            guard let index = times.lastIndex(where: { $0 <= elapsed + 0.05 }) else { return a }
            let shownWords = WordTimer.tokens(ns.substring(with: line)).map { NSRange(location: $0.location + line.location, length: $0.length) }
            guard !shownWords.isEmpty else { return a }
            let k = shownWords.count == times.count ? index : min(shownWords.count - 1, index * shownWords.count / max(times.count, 1))
            shine(shownWords[k], 0.45)
            return a
        }
        guard r.fraction != nil else { return a }
        let offset = line.location + min(line.length - 1, max(0, Int(Double(line.length) * r.progress(at: now))))
        var start = offset, end = offset
        let letters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'’-"))
        func isWord(_ i: Int) -> Bool {
            guard i >= 0, i < ns.length, let u = Unicode.Scalar(ns.character(at: i)) else { return false }
            return letters.contains(u)
        }
        while start > line.location, isWord(start - 1) { start -= 1 }
        while end < NSMaxRange(line), isWord(end) { end += 1 }
        shine(NSRange(location: start, length: end - start), 0.45)
        return a
    }
}

// MARK: Pronunciation guide

/// How the voices say this story's names and tricky words. The DM adds to it; the host can change anything.
struct PronunciationsView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Pronunciation?

    var body: some View {
        NavigationStack {
            List {
                let ours = Pronunciation.uncovered(session.universePronunciations, by: session.pronunciations)
                if session.pronunciations.isEmpty && ours.isEmpty {
                    Text("Nothing here yet. The DM adds invented names as they come up, or add one yourself.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Pronunciation.Scope.allCases, id: \.self) { scope in
                    let list = (session.pronunciations + ours).filter { $0.where_ == scope }
                        .sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
                    if !list.isEmpty {
                        Section(scope.label) {
                            ForEach(list) { p in
                                let came = ours.contains { $0.id == p.id }      // with the universe: an edit makes the player's own
                                Button { editing = came ? p.copy : p } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.term).font(.headline)
                                        Text(p.sounds + (p.ipa.map { " · /\($0)/" } ?? "")).font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .rowActions(p.term, came ? [] : [.remove("Delete", ask: "Delete how to say \u{201C}\(p.term)\u{201D}?",
                                                             message: "The voices go back to their own guess.") {
                                    session.removePronunciation(p.id)
                                }])
                            }
                        }
                    }
                }
                Section {} footer: {
                    Text("Only the voices change; the story's text stays as written. A story's own entry wins over its universe's, which wins over one for every story. Joined phones use this guide too.")
                }
            }
            .navigationTitle("Pronunciations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add", systemImage: "plus") {
                        editing = Pronunciation(term: "", sounds: "", scope: session.story.universeID != nil ? .universe : .story)
                    }
                }
            }
            .window(item: $editing, onDismiss: session.restorePronunciations) { p in
                PronunciationEditor(session: session, entry: p)
            }
        }
    }
}

private struct PronunciationEditor: View {
    @ObservedObject var session: GameSession
    @State var entry: Pronunciation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windows) private var windows

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("As written, e.g. the Record", text: $entry.term).autocorrectionDisabled()
                    TextField("Sounds like, e.g. REK-ord", text: $entry.sounds).autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Toggle("Match capitals exactly", isOn: $entry.matchCase)
                    Picker("Applies to", selection: Binding(get: { entry.where_ }, set: { entry.scope = $0 })) {
                        ForEach(Pronunciation.Scope.allCases.filter { $0 != .universe || session.story.universeID != nil }, id: \.self) {
                            Text($0.label).tag($0)
                        }
                    }
                } footer: {
                    Text("Split syllables with hyphens. With \"Match capitals exactly\" on, \"Record\" changes but \"record\" (the verb) doesn't. For a word with two meanings, write a short phrase only the one meaning fits.")
                }
                Section {
                    TextField("IPA (optional), e.g. ˈrɛkɔːd", text: Binding(get: { entry.ipa ?? "" },
                                                                         set: { entry.ipa = $0.isEmpty ? nil : $0 }))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                } footer: {
                    Text("Apple voices read IPA exactly. The other voices use the respelling.")
                }
                Section {
                    Button("Hear it", systemImage: "play.circle") {
                        if ThisPhone.holds(voice: session.narratorProfile) { return windows.explainHeld(.neuralVoices) }
                        session.hearPronunciation(entry)
                    }
                        .disabled(entry.term.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle(entry.term.isEmpty ? "New pronunciation" : entry.term)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { session.savePronunciation(entry); dismiss() }
                        .disabled(entry.term.trimmingCharacters(in: .whitespaces).isEmpty || entry.sounds.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// "Preparing narration..." while a turn is voiced before it plays (Settings > Reading aloud > Start reading when).
struct NarrationPrep: View {
    @ObservedObject var narrator: Narrator

    static func caption(_ p: Narrator.Preparing) -> String {
        if let wait = p.startsIn, wait >= 1 {
            return "Preparing narration: starting in about \(Int(wait.rounded())) s"
        }
        if p.startsIn != nil { return "Preparing narration: starting now" }
        return p.textDone ? "Preparing narration: \(p.ready) of \(p.total) lines" : "Preparing narration: \(p.ready) lines ready"
    }

    var body: some View {
        if let p = narrator.preparing {
            VStack(alignment: .leading, spacing: 2) {
                if p.textDone {
                    ProgressView(value: Double(p.ready), total: Double(max(p.total, 1)))
                } else {
                    ProgressView().controlSize(.small)
                }
                Text(Self.caption(p)).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
