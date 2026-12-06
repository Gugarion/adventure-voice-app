import SwiftUI

/// The bible with the DM Vault cut out. The full bible is never shown anywhere in the app.
struct StoryNotesView: View {
    let story: StoryMeta
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(StoryStore.playerView(of: StoryStore.shared.bible(for: story)))
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Story notes")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// The universe bible with its Universe Vault cut out.
struct UniverseNotesView: View {
    let universe: UniverseMeta
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                let text = StoryStore.playerView(of: StoryStore.shared.universeBible(universe))
                Text(text.isEmpty ? "The DM writes this universe's notes during the first story's session zero." : text)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(universe.name)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// Fixed looks for characters, places and vehicles. The player can edit a look or pin a reference picture.
struct VisualGuideView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var editing: VisualEntry?
    @State private var editingStyle = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { session.checkAllLooks() } label: {
                        if session.checkingLooks {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("Checking every look...").oneLine()
                            }
                        } else {
                            Label("Check every look", systemImage: "lightbulb").oneLine()
                        }
                    }
                    .disabled(session.checkingLooks || session.visualGuide.entries.isEmpty)
                } footer: {
                    Text("The DM reads the art style and every look for things the painter may take too literally, and marks the ones with tips.")
                }
                Section("Art style") {
                    Button { editingStyle = true } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.visualGuide.style.isEmpty ? "The DM sets this when the story starts." : session.visualGuide.style)
                            if let tips = session.lookTip(DescriptionCheck.styleKey) { TipBadge(count: tips.tips.count) }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(session.visualGuide.style.isEmpty)
                }
                ForEach(["character", KindRules.kind, "place", "vehicle", "object"], id: \.self) { kind in
                    let items = session.visualGuide.entries.filter { $0.kind == kind }
                    if !items.isEmpty {
                        Section(Self.sectionTitle(kind)) {
                            ForEach(items) { e in
                                Button { editing = e } label: {
                                    LookRow(name: e.name,
                                            kindLine: session.visualGuide.kind(of: e).map { "One of the \($0.name)" },
                                            look: e.look, since: e.since,
                                            tips: session.lookTip(e.key)?.tips.count,
                                            painting: session.paintingSheets.contains(e.key),
                                            picture: e.referenceImage.map { StoryStore.shared.imageURL($0, story: session.story) })
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Looks")
            .toolbar { Button("Done") { dismiss() } }
            .sheet(item: $editing) { e in LookEditor(session: session, entry: e) }
            .sheet(isPresented: $editingStyle) { StyleEditor(session: session) }
        }
    }

    static func sectionTitle(_ kind: String) -> String {
        kind == KindRules.kind ? "Peoples and creatures" : kind.capitalized + "s"
    }
}

/// One look in the Looks list: its reference picture on the left and the words beside it. A character's sheet is a
/// wide three-pose picture, so the picture's slot is wide too and shows the whole sheet (letterboxed when a picture
/// is another shape); it never spills over the name. The layout gallery shows this row with sheets of every shape.
struct LookRow: View {
    let name: String
    var kindLine: String? = nil
    let look: String
    var since: Int? = nil
    var tips: Int? = nil
    var painting = false
    var picture: URL? = nil

    /// The size of a character sheet (1248 by 832) at the height of a row's first two lines.
    static let thumbnail = CGSize(width: 84, height: 56)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let picture {
                StoredImage(url: picture, fit: true, description: "Reference picture of \(name)")
                    .frame(width: Self.thumbnail.width, height: Self.thumbnail.height)
            }
            VStack(alignment: .leading) {
                Text(name).font(.headline)
                if let kindLine { Text(kindLine).font(.caption2.bold()).foregroundStyle(.secondary) }
                Text(look).font(.caption).foregroundStyle(.secondary)
                if let since { Text("Since chapter \(since)").font(.caption2).foregroundStyle(.secondary) }
                if let tips { TipBadge(count: tips) }
                if painting {
                    Label("Painting a reference sheet...", systemImage: "paintbrush")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct LookEditor: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    @State private var look = ""
    @State private var askKind = false
    @State private var why = ""
    @State var namingKind = false
    @State var newKindName = ""
    @State private var review: DescriptionCheck.Review?
    @State private var reviewed: String?            // the look the tips are about
    @State private var checking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                let current = session.visualGuide.entry(entry.key)
                Section {
                    TextField("Look", text: $look, axis: .vertical).lineLimit(3...8)
                    if checking {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Checking the look...").font(.caption)
                        }
                    } else if !hasTips {
                        QuickTipRows(text: look, field: field)
                    }
                } header: {
                    Text(entry.kind == KindRules.kind ? "What every \(entry.name) looks like" : "Fixed look")
                } footer: {
                    lookFooter(current)
                }
                if hasTips, let review {
                    DescriptionTipsSection(review: review, use: { look = $0; save(checked: true) }, keep: {
                        session.lookTips[entry.key] = nil
                        save(checked: true)
                    })
                }
                if let earlier = current?.earlier, !earlier.isEmpty {
                    Section {
                        ForEach(Array(earlier.enumerated()), id: \.offset) { i, era in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LookRules.span(from: era.from, until: i + 1 < earlier.count ? earlier[i + 1].from : current?.since))
                                    .font(.caption.bold())
                                Text(era.look).font(.caption)
                                if let why = era.why { Text("Then: \(why)").font(.caption2).foregroundStyle(.secondary) }
                            }
                        }
                        .onDelete { set in set.sorted(by: >).forEach { session.removeEarlierLook(key: entry.key, at: $0) } }
                    } header: {
                        Text("Earlier looks")
                    } footer: {
                        Text("Kept for pictures of those chapters. Swipe to forget one that was a mistake.")
                    }
                }
                if entry.kind == "character" {
                    Section {
                        if let photo = current?.photo {
                            StoredImage(url: StoryStore.shared.imageURL(photo, story: session.story), fit: true, viewable: true)
                                .frame(maxWidth: .infinity).frame(height: 180)
                        }
                        CharacterPhotoButtons(hasPhoto: current?.photo != nil) { jpeg in
                            session.updateLook(key: entry.key, look: look)
                            session.setPhoto(jpeg, forEntry: entry.key)
                        }
                        if current?.photo != nil {
                            if session.canMakeSheets, !session.paintingSheets.contains(entry.key) {
                                Button("Paint again from the photo", systemImage: "paintbrush") {
                                    session.updateLook(key: entry.key, look: look)
                                    session.redrawFromPhoto(entry.key)
                                }
                            }
                            Button("Remove photo", systemImage: "trash", role: .destructive) { session.removePhoto(key: entry.key) }
                        }
                    } header: {
                        Text("Painted from a photo")
                    } footer: {
                        Text(session.canMakeSheets
                             ? "\(session.painterAtStart) paints \(entry.name) to look like the person in the photo, and the look above is rewritten to match. \(PhotoConsent.footer)"
                             : "Painting from a photo needs On this iPhone pictures or your PC (ComfyUI with Qwen Edit). Until then the look above is rewritten to match the photo, and pictures follow it. \(PhotoConsent.footer)")
                    }
                }
                if entry.kind == KindRules.kind { kindPictureSection(current) }
                if entry.kind == "character" { kindSection(current) }
                if session.canMakeSheets || current?.referenceImage != nil {
                    Section {
                        if let ref = current?.referenceImage {
                            StoredImage(url: StoryStore.shared.imageURL(ref, story: session.story), fit: true, viewable: true)
                                .frame(maxWidth: .infinity).frame(height: 220)
                        }
                        if session.paintingSheets.contains(entry.key) {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(session.onPC && session.pcUnreachable ? PCReachRules.short : "\(session.painterAtStart) is painting the sheet...")
                                    .font(.caption)
                            }
                        } else if session.canMakeSheets {
                            Button(current?.sheet == true ? "Paint the reference sheet again" : "Paint a reference sheet",
                                   systemImage: "paintbrush") {
                                session.updateLook(key: entry.key, look: look)
                                session.makeSheet(for: entry.key)
                            }
                        }
                    } header: {
                        Text(current?.sheet == true ? "Reference sheet" : "Reference picture")
                    } footer: {
                        Text(session.canMakeSheets
                             ? "Scenes are painted from this picture, so \(entry.name) looks the same every time. To replace it, paint it again, or tap a picture below."
                             : "Scenes are painted to match this picture.")
                    }
                }
                Section {
                    Button("Paint pictures with \(entry.name) again", systemImage: "arrow.triangle.2.circlepath") {
                        session.offerRedraw(key: entry.key)
                        if session.redrawOffer == nil { session.notice = "No kept pictures show \(entry.name) yet." } else { dismiss() }
                    }
                } footer: {
                    Text("You choose all of them or from a chapter on. The old pictures stay a swipe away.")
                }
                Section("Use a scene as the reference") {
                    let pics = session.illustrations.filter { $0.cast.contains(entry.key) || $0.place == entry.key }
                    if pics.isEmpty { Text("Pictures with \(entry.name) in them will show up here.").font(.caption) }
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(pics) { p in
                                let chosen = session.visualGuide.entry(entry.key)?.referenceImage == p.file
                                StoredImage(url: session.imageURL(p), description: p.scene)
                                    .frame(width: 110, height: 110)
                                    .overlay(alignment: .topTrailing) {
                                        if chosen {
                                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange).padding(4)
                                        }
                                    }
                                    .onTapGesture { session.useAsReference(p, for: entry.key) }
                                    .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
                                    .accessibilityHint("Uses this picture as \(entry.name)'s reference")
                            }
                        }
                    }
                }
            }
            .navigationTitle(entry.name)
            .onAppear {
                look = entry.look
                if let tips = session.lookTip(entry.key) { review = tips; reviewed = entry.look }   // from "Check every look"
            }
            .onChange(of: session.visualGuide.entry(entry.key)?.look) { _, new in if let new { look = new } }   // rewritten from a photo
            // The Save button stays put while the look is checked: swapping it for a spinner and back as the
            // "Did it change in the story?" alert came up closed the alert at once (build 44).
            .toolbar {
                Button("Save") { save(checked: false) }.disabled(checking)
            }
            .alert("Did \(entry.name) change in the story?", isPresented: $askKind) {
                TextField("What changed (optional)", text: $why)
                Button("Changed from chapter \(session.story.chapter)") {
                    session.changeLook(key: entry.key, to: look, why: why)
                    dismiss()
                }
                Button("Fix it for the whole story") {
                    session.reimagineLook(key: entry.key, to: look)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A change in the story (older, injured, refitted) keeps the old look for earlier pictures. A fix replaces it everywhere, and you can paint again the old pictures.")
            }
        }
    }
}

extension LookEditor {
    var field: DescriptionCheck.Field { .look(kind: entry.kind) }

    /// Tips are showing for the look as it's written now.
    var hasTips: Bool {
        guard let review, let reviewed, !review.isEmpty else { return false }
        return DescriptionCheck.same(reviewed, look)
    }

    /// Saves the look. A new look is checked first (at most a few seconds); with tips, they show and the player
    /// uses the suggestion, keeps theirs, or edits and saves again. `checked`: they've seen the tips.
    func save(checked: Bool) {
        let trimmed = look.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == session.visualGuide.entry(entry.key)?.look { dismiss(); return }
        if checked || hasTips { askKind = true; return }
        checking = true
        Task {
            let r = await session.reviewDescription(trimmed, field: field, key: entry.key)
            checking = false
            reviewed = trimmed
            review = r
            if r.isEmpty { askKind = true }
        }
    }

    /// Which made-up people or species this character is one of, if any.
    @ViewBuilder func kindSection(_ current: VisualEntry?) -> some View {
        let kinds = session.visualGuide.entries.filter { $0.kind == KindRules.kind }
        let mine = current.flatMap { session.visualGuide.kind(of: $0) }
        Section {
            Menu {
                Button("None (human)") { session.setKind(nil, for: entry.key) }
                ForEach(kinds) { k in
                    Button(k.name) { session.setKind(k.key, for: entry.key) }
                }
                Button("New people or species...", systemImage: "plus") { newKindName = ""; namingKind = true }
            } label: {
                LabeledContent("Kind", value: mine?.name ?? "None")
            }
        } footer: {
            Text("For a made-up people or creature: every one of them is painted with the same shared look, which you can change under Peoples and creatures.")
        }
        .alert("Name the people or species", isPresented: $namingKind) {
            TextField("Name", text: $newKindName)
            Button("Add") { session.newKind(named: newKindName, for: entry.key) }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// A kind's own picture from the player: every member's sheet is painted from it.
    @ViewBuilder func kindPictureSection(_ current: VisualEntry?) -> some View {
        Section {
            CharacterPhotoButtons(hasPhoto: current?.referenceImage != nil, describedByAI: false) { jpeg in
                session.setKindPicture(jpeg, for: entry.key)
            }
        } header: {
            Text("Your picture of the \(entry.name)")
        } footer: {
            Text("Any picture that shows how the \(entry.name) look. It becomes their reference below, and each \(entry.name)'s own sheet is painted again from it. It goes only to the painter, never to Anthropic. Players who join this story see it with the other reference pictures.")
        }
    }

    @ViewBuilder func lookFooter(_ current: VisualEntry?) -> some View {
        if entry.kind == KindRules.kind {
            Text("Locked: every character of this kind is painted with it, ahead of their own look. The DM can't change it; only you can, here.")
        } else if let k = current.flatMap({ session.visualGuide.kind(of: $0) }) {
            Text("One of the \(k.name): their shared look comes first in every picture, so describe only what's \(entry.name)'s own here.")
        } else if let since = current?.since {
            Text("Since chapter \(since). Pictures of earlier chapters use the looks below.")
        }
    }
}

/// The host changes the story's art style, and can redraw every picture in it.
private struct StyleEditor: View {
    @ObservedObject var session: GameSession
    @State private var style = ""
    @State private var review: DescriptionCheck.Review?
    @State private var reviewed: String?
    @State private var checking = false
    @Environment(\.dismiss) private var dismiss

    private var hasTips: Bool {
        guard let review, let reviewed, !review.isEmpty else { return false }
        return DescriptionCheck.same(reviewed, style)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Art style", text: $style, axis: .vertical).lineLimit(3...8)
                    if checking {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Checking the style...").font(.caption)
                        }
                    } else if !hasTips {
                        QuickTipRows(text: style, field: .style)
                    }
                } footer: {
                    Text("Only how pictures are painted: medium, palette, lighting and mood, in 10 to 25 words. Anything else named here shows up in every picture. New pictures use it, the reference sheets are painted again in it, and you can choose to paint the old pictures again.")
                }
                if hasTips, let review {
                    DescriptionTipsSection(review: review, use: { style = $0; save(checked: true) }, keep: {
                        session.lookTips[DescriptionCheck.styleKey] = nil
                        save(checked: true)
                    })
                }
                Section {
                    Button("Paint pictures again in this style", systemImage: "arrow.triangle.2.circlepath") {
                        session.offerRedraw(key: nil)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Art style")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                style = session.visualGuide.style
                if let tips = session.lookTip(DescriptionCheck.styleKey) { review = tips; reviewed = style }   // from "Check every look"
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(checked: false) }
                        .disabled(checking || style.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    /// A new style is checked first (at most a few seconds); with tips, they show before it's saved.
    private func save(checked: Bool) {
        let trimmed = style.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed == session.visualGuide.style || checked || hasTips {
            session.changeStyle(trimmed, byHost: true)
            dismiss()
            return
        }
        checking = true
        Task {
            let r = await session.reviewDescription(trimmed, field: .style)
            checking = false
            reviewed = trimmed
            review = r
            if r.isEmpty { session.changeStyle(trimmed, byHost: true); dismiss() }
        }
    }
}

/// A timeline of the chosen picture for each scene, chapter by chapter.
struct MemoriesView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = session.illustrations.filter(\.chosen).sorted { ($0.chapter, $0.turn) < ($1.chapter, $1.turn) }
        let chapters = Array(Set(chosen.map(\.chapter))).sorted()
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if chosen.isEmpty { Text("Painted scenes collect here as you play.").foregroundStyle(.secondary) }
                    ForEach(chapters, id: \.self) { ch in
                        Text("Chapter \(ch)").font(.title2.bold())
                        ForEach(chosen.filter { $0.chapter == ch }) { p in
                            VStack(alignment: .leading, spacing: 6) {
                                StoredImage(url: session.imageURL(p), fit: true, viewable: true, description: p.scene).frame(height: 260)
                                Text(p.scene).font(.callout)
                                Text(p.created, style: .date).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Timeline")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
