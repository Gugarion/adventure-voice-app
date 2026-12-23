import SwiftUI
import UIKit

// Themes on screen: Settings > App theme (the player's app theme, light or dark, plain story text, their own themes),
// the theme editor (exact colours, or quick mode from two), and a story's Story theme page (the host's Off, Suggest
// or Lock, each player's own pick, and a link to App theme). The rules are Core/ThemeRules.swift and Core/ThemeChoice.swift.

/// Settings > App theme.
struct ThemeSettingsView: View {
    @ObservedObject private var themes = Themes.shared
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.dark.rawValue

    var body: some View {
        Form {
            Section {
                Picker("Light or dark", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.label).tag($0.rawValue) }
                }
            } footer: {
                Text("Every theme has a light and a dark version. This stays your choice, even when a host sets a table's theme.")
            }
            Section {
                ForEach(themes.all) { t in
                    ThemeRow(theme: t, picked: themes.shelf.app == t.id) { themes.setApp(t.id) }
                }
            } header: { Text("App theme") } footer: {
                Text("The library, settings and your stories, unless a story or its host sets its own.")
            }
            Section {
                Toggle("Plain story text", isOn: Binding(get: { themes.shelf.plainStoryText }, set: { themes.setPlainStoryText($0) }))
            } footer: {
                Text("Story text stays in the Standard type, even in themes with a storybook or terminal look.")
            }
            Section("My themes") {
                ForEach(themes.shelf.custom) { t in
                    NavigationLink {
                        ThemeEditor(start: t) { _ = themes.save($0) }
                    } label: {
                        HStack {
                            ThemeLabel(theme: t)
                            Spacer(minLength: 0)
                            RowActionsButton(name: t.name, actions: actions(t))
                        }
                    }
                    .rowActions(t.name, actions(t), button: false)
                }
                NavigationLink {
                    ThemeEditor(start: newTheme) { _ = themes.save($0) }
                } label: {
                    Label("New theme", systemImage: "plus")
                }
            }
        }
        .navigationTitle("App theme")
    }

    /// A new theme starts as a copy of the app theme, to change from there.
    private var newTheme: Theme {
        var t = themes.appTheme
        t.id = ""
        t.name = "My theme"
        return t
    }

    /// A theme of your own: Delete, asked first.
    private func actions(_ t: Theme) -> [RowAction] {
        [.remove("Delete", ask: "Delete \u{201C}\(t.name)\u{201D}?", message: "Anything using it goes back to Ember.") { themes.delete(t.id) }]
    }
}

/// A theme's name with a small swatch of its colours, in the appearance showing now.
struct ThemeLabel: View {
    let theme: Theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            ThemeSwatch(palette: theme.palette(dark: scheme == .dark))
            VStack(alignment: .leading, spacing: 2) {
                Text(theme.name).oneLine()
                Text(theme.type.title).font(.caption).foregroundStyle(.secondary).oneLine()
            }
        }
    }
}

/// A row to pick a theme, with a check on the one picked.
struct ThemeRow: View {
    let theme: Theme
    let picked: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack {
                ThemeLabel(theme: theme)
                Spacer(minLength: 8)
                if picked { Image(systemName: "checkmark").foregroundStyle(.theme(.accent)) }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.theme(.text))
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// A pick with words instead of a theme ("Same as the story"). Its icon keeps the words in line with the themes' names.
private struct PlainPickRow: View {
    let title: String
    let icon: String
    let picked: Bool
    let pick: () -> Void
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 30      // as wide as a ThemeSwatch

    var body: some View {
        Button(action: pick) {
            HStack {
                HStack(spacing: 12) {
                    Image(systemName: icon).frame(width: iconWidth).accessibilityHidden(true)
                    Text(title)
                }
                Spacer(minLength: 8)
                if picked { Image(systemName: "checkmark").foregroundStyle(.theme(.accent)) }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.theme(.text))
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// Three dots: the background with the accent and text on it.
struct ThemeSwatch: View {
    let palette: ThemePalette
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().fill(Color(palette.rgb(.background)))
            Circle().strokeBorder(Color(palette.rgb(.quietText)).opacity(0.5), lineWidth: 1)
            HStack(spacing: size * 0.08) {
                Circle().fill(Color(palette.rgb(.accent))).frame(width: size * 0.3)
                Circle().fill(Color(palette.rgb(.text))).frame(width: size * 0.3)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Makes or changes a theme from exact colours. Quick mode works out six of the colours from an accent and a
/// background. Hard-to-read pairs are flagged with a nearby colour that reads well; nothing stops saving.
struct ThemeEditor: View {
    let save: (Theme) -> Void
    @State private var draft: Theme
    @State private var editingDark: Bool
    @State private var quick = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    init(start: Theme, quick: Bool = true, save: @escaping (Theme) -> Void) {
        self.save = save
        _draft = State(initialValue: start)
        _editingDark = State(initialValue: true)
        _quick = State(initialValue: quick)
    }

    private var palette: ThemePalette { draft.palette(dark: editingDark) }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $draft.name)
                Picker("Type", selection: $draft.type) {
                    ForEach(ThemeType.allCases) { Text($0.title).tag($0) }
                }
            }
            Section {
                Picker("Version", selection: $editingDark) {
                    Text("Dark").tag(true)
                    Text("Light").tag(false)
                }
                .pickerStyle(.segmented)
                Toggle("Quick colours", isOn: $quick)
            } footer: {
                Text(quick ? "Pick an accent and a background; the rest are worked out to match and stay easy to read."
                           : "Every colour, exactly. Tap a colour to pick it, or type its hex code.")
            }
            if quick {
                Section("Colours") {
                    colourRow(.accent, quickFill: true)
                    colourRow(.background, quickFill: true)
                }
            } else {
                Section("Colours") {
                    ForEach(ThemeRole.allCases) { colourRow($0, quickFill: false) }
                }
            }
            Section {
                Button {
                    let other = ThemeRules.otherAppearance(of: palette)
                    if editingDark { draft.light = other } else { draft.dark = other }
                } label: {
                    Label(editingDark ? "Make the light version from this" : "Make the dark version from this",
                          systemImage: "circle.lefthalf.filled")
                }
            }
            problems
            Section("Preview") {
                ThemePreview()
                    .themed(draft)
                    .environment(\.colorScheme, editingDark ? .dark : .light)
                    .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle(draft.name.isEmpty ? "Theme" : draft.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Save") { save(draft); dismiss() }
        }
        .onAppear { editingDark = scheme == .dark }
    }

    @ViewBuilder private var problems: some View {
        let found = ThemeRules.problems(palette)
        if !found.isEmpty {
            Section {
                ForEach(found, id: \.self) { p in
                    VStack(alignment: .leading, spacing: 8) {
                        Label("\(p.front.title) on \(p.back.title.lowercased()) is hard to read (\(String(format: "%.1f", p.ratio)) to 1).",
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.theme(.alert))
                        HStack {
                            Circle().fill(Color(ThemeColor(hex: p.suggestion) ?? .white)).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(.theme(.quietText, 0.5), lineWidth: 1))
                            Button("Use \(p.suggestion)") { set(p.front, p.suggestion) }
                                .pill()
                        }
                    }
                }
            } header: { Text("Easy to read") } footer: {
                Text("A suggestion only: you can save the theme as it is.")
            }
        }
    }

    private func colourRow(_ role: ThemeRole, quickFill: Bool) -> some View {
        let hex = palette[role]
        return HStack {
            ColorPicker(role.title, selection: Binding(
                get: { Color(ThemeColor(hex: hex) ?? .black) },
                set: { set(role, Self.hex($0), quickFill: quickFill) }), supportsOpacity: false)
            TextField("#RRGGBB", text: Binding(
                get: { hex },
                set: { typed in if let c = ThemeColor(hex: typed) { set(role, c.hex, quickFill: quickFill) } }))
                .font(.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
        }
    }

    private func set(_ role: ThemeRole, _ hex: String, quickFill: Bool = false) {
        var p = palette
        p[role] = hex
        if quickFill { p = ThemeRules.fill(accent: p.accent, background: p.background) }
        if editingDark { draft.dark = p } else { draft.light = p }
    }

    private static func hex(_ c: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return ThemeColor(r: Double(r), g: Double(g), b: Double(b)).hex
    }
}

/// A small sample of a story screen, drawn in the theme above it.
struct ThemePreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The lantern gutters as the ferry scrapes the far bank. Someone is waiting on the jetty.")
                .storyText()
            Text("Chapter 2").font(.caption).foregroundStyle(.theme(.quietText))
            VStack(alignment: .leading, spacing: 6) {
                Text("A  Call out to them").padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.theme(.card), in: RoundedRectangle(cornerRadius: 8))
                Text("B  Wait in the dark").padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.theme(.accent, 0.22), in: RoundedRectangle(cornerRadius: 8))
            }
            ButtonRow {
                Button("Send") {}.pill(prominent: true)
                Button("Ask the DM") {}.pill()
            }
            HStack(spacing: 16) {
                Label("Sent", systemImage: "checkmark.circle").foregroundStyle(.theme(.success)).oneLine()
                Label("No connection", systemImage: "exclamationmark.triangle").foregroundStyle(.theme(.alert)).oneLine()
            }
            .font(.caption)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.theme(.background))
        .foregroundStyle(.theme(.text))
        .accessibilityElement(children: .contain)
    }
}

/// A story's Story theme page on the host's phone (and in a story played alone, where the player is the host): the
/// story's theme, how it's shared with the table, and this player's own pick.
struct StoryThemeView: View {
    let storyID: UUID
    let multiplayer: Bool
    let start: TableTheme?
    let save: (TableTheme?) -> Void
    @State private var table: TableTheme?
    @ObservedObject private var themes = Themes.shared
    @Environment(\.dismiss) private var dismiss

    init(storyID: UUID, multiplayer: Bool, table: TableTheme?, save: @escaping (TableTheme?) -> Void) {
        self.storyID = storyID
        self.multiplayer = multiplayer
        self.start = table
        self.save = save
        _table = State(initialValue: table)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PlainPickRow(title: "None: everyone's own theme", icon: "person.2", picked: table == nil) { set(nil) }
                    ForEach(themes.all) { t in
                        ThemeRow(theme: t, picked: table?.theme.id == t.id) {
                            set(TableTheme(mode: table?.mode ?? .suggest, theme: t, sharedScreenLight: table?.sharedScreenLight))
                        }
                    }
                    if let t = table?.theme, !themes.all.contains(where: { $0.id == t.id }) {
                        ThemeRow(theme: t, picked: true) {}
                    }
                } header: { Text("Story theme") }
                if let t = table {
                    Section {
                        NavigationLink {
                            ThemeEditor(start: t.theme) { edited in
                                var e = edited
                                if e.builtIn { e.id = "story-" + UUID().uuidString.lowercased() }
                                set(TableTheme(mode: t.mode, theme: e, sharedScreenLight: t.sharedScreenLight))
                            }
                        } label: { Label("Change its colours", systemImage: "paintpalette") }
                        Button("Save to my themes", systemImage: "square.and.arrow.down") { _ = themes.keepCopy(t.theme) }
                            .disabled(t.theme.builtIn)
                    }
                    if multiplayer {
                        Section {
                            Picker("At the table", selection: Binding(get: { t.mode }, set: { m in
                                set(TableTheme(mode: m, theme: t.theme, sharedScreenLight: t.sharedScreenLight))
                            })) {
                                ForEach(TableTheme.Mode.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            Toggle("Light on the shared screen", isOn: Binding(get: { t.sharedScreenLight == true }, set: { on in
                                set(TableTheme(mode: t.mode, theme: t.theme, sharedScreenLight: on ? true : nil))
                            }))
                        } header: { Text("At the table") } footer: {
                            Text(t.mode.about + " Only the story screens change; the library and settings stay each player's own.")
                        }
                    }
                }
                OwnStoryPick(storyID: storyID, table: table)
                AppThemeLink()
            }
            .navigationTitle("Story theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .storyThemed(story: storyID, table: table)          // shows the change as it's made
    }

    private func set(_ t: TableTheme?) {
        table = t
        save(t)
    }
}

/// A story's Story theme page on a joined phone: this player's own pick, and the host's theme to keep a copy of.
struct GuestThemeView: View {
    let storyID: UUID?
    let table: TableTheme?
    @ObservedObject private var themes = Themes.shared
    @State private var kept = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let t = table, t.mode != .off {
                    Section {
                        ThemeLabel(theme: t.theme)
                        Button(kept ? "Saved to my themes" : "Save a copy", systemImage: kept ? "checkmark" : "square.and.arrow.down") {
                            themes.keepCopy(t.theme)
                            kept = true
                        }
                        .disabled(kept || t.theme.builtIn)
                    } header: { Text("The table's theme") } footer: {
                        Text(t.mode == .lock ? "The host set this table's look." : "The host suggests this theme for the story.")
                    }
                }
                if let storyID { OwnStoryPick(storyID: storyID, table: table) }
                AppThemeLink()
            }
            .navigationTitle("Story theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .storyThemed(story: storyID, table: table)
    }
}

/// "Just me": the player's own theme for one story. Under a host's lock it shows why it has no effect here, and
/// stays open, since the library and settings keep the player's app theme.
private struct OwnStoryPick: View {
    let storyID: UUID
    let table: TableTheme?
    @ObservedObject private var themes = Themes.shared

    var body: some View {
        let locked = ThemeChoice.locked(.story, table: table)
        let pick = themes.shelf.stories[storyID.uuidString]
        Section {
            if locked {
                Label("The host set this table's look.", systemImage: "lock.fill").foregroundStyle(.theme(.quietText))
            }
            PlainPickRow(title: "Same as the story", icon: "book", picked: pick == nil) { themes.setPick(nil, story: storyID) }
            ForEach(themes.all) { t in
                ThemeRow(theme: t, picked: pick == t.id) { themes.setPick(t.id, story: storyID) }
            }
        } header: { Text("Just me") } footer: {
            Text("Your own theme for this story, on this phone.")
        }
        .disabled(locked)
    }
}

/// The way from a story's Story theme page to the player's App theme in App settings: the same page, not a copy,
/// drawn in the player's own theme as App settings is.
private struct AppThemeLink: View {
    var body: some View {
        Section {
            NavigationLink("App theme") { ThemeSettingsView().appThemed() }
        } footer: {
            Text("Light or dark, the app's theme and plain story text, for every story.")
        }
    }
}
