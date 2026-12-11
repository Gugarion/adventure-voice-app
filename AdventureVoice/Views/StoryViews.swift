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
    @State private var makingDesign = false
    @State private var deletingDesign: VisualEntry?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { session.reviewEverything() } label: {
                        if session.checkingLooks {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("Reviewing everything...").oneLine()
                            }
                        } else {
                            Label("Review everything", systemImage: "lightbulb").oneLine()
                        }
                    }
                    .disabled(session.checkingLooks || session.visualGuide.entries.isEmpty)
                    if let r = session.lookReview, r.changes > 0 {
                        Button { session.applyReview() } label: {
                            Label(r.changes == 1 ? "Apply the suggestion" : "Apply all \(r.changes) suggestions", systemImage: "checkmark.circle").oneLine()
                        }
                    }
                    if session.reviewUndo != nil {
                        Button { session.undoReview() } label: {
                            Label("Undo the suggestions", systemImage: "arrow.uturn.backward").oneLine()
                        }
                    }
                    if !session.settings.apiKey.isEmpty, !session.thinLooks.isEmpty {
                        Button { session.describeEmptyLooks() } label: {
                            if session.describingLooks {
                                HStack {
                                    ProgressView().controlSize(.small)
                                    Text("The DM is writing...").oneLine()
                                }
                            } else {
                                Label("Describe the empty looks", systemImage: "sparkles").oneLine()
                            }
                        }
                        .disabled(session.describingLooks)
                    }
                } footer: {
                    Text("One pass over the art style, every look, the peoples and designs and their reference pictures, for anything the painter may get wrong or members who look alike. Looks with tips are marked; Apply all takes every suggestion at once." + emptyLooksFooter)
                }
                if session.backfillNote != nil, !session.settings.apiKey.isEmpty {
                    Section {
                        Button("Bring this story up to date", systemImage: "wand.and.stars") { session.bringUpToDate() }
                            .disabled(session.hostNotes.contains(session.backfillNote ?? ""))
                    } footer: {
                        Text("The DM fills what this story is missing since it began: looks split into parts, changes over time, peoples' rules and what varies between them, and the year. One go, and Undo takes it all back.")
                    }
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
                ForEach(["character", KindRules.kind, SharedDesignRules.kind, "place", "vehicle", "object"], id: \.self) { kind in
                    let items = session.visualGuide.entries.filter { $0.kind == kind }
                    if !items.isEmpty {
                        Section(Self.sectionTitle(kind)) {
                            ForEach(items) { e in
                                Button { editing = e } label: {
                                    LookRow(name: e.name,
                                            kindLine: Self.kindLine(e, in: session.visualGuide),
                                            look: e.look.isEmpty ? "No description yet." : e.look, changes: e.layers?.filter { $0.secret != true }.count,
                                            tips: session.lookTip(e.key)?.tips.count,
                                            painting: session.paintingSheets.contains(e.key),
                                            draft: session.sheetDrafts[e.key] != nil,
                                            picture: e.referenceImage.map { StoryStore.shared.imageURL($0, story: session.story) })
                                }
                                .buttonStyle(.plain)
                                // A shared design can be deleted; the screen asks first (deletingDesign).
                                .rowActions(e.name, e.kind == SharedDesignRules.kind ? [.removeAsked("Delete design") { deletingDesign = e }] : [])
                            }
                        }
                    }
                }
                Section {
                    Button("New shared design", systemImage: "plus") { makingDesign = true }
                } footer: {
                    Text("A sigil, uniform, pattern or building style that several characters, peoples or places share, painted the same everywhere.")
                }
            }
            .navigationTitle("Looks")
            .toolbar { Button("Done") { dismiss() } }
            .window(isPresented: $makingDesign) { NewDesignSheet(session: session) }
            .confirmationDialog("Delete \(deletingDesign?.name ?? "this design")?",
                                isPresented: Binding(get: { deletingDesign != nil }, set: { if !$0 { deletingDesign = nil } }),
                                titleVisibility: .visible) {
                Button("Delete design", role: .destructive) {
                    if let d = deletingDesign { session.deleteDesign(d.key) }
                    deletingDesign = nil
                }
                Button("Cancel", role: .cancel) { deletingDesign = nil }
            } message: {
                Text("It comes off every character, people and place that shows it, and their reference sheets are painted again without it.")
            }
            .window(item: $editing) { e in LookEditor(session: session, entry: e) }
            .window(isPresented: $editingStyle) { StyleEditor(session: session) }
        }
    }

    /// What "Describe the empty looks" will do, when it's offered.
    var emptyLooksFooter: String {
        let n = session.thinLooks.count
        guard n > 0, !session.settings.apiKey.isEmpty else { return "" }
        return " Describe the empty looks has the DM write the " + (n == 1 ? "one look" : "\(n) looks")
            + " with little or no description, to fit the story."
    }

    static func sectionTitle(_ kind: String) -> String {
        switch kind {
        case KindRules.kind: "Peoples and creatures"
        case SharedDesignRules.kind: "Shared designs"
        default: kind.capitalized + "s"
        }
    }

    /// The small line under a row's name: its kind and the designs it shows, or who shows a design.
    static func kindLine(_ e: VisualEntry, in guide: VisualGuide) -> String? {
        if e.kind == SharedDesignRules.kind {
            let users = guide.users(of: e.key).map(\.name)
            let form = SharedDesignRules.Form(e.form).label
            return users.isEmpty ? form : form + " · Shown by " + users.joined(separator: ", ")
        }
        let parts = [guide.kind(of: e).map { "One of the \($0.name)" },
                     guide.designUses(e).isEmpty ? nil : "Shows " + guide.designUses(e).map(\.design.name).joined(separator: ", ")]
        let line = parts.compactMap { $0 }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }
}

/// One look in the Looks list: its reference picture on the left and the words beside it. A character's sheet is a
/// wide three-pose picture, so the picture's slot is wide too and shows the whole sheet (letterboxed when a picture
/// is another shape); it never spills over the name. The layout gallery shows this row with sheets of every shape.
struct LookRow: View {
    let name: String
    var kindLine: String? = nil
    let look: String
    var changes: Int? = nil
    var tips: Int? = nil
    var painting = false
    var draft = false                   // a new sheet waits for the host to compare (SheetFixes.swift)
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
                if let changes, changes > 0 { Text(changes == 1 ? "1 change over time" : "\(changes) changes over time").font(.caption2).foregroundStyle(.secondary) }
                if let tips { TipBadge(count: tips) }
                if painting {
                    Label("Painting a reference sheet...", systemImage: "paintbrush")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if draft {
                    Label("New sheet to compare", systemImage: "square.on.square")
                        .font(.caption2.bold()).foregroundStyle(.theme(.accent))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A new shared design: its name, what it is and how it looks, all at once. Made from a look, it's shown there.
struct NewDesignSheet: View {
    @ObservedObject var session: GameSession
    var forKey: String? = nil
    @State private var name = ""
    @State private var form = SharedDesignRules.Form.emblem
    @State private var look = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Such as House Corrin sigil", text: $name)
                }
                Section {
                    Picker("What it is", selection: $form) {
                        ForEach(SharedDesignRules.Form.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    TextField("What it looks like", text: $look, axis: .vertical).lineLimit(3...8)
                    QuickTipRows(text: look, field: .design)
                } header: {
                    Text("What it looks like")
                } footer: {
                    Text(form.hint + " Leave it empty and the DM writes it to match the story.")
                }
                DMDescribeSection(session: session, name: name, kind: SharedDesignRules.kind, form: form.rawValue, look: $look)
                DesignFromPictureSection(session: session, name: name, form: form, look: $look)
            }
            .navigationTitle("New shared design")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        session.newDesign(named: name, form: form, look: look, for: forKey)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// One look's page: its words, reference sheet, changes. Opened from Looks, or from a notice that names it.
struct LookEditor: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    @Environment(\.windows) private var windows
    @State private var look = ""
    @State private var addingChange = false
    @State var namingKind = false
    @State var newKindName = ""
    @State var placing: String?               // the design whose place on this entry is being asked
    @State var designWhere = ""
    @State var makingDesign = false
    @State var confirmingDelete = false
    @State private var review: DescriptionCheck.Review?
    @State private var reviewed: String?            // the look the tips are about
    @State private var checking = false
    @State private var askingFix = false
    @State private var fixWords = ""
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
                    Text(entry.kind == KindRules.kind ? "What every \(entry.name) looks like"
                         : entry.kind == SharedDesignRules.kind ? "What \(entry.name) looks like" : "Look when first met")
                } footer: {
                    lookFooter(current)
                }
                DMDescribeSection(session: session, name: entry.name, kind: entry.kind, form: current?.form, look: $look)
                    .disabled(checking)
                if hasTips, let review {
                    DescriptionTipsSection(review: review, use: { look = $0; save(checked: true) }, keep: {
                        session.lookTips[entry.key] = nil
                        save(checked: true)
                    })
                }
                if ["character", "place", "vehicle", "object"].contains(entry.kind) {
                    DossierChangesSection(session: session, entry: entry, adding: $addingChange)
                    if current?.layers?.isEmpty == false || current?.born != nil { DossierTimelineSection(session: session, entry: entry) }
                }
                if entry.kind == KindRules.kind { KindCardSection(session: session, entry: entry) }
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
                if entry.kind == SharedDesignRules.kind {
                    DesignFromPictureSection(session: session, name: entry.name, form: SharedDesignRules.Form(current?.form), look: $look)
                    designFormSection(current)
                    designUsersSection()
                } else {
                    designsSection(current)
                }
                if entry.kind != SharedDesignRules.kind, let draft = session.sheetDrafts[entry.key] {
                    SheetDraftSection(session: session, entry: entry, draft: draft, current: current?.referenceImage,
                                      fixAnother: { fixWords = ""; askingFix = true })
                } else if entry.kind != SharedDesignRules.kind, session.canMakeSheets || current?.referenceImage != nil {
                    Section {
                        if let ref = current?.referenceImage {
                            StoredImage(url: StoryStore.shared.imageURL(ref, story: session.story), fit: true, viewable: true)
                                .frame(maxWidth: .infinity).frame(height: 220)
                        }
                        if session.paintingSheets.contains(entry.key) || session.fixingSheets.contains(entry.key) {
                            SheetPaintingRow(session: session, key: entry.key)
                        } else if session.canMakeSheets {
                            if current?.sheet == true {
                                Button("Fix a detail", systemImage: "wand.and.stars") {
                                    if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
                                    session.updateLook(key: entry.key, look: look)
                                    fixWords = ""
                                    askingFix = true
                                }
                            }
                            Button(current?.sheet == true ? "Paint the reference sheet again" : "Paint a reference sheet",
                                   systemImage: "paintbrush") {
                                if session.phoneHoldsPictures { return windows.explainHeld(.pictures) }
                                session.updateLook(key: entry.key, look: look)
                                session.repaintSheet(entry.key)
                            }
                        }
                    } header: {
                        Text(current?.sheet == true ? "Reference sheet" : "Reference picture")
                    } footer: {
                        Text(session.canMakeSheets
                             ? (current?.sheet == true
                                ? "Scenes are painted from this picture, so \(entry.name) looks the same every time. Fix a detail changes only what you ask, such as \"remove the tabard\" or \"darker skin\". A fix or a new painting shows next to this one, and this one stays until you keep the new one."
                                : "Scenes are painted from this picture, so \(entry.name) looks the same every time. To replace it, paint a sheet, or tap a picture below.")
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
                if entry.kind != SharedDesignRules.kind { sceneReferenceSection() }
            }
            .navigationTitle(entry.name)
            .onAppear {
                look = entry.look
                if let tips = session.lookTip(entry.key) { review = tips; reviewed = entry.look }   // from "Review everything"
            }
            .onChange(of: session.visualGuide.entry(entry.key)?.look) { _, new in if let new { look = new } }   // rewritten from a photo
            // The Save button stays put while the look is checked: swapping it for a spinner and back closed an
            // alert that came up at the same time (build 44).
            .toolbar {
                Button("Save") { save(checked: false) }.disabled(checking)
            }
            .alert("What should change?", isPresented: $askingFix) {
                TextField("Such as: remove the tabard", text: $fixWords)
                Button("Paint the fix") { PhoneStats.used(.fixDetail); session.fixSheet(entry.key, change: fixWords) }
                    .disabled(fixWords.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("One or two details, such as darker skin, brown boots or no hood. Everything else on the sheet stays as it is, and the look is updated to match." + (session.onPC ? "" : " " + SheetFixRules.phoneNote))
            }
            // The sections' own windows and questions open from here, the root (WindowHost says why).
            .window(isPresented: $makingDesign) { NewDesignSheet(session: session, forKey: entry.key) }
            .window(isPresented: $addingChange) { AddChangeSheet(session: session, entry: entry) }
            .alert("Where on \(entry.name)?", isPresented: Binding(get: { placing != nil }, set: { if !$0 { placing = nil } })) {
                TextField(placing.flatMap { session.visualGuide.design($0) }.map { SharedDesignRules.usualPlace(SharedDesignRules.Form($0.form), entryKind: entry.kind) } ?? "Where", text: $designWhere)
                Button("Save") {
                    if let key = placing { session.setDesign(key, on: designWhere, for: entry.key) }
                    placing = nil
                }
                Button("Take it off", role: .destructive) {
                    if let key = placing { session.removeDesign(key, from: entry.key) }
                    placing = nil
                }
                Button("Cancel", role: .cancel) { placing = nil }
            } message: {
                Text("One place on \(entry.name), such as shield. Leave it empty for the usual place.")
            }
            .confirmationDialog("Delete \(entry.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete design", role: .destructive) {
                    session.deleteDesign(entry.key)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It comes off everything that shows it.")
            }
            .alert("Name the people or species", isPresented: $namingKind) {
                TextField("Name", text: $newKindName)
                Button("Add") { session.newKind(named: newKindName, for: entry.key) }
                Button("Cancel", role: .cancel) {}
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
        if checked || hasTips { confirm(trimmed); return }
        checking = true
        Task {
            let r = await session.reviewDescription(trimmed, field: field, key: entry.key)
            checking = false
            reviewed = trimmed
            review = r
            if r.isEmpty { confirm(trimmed) }
        }
    }

    /// Saving corrects the look as first met for the whole story (a change in the story goes under "Changes over
    /// time" instead). A first look (empty or a few words) needs no redraw offer.
    func confirm(_ trimmed: String) {
        session.reimagineLook(key: entry.key, to: trimmed, offerRedraw: !DMDescribe.isThin(session.visualGuide.entry(entry.key)?.look ?? ""))
        dismiss()
    }

    /// Scenes with this entry in them, any of which can become its reference picture.
    @ViewBuilder func sceneReferenceSection() -> some View {
        Section("Use a scene as the reference") {
            let pics = session.illustrations.filter { $0.draft != true && ($0.cast.contains(entry.key) || $0.place == entry.key) }
            if pics.isEmpty { Text("Pictures with \(entry.name) in them will show up here.").font(.caption) }
            ScrollView(.horizontal) {
                HStack {
                    ForEach(pics) { p in
                        let chosen = session.visualGuide.entry(entry.key)?.referenceImage == p.file
                        StoredImage(url: session.imageURL(p), description: p.scene)
                            .frame(width: 110, height: 110)
                            .overlay(alignment: .topTrailing) {
                                if chosen {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.theme(.accent)).padding(4)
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

    /// The shared designs this entry shows (a sigil, uniform or building style). Adding one needs no question:
    /// it shows in its usual place for this kind of entry, and tapping it can say where else.
    @ViewBuilder func designsSection(_ current: VisualEntry?) -> some View {
        let guide = session.visualGuide
        let mine = current?.shares ?? []
        let fromKind = current.flatMap { guide.kind(of: $0) }.map { k in (k.shares ?? []).filter { u in !mine.contains { $0.key == u.key } } } ?? []
        let designs = guide.entries.filter { $0.kind == SharedDesignRules.kind && !mine.map(\.key).contains($0.key) }
        Section {
            ForEach(mine, id: \.key) { use in
                let name = guide.entry(use.key)?.name ?? use.key
                HStack {
                    Button {
                        designWhere = use.on ?? ""
                        placing = use.key
                    } label: {
                        LabeledContent(name, value: Self.whereShown(use.key, by: entry.key, in: guide))
                    }
                    // Swiping alone wasn't found: a design added by mistake seemed impossible to take off.
                    Button { session.removeDesign(use.key, from: entry.key) } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.theme(.alert)).imageScale(.large)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Take \(name) off \(entry.name)")
                }
                // Exempt from row actions (RowActionRulesTests): the red minus is its one action, in sight.
                .accessibilityAction(named: "Take it off") { session.removeDesign(use.key, from: entry.key) }
            }
            ForEach(fromKind, id: \.key) { use in
                LabeledContent(guide.entry(use.key)?.name ?? use.key, value: "From the \(current.flatMap { guide.kind(of: $0) }?.name ?? "kind")")
            }
            if let k = current.flatMap({ guide.kind(of: $0) }), !fromKind.isEmpty {
                Text("Every one of the \(k.name) shows the designs marked from them. Take those off under Peoples and creatures, in the \(k.name)'s own look.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                ForEach(designs) { d in
                    Button(d.name) { session.setDesign(d.key, for: entry.key) }
                }
                Button("New shared design...", systemImage: "plus") { makingDesign = true }
            } label: {
                Label("Add a shared design", systemImage: "seal")
            }
        } header: {
            Text("Shared designs")
        } footer: {
            Text("A sigil, uniform, pattern or building style that others share too, painted the same on everything that shows it. Tap one to say where it shows on \(entry.name); the red button takes it off.")
        }
    }

    /// For a shared design: what it is, which decides how pictures show it.
    @ViewBuilder func designFormSection(_ current: VisualEntry?) -> some View {
        let form = SharedDesignRules.Form(current?.form)
        Section {
            Picker("What it is", selection: Binding(get: { form }, set: { session.setDesignForm($0, for: entry.key) })) {
                ForEach(SharedDesignRules.Form.allCases) { Text($0.label).tag($0) }
            }
        } footer: {
            Text(form.hint)
        }
    }

    /// For a shared design: everything that shows it.
    @ViewBuilder func designUsersSection() -> some View {
        let guide = session.visualGuide
        let users = guide.users(of: entry.key)
        Section {
            if users.isEmpty { Text("Nothing shows it yet. Add it to a character, people, place or vehicle from their own look.").font(.caption) }
            ForEach(users) { u in
                LabeledContent(u.name, value: Self.whereShown(entry.key, by: u.key, in: guide))
            }
        } header: {
            Text("Shown by")
        }
        Section {
            Button("Delete design", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        } footer: {
            Text("It comes off everything above, and their reference sheets are painted again without it. To take it off just one, use the red button in that one's own look.")
        }
    }

    /// Where an entry shows a design, in a few words for the lists.
    static func whereShown(_ key: String, by entryKey: String, in guide: VisualGuide) -> String {
        guard let u = guide.entry(entryKey), let use = guide.designUses(u).first(where: { $0.design.key == key }) else {
            return "In an earlier look"
        }
        let form = SharedDesignRules.Form(use.design.form)
        guard SharedDesignRules.line(look: "x", form: form, on: use.on, entryKind: u.kind) != nil else { return "Can't show on this" }
        switch form {
        case .clothing: return "Worn"
        case .building: return "Built this way"
        default: return SharedDesignRules.part(use.on) ?? SharedDesignRules.usualPlace(form, entryKind: u.kind)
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
        if entry.kind == SharedDesignRules.kind {
            Text("Only the design itself, by shapes, colours and materials, with no letters or words. It's added to every picture of what shows it, so it stays the same everywhere. The DM can't reword it; only you can, here, or a change in the story.")
        } else if entry.kind == KindRules.kind {
            Text("Locked: every character of this kind is painted with it, ahead of their own look. The DM can't change it; only you can, here.")
        } else if let k = current.flatMap({ session.visualGuide.kind(of: $0) }) {
            Text("One of the \(k.name): their shared look comes first in every picture, so describe only what's \(entry.name)'s own here.")
        } else {
            Text("The look when the story first met \(entry.name), and a fix here changes it everywhere. A change in the story goes under Changes over time.")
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
                    Text("Only how pictures are painted: medium, lighting and mood, in 10 to 25 words. Anything else named here shows up in every picture, and named colours get painted into everyone's clothes. New pictures use it, the reference sheets are painted again in it, and you can choose to paint the old pictures again.")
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
                if let tips = session.lookTip(DescriptionCheck.styleKey) { review = tips; reviewed = style }   // from "Review everything"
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
