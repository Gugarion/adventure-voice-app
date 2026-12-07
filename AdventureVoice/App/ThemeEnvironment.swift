import SwiftUI

/// The player's themes on this phone, for the screens: the saved themes and picks (Engine/ThemeStore.swift), kept
/// published so a change shows at once everywhere.
@MainActor
final class Themes: ObservableObject {
    static let shared = Themes()

    let store: ThemeStore
    @Published private(set) var shelf: ThemeShelf

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = ThemeStore(root: support)
        shelf = store.shelf
        // Themes made or picked on the player's other devices arrive with their stories.
        NotificationCenter.default.addObserver(forName: StorySync.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Themes.shared.reload() }
        }
    }

    var all: [Theme] { store.all }
    var appTheme: Theme { store.appTheme }
    func ownPick(story: UUID) -> Theme? { store.ownPick(story: story) }

    func setApp(_ id: String) { store.setApp(id); shelf = store.shelf }
    func setPick(_ id: String?, story: UUID) { store.setPick(id, story: story); shelf = store.shelf }
    func setPlainStoryText(_ on: Bool) { store.setPlainStoryText(on); shelf = store.shelf }
    @discardableResult func save(_ t: Theme) -> Theme { let s = store.save(t); shelf = store.shelf; return s }
    @discardableResult func keepCopy(_ t: Theme) -> Theme { let s = store.keepCopy(t); shelf = store.shelf; return s }
    func delete(_ id: String) { store.delete(id); shelf = store.shelf }
    func forget(story: UUID) { store.forget(story: story); shelf = store.shelf }

    /// A sync brought a newer themes file from another of the player's devices.
    func reload() { store.reload(); shelf = store.shelf }

    /// The theme a story screen shows on this phone (ThemeChoice).
    func storyTheme(story: UUID?, table: TableTheme?) -> Theme {
        ThemeChoice.theme(for: .story, app: appTheme, ownPick: story.flatMap(ownPick), table: table)
    }
}

extension Color {
    init(_ c: ThemeColor) { self.init(red: c.r, green: c.g, blue: c.b) }
}

extension ThemeType {
    var design: Font.Design {
        switch self {
        case .standard: return .default
        case .storybook: return .serif
        case .rounded: return .rounded
        case .terminal: return .monospaced
        }
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.ember }
private struct PlainStoryTextKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The theme this part of the screen is drawn in.
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }

    /// The player keeps story text in the Standard type, whatever the theme's.
    var plainStoryText: Bool {
        get { self[PlainStoryTextKey.self] }
        set { self[PlainStoryTextKey.self] = newValue }
    }

    /// The colours to draw with here: the theme's for this appearance, fixed for Increase Contrast.
    var themePalette: ThemePalette {
        ThemeChoice.look(theme, dark: colorScheme == .dark, increaseContrast: colorSchemeContrast == .increased)
    }
}

/// A colour of the theme, worked out where it's drawn, so a view needs no theme of its own:
/// `.foregroundStyle(.theme(.accent))`, `.background(.theme(.accent, 0.12), in: Capsule())`. Every colour the
/// app draws comes from here (ThemeColourRulesTests).
struct ThemeStyle: ShapeStyle {
    let role: ThemeRole
    var opacity: Double = 1

    func resolve(in environment: EnvironmentValues) -> Color {
        Color(environment.themePalette.rgb(role)).opacity(opacity)
    }
}

extension ShapeStyle where Self == ThemeStyle {
    static func theme(_ role: ThemeRole, _ opacity: Double = 1) -> ThemeStyle { ThemeStyle(role: role, opacity: opacity) }
}

/// Draws a screen or window in the theme above it: background, text colour, accent and type family. Every window
/// gets it (WindowHost), and `.themed` puts it on a screen with its own theme.
struct ThemeSurface: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .tint(ThemeStyle.theme(.accent))
            .foregroundStyle(.theme(.text))
            .fontDesign(theme.type.design)
            .scrollContentBackground(.hidden)
            .background(.theme(.background))
    }
}

extension View {
    /// This screen, and the windows it opens, in `theme`.
    func themed(_ theme: Theme) -> some View {
        modifier(ThemeSurface())
            .environment(\.theme, theme)
            .transformEnvironment(\.windows) { $0.theme = theme }
    }

    /// The player's app theme: the library, settings and everything outside a story.
    func appThemed() -> some View { modifier(AppThemed()) }

    /// A story screen: the theme ThemeChoice picks for this story and table on this phone.
    func storyThemed(story: UUID?, table: TableTheme?) -> some View { modifier(StoryThemed(story: story, table: table)) }

    /// Story text: in the Standard type when the player asked for plain story text.
    func storyText() -> some View { modifier(StoryTextType()) }
}

private struct AppThemed: ViewModifier {
    @ObservedObject private var themes = Themes.shared
    func body(content: Content) -> some View {
        content.themed(themes.appTheme).environment(\.plainStoryText, themes.shelf.plainStoryText)
    }
}

private struct StoryThemed: ViewModifier {
    let story: UUID?
    let table: TableTheme?
    @ObservedObject private var themes = Themes.shared
    func body(content: Content) -> some View {
        content.themed(themes.storyTheme(story: story, table: table)).environment(\.plainStoryText, themes.shelf.plainStoryText)
    }
}

private struct StoryTextType: ViewModifier {
    @Environment(\.plainStoryText) private var plain
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.fontDesign(plain ? .default : theme.type.design)
    }
}
