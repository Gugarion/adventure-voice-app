import Foundation

// MARK: The DM's suggest_theme tool: a theme for the story at session zero, from its genre and tone

extension TableTheme {
    static let toolName = "suggest_theme"

    /// The DM's tool: one of the built-in themes by id, or a story theme of its own from an accent and a
    /// background (the app works out the other colours and the other appearance so everything reads).
    static var tool: JSON {
        let builtIn = Theme.defaults.map { "\($0.id) (\($0.name), \($0.type.title) type)" }.joined(separator: ", ")
        return [
            "name": .string(toolName),
            "description": .string("Suggest a look for the app while this story is played: colours and type that fit its genre and tone. Call it once at the end of session zero, before save_bible, and later only when the host (or the player, in a one-player story) asks for a different look. Either pick a built-in theme, or give a story theme of its own with an accent and a background colour. The host can change it or how it's shared with the table in the app; never mention colours or themes in the story itself. Built-in themes: \(builtIn)."),
            "input_schema": [
                "type": "object",
                "properties": [
                    "theme": ["type": "string", "enum": .array(Theme.defaults.map { .string($0.id) }),
                              "description": "A built-in theme. Leave out to make a story theme with name, accent and background."],
                    "name": ["type": "string", "description": .string("A story theme's name, at most \(Theme.maxNameLength) characters, like 'Ashen Court' or 'Deep Station'. No character names.")],
                    "accent": ["type": "string", "description": "A story theme's accent colour as #RRGGBB: buttons, highlights and the line being read."],
                    "background": ["type": "string", "description": "A story theme's background as #RRGGBB, dark or light. The app makes the other version."],
                    "type": ["type": "string", "enum": .array(ThemeType.allCases.map { .string($0.rawValue) }),
                             "description": "A story theme's type: standard, storybook (serif), rounded or terminal (monospaced)."],
                ],
                "additionalProperties": false,
            ],
        ]
    }
}

extension DMToolRules {
    /// What the DM is told when a suggest_theme call answers a message from a joined phone.
    static let onlyHostSetsTheme = "Only the host sets the story's theme, so nothing was saved. If a player asked for a different look, carry on with the story; the host can change it in the app, and each player can pick their own."

    struct ThemeSuggestion {
        var theme: TableTheme?         // nil: nothing usable was sent, so nothing is saved
        var summary: String            // what the DM is told
    }

    /// The DM's suggest_theme call as the story's theme. How it's shared (Off, Suggest, Lock) stays the host's:
    /// a story without a theme yet gets Suggest, so players can still pick their own.
    static func applyThemeSuggestion(_ input: JSON, to current: TableTheme?, newID: () -> String = { "story-" + UUID().uuidString.lowercased() }) -> ThemeSuggestion {
        let theme: Theme
        if let id = input["theme"]?.stringValue {
            guard let t = Theme.defaults.first(where: { $0.id == id.trimmingCharacters(in: .whitespaces).lowercased() }) else {
                return ThemeSuggestion(theme: nil, summary: "There is no built-in theme called \(id). Nothing was saved. Pick one of " + Theme.defaults.map(\.id).joined(separator: ", ") + ", or give name, accent and background.")
            }
            theme = t
        } else {
            guard let accent = input["accent"]?.stringValue.flatMap(ThemeColor.init(hex:)),
                  let background = input["background"]?.stringValue.flatMap(ThemeColor.init(hex:)) else {
                return ThemeSuggestion(theme: nil, summary: "Send theme, or accent and background as #RRGGBB. Nothing was saved.")
            }
            let p = ThemeRules.fill(accent: accent.hex, background: background.hex)
            let other = ThemeRules.otherAppearance(of: p)
            let type = input["type"]?.stringValue.flatMap { ThemeType(rawValue: $0.lowercased()) } ?? .standard
            theme = Theme(id: newID(), name: ThemeRules.cleanName(input["name"]?.stringValue ?? "Story theme"),
                          dark: p.isDark ? p : other, light: p.isDark ? other : p, type: type)
        }
        let saved = TableTheme(mode: current?.mode ?? .suggest, theme: theme, sharedScreenLight: current?.sharedScreenLight)
        return ThemeSuggestion(theme: saved, summary: "Saved \(theme.name) as the story's theme. The host can change it, or how it's shared with the table, in the app.")
    }
}
