import Foundation

/// A story's theme and how the host shares it with the table. Kept in the story's folder (table-theme.json) and
/// sent to every phone at the table, the shared screen included (TableState.theme). Setting it is the host's,
/// like the other table settings: one person owns a shared choice. Choosing a theme for your own phone is every
/// player's.
struct TableTheme: Codable, Hashable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        /// Everyone uses their own theme; the story theme is only kept.
        case off
        /// The story theme is where everyone starts; a player can pick their own for this story.
        case suggest
        /// Story screens at this table show the story theme on every phone.
        case lock
        var id: String { rawValue }

        var title: String {
            switch self {
            case .off: return "Off"
            case .suggest: return "Suggest"
            case .lock: return "Lock"
            }
        }

        var about: String {
            switch self {
            case .off: return "Everyone sees the story in their own theme."
            case .suggest: return "Everyone starts with this theme and can pick their own."
            case .lock: return "Every phone shows the story in this theme. Light or dark, text size and contrast stay each player's."
            }
        }
    }

    var mode: Mode = .suggest
    var theme: Theme
    /// The shared screen shows the light version (TVs in dim rooms read dark best, so dark unless chosen).
    var sharedScreenLight: Bool? = nil
}

/// Which theme a screen shows. One order, highest first:
/// 1. the player's accessibility settings (applied after, in `look`): they always win, even over a lock;
/// 2. the host's lock, on story screens;
/// 3. the player's own pick for this story;
/// 4. the story theme, when the host suggests it;
/// 5. the player's app theme, which is also what the library and settings always show.
enum ThemeChoice {
    enum Screen { case app, story }

    static func theme(for screen: Screen, app: Theme, ownPick: Theme?, table: TableTheme?) -> Theme {
        guard screen == .story else { return app }
        if let table, table.mode == .lock { return table.theme }
        if let ownPick { return ownPick }
        if let table, table.mode == .suggest { return table.theme }
        return app
    }

    /// The shared screen has no player: it shows the table's theme (lock or suggestion), otherwise Ember, dark
    /// unless the host chose light for it.
    static func sharedScreen(_ table: TableTheme?) -> (theme: Theme, dark: Bool) {
        guard let table, table.mode != .off else { return (.ember, true) }
        return (table.theme, table.sharedScreenLight != true)
    }

    /// Whether a lock is holding this screen, so the theme picker can say "The host set this table's look."
    static func locked(_ screen: Screen, table: TableTheme?) -> Bool {
        screen == .story && table?.mode == .lock
    }

    /// The colours a phone draws: the theme's palette for its appearance, with every hard-to-read pair fixed
    /// when the player has Increase Contrast on (on that phone only).
    static func look(_ theme: Theme, dark: Bool, increaseContrast: Bool) -> ThemePalette {
        let p = theme.palette(dark: dark)
        return increaseContrast ? ThemeRules.fixed(p) : p
    }
}
