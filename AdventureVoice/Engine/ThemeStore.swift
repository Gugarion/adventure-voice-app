import Foundation

/// A player's own themes and picks: the custom themes they made or saved from a table, the theme for the app,
/// their own pick per story, and whether story text stays in the Standard type. One file (Themes/themes.json),
/// synced between the player's own devices with their stories.
struct ThemeShelf: Codable, Hashable {
    var custom: [Theme] = []
    var app: String = Theme.ember.id
    var stories: [String: String] = [:]          // story id -> theme id, the player's own pick for that story
    var plainStoryText: Bool = false
}

final class ThemeStore {
    static let folder = "Themes"
    let url: URL
    private(set) var shelf: ThemeShelf

    /// `root` is the folder holding the Themes folder (Application Support in the app).
    init(root: URL) {
        url = root.appendingPathComponent(Self.folder, isDirectory: true).appendingPathComponent("themes.json")
        shelf = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(ThemeShelf.self, from: $0) } ?? ThemeShelf()
    }

    /// Reads the file again (after a sync brought a newer one from another device).
    func reload() {
        shelf = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(ThemeShelf.self, from: $0) } ?? ThemeShelf()
    }

    /// The defaults, then the player's own.
    var all: [Theme] { Theme.defaults + shelf.custom }

    func theme(_ id: String?) -> Theme? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    var appTheme: Theme { theme(shelf.app) ?? .ember }

    func ownPick(story: UUID) -> Theme? { theme(shelf.stories[story.uuidString]) }

    func setApp(_ id: String) {
        shelf.app = theme(id) == nil ? Theme.ember.id : id
        save()
    }

    /// The player's own theme for one story; nil goes back to the table's or the app's.
    func setPick(_ id: String?, story: UUID) {
        shelf.stories[story.uuidString] = id.flatMap { theme($0) == nil ? nil : $0 }
        save()
    }

    func setPlainStoryText(_ on: Bool) {
        shelf.plainStoryText = on
        save()
    }

    /// Saves a custom theme: a new one, or changes to one of the player's own. Saving over a built-in makes a new
    /// theme, so the defaults never change. Returns the theme as saved.
    @discardableResult
    func save(_ t: Theme) -> Theme {
        var t = t
        t.name = ThemeRules.cleanName(t.name)
        if t.builtIn || t.id.isEmpty { t.id = "custom-" + UUID().uuidString.lowercased() }
        if let i = shelf.custom.firstIndex(where: { $0.id == t.id }) { shelf.custom[i] = t } else { shelf.custom.append(t) }
        save()
        return t
    }

    /// Save a copy: keeps a theme seen at a table (or anywhere) as the player's own, once.
    @discardableResult
    func keepCopy(_ t: Theme) -> Theme {
        if let same = shelf.custom.first(where: { $0.dark == t.dark && $0.light == t.light && $0.type == t.type }) { return same }
        var c = t
        c.id = ""
        return save(c)
    }

    /// Deletes one of the player's own themes. Anything that used it goes back to Ember (the app) or to no pick
    /// (a story), so nothing points at a theme that isn't there.
    func delete(_ id: String) {
        guard shelf.custom.contains(where: { $0.id == id }) else { return }
        shelf.custom.removeAll { $0.id == id }
        if shelf.app == id { shelf.app = Theme.ember.id }
        shelf.stories = shelf.stories.filter { $0.value != id }
        save()
    }

    /// A story was deleted: its pick goes with it.
    func forget(story: UUID) {
        guard shelf.stories.removeValue(forKey: story.uuidString) != nil else { return }
        save()
    }

    private func save() {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try e.encode(shelf).write(to: url, options: .atomic)
        } catch {}
    }
}

/// A story's theme and how the host shares it, kept as table-theme.json in the story's own folder: it goes when
/// the story is deleted, travels in its backup and syncs with it.
extension StoryStore {
    func tableThemeURL(for s: StoryMeta) -> URL { dir(s).appendingPathComponent("table-theme.json") }

    /// Nil until the host (or the DM's suggestion, once accepted) sets one: the story then shows each player's own.
    func tableTheme(for s: StoryMeta) -> TableTheme? { load(TableTheme.self, tableThemeURL(for: s)) }

    func saveTableTheme(_ t: TableTheme?, for s: StoryMeta) {
        if let t { store(t, tableThemeURL(for: s)) } else { try? FileManager.default.removeItem(at: tableThemeURL(for: s)) }
    }
}
