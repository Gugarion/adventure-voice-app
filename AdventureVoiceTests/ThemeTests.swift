import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Themes: every built-in reads well, quick fill and fixes always reach readable colours, which theme a screen
/// shows (a host's lock covers story screens only), the shared screen, and the player's saved themes.
final class ThemeTests: XCTestCase {
    // MARK: Colours

    func testHexRoundTrips() {
        XCTAssertEqual(ThemeColor(hex: "#FF9F0A")?.hex, "#FF9F0A")
        XCTAssertEqual(ThemeColor(hex: "00ff00")?.hex, "#00FF00")
        XCTAssertNil(ThemeColor(hex: "#FFF"))
        XCTAssertNil(ThemeColor(hex: "orange"))
    }

    func testContrastMatchesWCAG() {
        XCTAssertEqual(ThemeColor.white.contrast(with: .black), 21, accuracy: 0.01)
        XCTAssertEqual(ThemeColor.white.contrast(with: .white), 1, accuracy: 0.001)
        // #767676 on white is the usual 4.54 example.
        XCTAssertEqual(ThemeColor(hex: "#767676")!.contrast(with: .white), 4.54, accuracy: 0.01)
    }

    func testEveryBuiltInThemeReadsInDarkAndLight() {
        for t in Theme.defaults {
            for dark in [true, false] {
                let p = t.palette(dark: dark)
                let found = ThemeRules.problems(p)
                XCTAssertTrue(found.isEmpty, "\(t.name) \(dark ? "dark" : "light"): "
                              + found.map { "\($0.front.rawValue) on \($0.back.rawValue) \(String(format: "%.2f", $0.ratio))" }.joined(separator: ", "))
                XCTAssertEqual(p.isDark, dark, "\(t.name) \(dark ? "dark" : "light") background is the wrong way round")
                for role in ThemeRole.allCases { XCTAssertNotNil(ThemeColor(hex: p[role]), "\(t.name) \(role)") }
            }
        }
        XCTAssertEqual(Set(Theme.defaults.map(\.id)).count, Theme.defaults.count)
        XCTAssertEqual(Theme.defaults.first, .ember)
    }

    func testAHardPairIsFoundWithAReadableSuggestion() {
        var p = Theme.ember.dark
        p.quietText = "#333333"                       // dark grey on black
        let found = ThemeRules.problems(p)
        let pr = try? XCTUnwrap(found.first { $0.front == .quietText && $0.back == .background })
        XCTAssertNotNil(pr)
        let s = ThemeColor(hex: pr!.suggestion)!
        XCTAssertGreaterThanOrEqual(s.contrast(with: p.rgb(.background)), ThemeRules.minimumContrast)
        XCTAssertGreaterThanOrEqual(s.contrast(with: p.rgb(.card)), ThemeRules.minimumContrast)
    }

    func testFixedAlwaysReads() {
        let ugly = ThemePalette(background: "#808080", card: "#888888", text: "#7A7A7A", quietText: "#909090",
                                accent: "#8A8A00", onAccent: "#8A8A00", alert: "#807070", success: "#708070")
        XCTAssertTrue(ThemeRules.problems(ThemeRules.fixed(ugly)).isEmpty)
    }

    func testQuickFillReadsForManyPairs() {
        let backgrounds = ["#000000", "#FFFFFF", "#1A2B3C", "#F5E6C8", "#3B0A45", "#0F3D2E", "#7F7F7F", "#C0C0FF"]
        let accents = ["#FF0000", "#00FF00", "#0000FF", "#FFFF00", "#FF9F0A", "#777777", "#000000", "#FFFFFF"]
        for bg in backgrounds {
            for a in accents {
                let p = ThemeRules.fill(accent: a, background: bg)
                XCTAssertTrue(ThemeRules.problems(p).isEmpty, "accent \(a) on \(bg): \(ThemeRules.problems(p))")
                XCTAssertEqual(p.background, bg)
            }
        }
    }

    func testOtherAppearanceFlipsAndReads() {
        for t in Theme.defaults {
            let light = ThemeRules.otherAppearance(of: t.dark)
            XCTAssertFalse(light.isDark, t.name)
            XCTAssertTrue(ThemeRules.problems(light).isEmpty, t.name)
            let dark = ThemeRules.otherAppearance(of: t.light)
            XCTAssertTrue(dark.isDark, t.name)
            XCTAssertTrue(ThemeRules.problems(dark).isEmpty, t.name)
        }
    }

    func testIncreaseContrastFixesOnlyOnThatPhone() {
        var t = Theme.ember
        t.dark.quietText = "#3A3A3A"
        XCTAssertFalse(ThemeRules.problems(ThemeChoice.look(t, dark: true, increaseContrast: false)).isEmpty)
        XCTAssertTrue(ThemeRules.problems(ThemeChoice.look(t, dark: true, increaseContrast: true)).isEmpty)
        XCTAssertEqual(t.dark.quietText, "#3A3A3A")   // the theme itself is untouched
    }

    // MARK: Which theme shows

    private let parchment = Theme.defaults.first { $0.id == "parchment" }!
    private let starlight = Theme.defaults.first { $0.id == "starlight" }!
    private let abyss = Theme.defaults.first { $0.id == "abyss" }!

    func testAppScreensAlwaysShowThePlayersAppTheme() {
        let locked = TableTheme(mode: .lock, theme: abyss)
        XCTAssertEqual(ThemeChoice.theme(for: .app, app: parchment, ownPick: starlight, table: locked), parchment)
        XCTAssertFalse(ThemeChoice.locked(.app, table: locked))
    }

    func testALockWinsOnStoryScreens() {
        let locked = TableTheme(mode: .lock, theme: abyss)
        XCTAssertEqual(ThemeChoice.theme(for: .story, app: parchment, ownPick: starlight, table: locked), abyss)
        XCTAssertTrue(ThemeChoice.locked(.story, table: locked))
    }

    func testOwnPickBeatsASuggestion() {
        let suggested = TableTheme(mode: .suggest, theme: abyss)
        XCTAssertEqual(ThemeChoice.theme(for: .story, app: parchment, ownPick: starlight, table: suggested), starlight)
        XCTAssertEqual(ThemeChoice.theme(for: .story, app: parchment, ownPick: nil, table: suggested), abyss)
        XCTAssertFalse(ThemeChoice.locked(.story, table: suggested))
    }

    func testOffAndNoTableThemeFallBackToTheApp() {
        XCTAssertEqual(ThemeChoice.theme(for: .story, app: parchment, ownPick: nil, table: TableTheme(mode: .off, theme: abyss)), parchment)
        XCTAssertEqual(ThemeChoice.theme(for: .story, app: parchment, ownPick: nil, table: nil), parchment)
    }

    func testSharedScreenShowsTheTablesThemeDarkUnlessChosen() {
        XCTAssertEqual(ThemeChoice.sharedScreen(nil).theme, .ember)
        XCTAssertTrue(ThemeChoice.sharedScreen(nil).dark)
        XCTAssertEqual(ThemeChoice.sharedScreen(TableTheme(mode: .off, theme: abyss)).theme, .ember)
        XCTAssertEqual(ThemeChoice.sharedScreen(TableTheme(mode: .suggest, theme: abyss)).theme, abyss)
        let light = TableTheme(mode: .lock, theme: abyss, sharedScreenLight: true)
        XCTAssertEqual(ThemeChoice.sharedScreen(light).theme, abyss)
        XCTAssertFalse(ThemeChoice.sharedScreen(light).dark)
    }

    func testTheTableThemeReachesTheSharedScreen() {
        var s = TableState(storyID: UUID(), title: "The Lantern Road", chapter: 1, entries: [], live: "", busy: false,
                           seats: [], mode: .narrative, spotlight: nil, reaction: nil, you: nil, yourMove: nil, skipVote: nil)
        s.theme = TableTheme(mode: .lock, theme: abyss)
        XCTAssertEqual(TableWire.forDisplay(s, world: nil).theme, s.theme)
    }

    func testTableStateWithoutAThemeStillDecodes() throws {
        let s = TableState(storyID: nil, title: "T", chapter: 1, entries: [], live: "", busy: false, seats: [],
                           mode: .narrative, spotlight: nil, reaction: nil, you: nil, yourMove: nil, skipVote: nil)
        let back = try JSONDecoder().decode(TableState.self, from: JSONEncoder().encode(s))
        XCTAssertNil(back.theme)
    }

    // MARK: Saved themes

    private func store() -> ThemeStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("themes-" + UUID().uuidString)
        return ThemeStore(root: root)
    }

    func testANewPhoneStartsOnEmber() {
        let s = store()
        XCTAssertEqual(s.appTheme, .ember)
        XCTAssertEqual(s.all.count, Theme.defaults.count)
    }

    func testSavingOverABuiltInMakesANewTheme() {
        let s = store()
        var t = parchment
        t.name = "  My parchment  "
        t.dark.accent = "#FF0000"
        let saved = s.save(t)
        XCTAssertNotEqual(saved.id, parchment.id)
        XCTAssertEqual(saved.name, "My parchment")
        XCTAssertEqual(s.theme("parchment"), parchment)       // the default never changes
        XCTAssertEqual(s.shelf.custom.count, 1)
        // Saving again changes the same one.
        var again = saved
        again.name = ""
        s.save(again)
        XCTAssertEqual(s.shelf.custom.count, 1)
        XCTAssertEqual(s.shelf.custom[0].name, "My theme")
    }

    func testPicksAndCustomThemesSurviveReopening() {
        let s = store()
        let story = UUID()
        let mine = s.save(Theme(id: "", name: "Moss", dark: ThemeRules.fill(accent: "#88CC44", background: "#0A140A"),
                                light: ThemeRules.fill(accent: "#2E5E10", background: "#F0F5EC"), type: .rounded))
        s.setApp(mine.id)
        s.setPick("starlight", story: story)
        s.setPlainStoryText(true)
        let reopened = ThemeStore(root: s.url.deletingLastPathComponent().deletingLastPathComponent())
        XCTAssertEqual(reopened.appTheme, mine)
        XCTAssertEqual(reopened.ownPick(story: story), starlight)
        XCTAssertTrue(reopened.shelf.plainStoryText)
    }

    func testDeletingAThemeLeavesNothingPointingAtIt() {
        let s = store()
        let story = UUID()
        let mine = s.save(Theme(id: "", name: "Moss", dark: Theme.ember.dark, light: Theme.ember.light))
        s.setApp(mine.id)
        s.setPick(mine.id, story: story)
        s.delete(mine.id)
        XCTAssertEqual(s.appTheme, .ember)
        XCTAssertNil(s.ownPick(story: story))
        XCTAssertTrue(s.shelf.stories.isEmpty)
        s.delete("ember")                                     // built-ins can't be deleted
        XCTAssertNotNil(s.theme("ember"))
    }

    func testAForgottenStoryTakesItsPick() {
        let s = store()
        let story = UUID()
        s.setPick("abyss", story: story)
        s.forget(story: story)
        XCTAssertNil(s.ownPick(story: story))
    }

    func testKeepingACopyOfATableThemeHappensOnce() {
        let s = store()
        var t = abyss
        t.id = "custom-host-made"
        t.dark.accent = "#00FFAA"
        let a = s.keepCopy(t)
        let b = s.keepCopy(t)
        XCTAssertEqual(a.id, b.id)
        XCTAssertEqual(s.shelf.custom.count, 1)
    }

    func testPicksOfMissingThemesAreRefused() {
        let s = store()
        s.setApp("nope")
        XCTAssertEqual(s.appTheme, .ember)
        s.setPick("nope", story: UUID())
        XCTAssertTrue(s.shelf.stories.isEmpty)
    }

    // MARK: The DM's suggest_theme

    func testTheDMCanPickABuiltInTheme() {
        let s = DMToolRules.applyThemeSuggestion(["theme": " Abyss "], to: nil)
        XCTAssertEqual(s.theme?.theme, abyss)
        XCTAssertEqual(s.theme?.mode, .suggest)
    }

    func testTheDMsOwnStoryThemeReadsInBothVersions() throws {
        let s = DMToolRules.applyThemeSuggestion(["name": "Ashen Court", "accent": "#7A1F1F", "background": "#14100E", "type": "storybook"],
                                                 to: TableTheme(mode: .lock, theme: .ember, sharedScreenLight: true), newID: { "story-x" })
        let t = try XCTUnwrap(s.theme)
        XCTAssertEqual(t.mode, .lock)
        XCTAssertEqual(t.sharedScreenLight, true)
        XCTAssertEqual(t.theme.id, "story-x")
        XCTAssertEqual(t.theme.name, "Ashen Court")
        XCTAssertEqual(t.theme.type, .storybook)
        XCTAssertTrue(t.theme.dark.isDark)
        XCTAssertFalse(t.theme.light.isDark)
        XCTAssertTrue(ThemeRules.problems(t.theme.dark).isEmpty)
        XCTAssertTrue(ThemeRules.problems(t.theme.light).isEmpty)
    }

    func testALightBackgroundBecomesTheLightVersion() throws {
        let t = try XCTUnwrap(DMToolRules.applyThemeSuggestion(["accent": "#2E5E10", "background": "#F0F5EC"], to: nil).theme)
        XCTAssertEqual(t.theme.light.background, "#F0F5EC")
        XCTAssertTrue(t.theme.dark.isDark)
    }

    func testABadSuggestionSavesNothing() {
        XCTAssertNil(DMToolRules.applyThemeSuggestion(["theme": "sparkles"], to: nil).theme)
        XCTAssertNil(DMToolRules.applyThemeSuggestion(["accent": "red", "background": "#000000"], to: nil).theme)
        XCTAssertNil(DMToolRules.applyThemeSuggestion([:], to: nil).theme)
    }

    func testTheToolIsOfferedAtEveryTable() {
        XCTAssertEqual(TableTheme.tool["name"]?.stringValue, TableTheme.toolName)
        let ids = TableTheme.tool["input_schema"]?["properties"]?["theme"]?["enum"]?.arrayValue?.compactMap(\.stringValue)
        XCTAssertEqual(ids, Theme.defaults.map(\.id))
        for multiplayer in [false, true] {
            XCTAssertTrue(DMTools.tools(multiplayer: multiplayer).map(\.name).contains(TableTheme.toolName))
        }
    }
}
