import Foundation

/// The rules a table plays by that shape the storytelling. One record, filled in three ways that all write the
/// same thing: the DM's opening interview, a short wizard (a slider per rule plus a box for anything in words),
/// or the same pages opened again later. The DM is given the current rules with every turn, so a change takes
/// effect on the next one. Content limits stay with the content dials (ContentDial), shown on the Content page.
/// The first page, Rules, says what decides outcomes: the story alone, fate checks the app draws, or the table's
/// own house rules.
struct TableRules: Codable, Hashable {
    enum Page: String, Codable, CaseIterable, Identifiable {
        case rules, story, challenge, content, table, narration
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    /// What decides how things turn out (the Rules page). One choice, so fate checks have one control.
    enum System: String, Codable, CaseIterable, Identifiable {
        case storyOnly, fateChecks, houseRules
        var id: String { rawValue }

        var title: String {
            switch self {
            case .storyOnly: return "Story only"
            case .fateChecks: return "Fate checks"
            case .houseRules: return "House rules"
            }
        }

        /// What it means, in a line, for the wizard.
        var about: String {
            switch self {
            case .storyOnly: return "The DM decides what happens from the story. Nothing to roll or track."
            case .fateChecks: return "When an outcome is in doubt, the app draws it before the DM writes, so it can't be softened."
            case .houseRules: return "Your own rules, in your own words. The DM follows them."
            }
        }

        /// The line the DM reads.
        func forDM(fate: String, houseRules: String) -> String {
            switch self {
            case .storyOnly:
                return "Rules: Story only. Decide every outcome from the story. No fate checks."
            case .fateChecks:
                return "Rules: Fate checks. " + fate
            case .houseRules:
                guard !houseRules.isEmpty else { return System.storyOnly.forDM(fate: fate, houseRules: "") }
                return "Rules: House rules. Play by the table's house rules, in their words: \(houseRules) No fate checks."
            }
        }
    }

    /// One slider: a name and at most five named stops.
    struct Dial: Hashable, Identifiable {
        var id: String
        var page: Page
        var title: String
        var stops: [String]
        var standard: Int               // the stop a new table starts on
        var forDM: [String]             // what each stop tells the DM
    }

    static let maxStops = 5
    /// The most a page's words, or the house rules, may hold. They go to the DM every turn, so they're shorter
    /// than a turn. They are never cut: longer ones aren't taken.
    static let maxNoteLength = 1500
    static let maxHouseRulesLength = 1500

    static let dials: [Dial] = [
        Dial(id: "pace", page: .story, title: "Pace", stops: ["Unhurried", "Steady", "Brisk"], standard: 1,
             forDM: ["Take time over scenes and conversations.", "Keep a steady pace.", "Keep scenes short and move things along."]),
        Dial(id: "tone", page: .story, title: "Tone", stops: ["Light", "Warm", "Balanced", "Serious", "Grim"], standard: 2,
             forDM: ["Keep it light and playful.", "Keep it warm, with room for humour.", "Balance light and dark.",
                     "Play it seriously.", "Play it grim; hope is hard won."]),
        Dial(id: "freedom", page: .story, title: "Who steers", stops: ["Follow the story", "Shared", "Follow the players"], standard: 1,
             forDM: ["Hold to the planned story and steer back to it.", "Follow the plan but bend it to what the players do.",
                     "Let the players set the direction and build the story around them."]),
        // How much the DM asks to fill in the world's looks, peoples and how things work (Core/LookUpkeep.swift).
        Dial(id: "worldbuilding", page: .story, title: "World building", stops: ["When it matters", "Now and then", "Thorough"], standard: 0,
             forDM: ["Fill in looks, peoples, places and how things work as they come up, and ask the table only when the story needs an answer.",
                     "Fill in looks, peoples, places and how things work as they come up, and now and then ask the table one short question in [brackets] about something new (a people's look and what varies, how a creature behaves, a house's colours), at most one a scene.",
                     "This table is building its world: after most scenes ask one short question in [brackets] that fills a gap (a character's dossier, a people's rules, life cycle and variety, a house, a place's inside), until the visual guide and the world have none. One question at a time, never in the middle of a tense moment."]),
        // Whether the DM may decide what isn't settled and keep it hidden until the story reveals it.
        Dial(id: "surprises", page: .story, title: "Open questions", stops: ["Ask us", "Some surprises", "Surprise us"], standard: 1,
             forDM: ["Ask the table how open questions about the world are settled (how a creature behaves, what a curse does), and keep none of them secret.",
                     "Ask about what the table cares about; settle small open questions yourself and keep them secret (`decided_by: dm`, `secret`) until the story reveals them.",
                     "Settle open questions about creatures, magic and the world yourself unless the host already has, and keep them secret until the story reveals them, so the table is surprised (whether these zombies can run, which ones, whether they learn to)."]),
        Dial(id: "difficulty", page: .challenge, title: "Difficulty", stops: ["Gentle", "Fair", "Hard", "Brutal"], standard: 1,
             forDM: ["Things mostly go the players' way.", "Success takes sensible choices.",
                     "Mistakes cost; success takes planning.", "The world is unforgiving."]),
        // Driven by the Rules page: off unless the table chose Fate checks, then Big moments or Often.
        Dial(id: "fate", page: .rules, title: "Fate checks", stops: ["Off", "Big moments", "Often"], standard: 1,
             forDM: ["No fate checks.",
                     "The app draws a fate check only when a lot is at stake: end a turn with the line [[at stake: high]] when the players' next move risks a life, the goal or something that can't be undone.",
                     "The app draws a fate check whenever the outcome is in doubt: end a turn with the line [[at stake]] when the outcome of the players' next move is in doubt, or [[at stake: high]] when a lot hangs on it."]),
        Dial(id: "consequences", page: .challenge, title: "Consequences", stops: ["Soft", "Lasting", "Permanent"], standard: 1,
             forDM: ["Setbacks pass by the next scene.", "Setbacks leave marks that last.",
                     "Losses are permanent, including a character's death if the story calls for it."]),
        Dial(id: "secrets", page: .table, title: "Secrets between players", stops: ["None", "Some", "Plenty"], standard: 1,
             forDM: ["Keep everything in the open; no private beats.", "Use a private beat when it matters.",
                     "Give players private beats and hidden aims freely."]),
        Dial(id: "length", page: .narration, title: "Length", stops: ["Brief", "Fits the scene", "Rich"], standard: 1,
             // Every stop still follows the moment; the outer two lean shorter or longer. The middle one's lengths are
             // in dm-core.md, which a table without rules plays by too.
             forDM: ["Let the moment set the length, but lean short: often a sentence or two, an ordinary turn about 50 to 80 words, a big moment up to about 150.",
                     "Let the moment set the length, short or long, as your rules on turn length say.",
                     "Let the moment set the length, but lean long: a quick exchange about 60 to 100 words, an ordinary turn about 150 to 250, a big moment up to about 500."]),
        Dial(id: "detail", page: .narration, title: "Description", stops: ["Spare", "Vivid", "Lush"], standard: 1,
             forDM: ["Describe only what matters.", "Paint each scene with a few vivid details.",
                     "Linger on sights, sounds and smells."]),
    ]

    var stops: [String: Int] = [:]      // dial id -> stop; missing means the dial's standard
    var notes: [String: String] = [:]   // page -> the table's own words for it
    /// Open world: every player (and the host) sees what the players could learn about every world entry, not
    /// only what their own character knows. Secrets stay with the DM either way. Not a dial: it changes what the
    /// app shows, not how the DM tells the story, so the DM's rules note doesn't mention it.
    var openWorld: Bool? = nil
    /// Set when Open world was switched on before the table chose any rules: the record holds only that, so the
    /// story still has no rules (the DM gets no rules note and asks in session zero). Cleared by a real save.
    var openWorldOnly: Bool? = nil
    /// The Rules page's choice (a System raw value). Nil in a record saved before the page existed: its fate dial
    /// then says whether it had fate checks.
    var system: String? = nil
    var houseRules: String? = nil
    var updated = Date()

    /// The pages with a box for the table's own words (the Rules page has the house rules box instead).
    static var notePages: [Page] { Page.allCases.filter { $0 != .rules } }

    /// What decides outcomes. A choice from a newer build that this one doesn't know plays as Story only.
    var choice: System {
        if let system { return System(rawValue: system) ?? .storyOnly }
        return (stops["fate"] ?? 0) > 0 ? .fateChecks : .storyOnly
    }

    var houseRulesText: String { houseRules ?? "" }

    /// Picks what decides outcomes. Fate checks start on Big moments unless they were set to Often before.
    mutating func choose(_ system: System, now: Date = Date()) {
        self.system = system.rawValue
        if system == .fateChecks, (stops["fate"] ?? 0) == 0 { stops["fate"] = 1 }
        updated = now
    }

    /// Sets the house rules. False, and nothing changes, when they're longer than `maxHouseRulesLength`: they are
    /// never cut short without the table knowing.
    @discardableResult
    mutating func setHouseRules(_ text: String, now: Date = Date()) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count <= Self.maxHouseRulesLength else { return false }
        houseRules = t.isEmpty ? nil : t
        updated = now
        return true
    }

    var isOpenWorld: Bool { openWorld == true }

    /// The table chose these rules (the wizard or the DM saved them), rather than only switching Open world on.
    var isChosen: Bool { openWorldOnly != true }

    /// The rules the table chose, if any: nil for no record or one that holds only Open world.
    static func chosen(_ r: TableRules?) -> TableRules? { r?.isChosen == true ? r : nil }

    /// The record to keep after switching Open world: the chosen rules with it, or, with none chosen, a record
    /// holding only Open world (nil when it's off, so nothing is left behind).
    static func settingOpenWorld(_ on: Bool, in r: TableRules?) -> TableRules? {
        if var chosen = chosen(r) {
            chosen.openWorld = on ? true : nil
            return chosen
        }
        guard on else { return nil }
        var only = TableRules()
        only.openWorld = true
        only.openWorldOnly = true
        return only
    }

    /// A record the table chose, ready to keep: no longer marked as Open world only.
    var asChosen: TableRules {
        var r = self
        r.openWorldOnly = nil
        return r
    }

    static func dial(_ id: String) -> Dial? { dials.first { $0.id == id } }

    func stop(_ id: String) -> Int {
        guard let d = Self.dial(id) else { return 0 }
        let stop = min(max(stops[id] ?? d.standard, 0), d.stops.count - 1)
        if id == "fate" { return choice == .fateChecks ? max(stop, 1) : 0 }    // the Rules page decides
        return stop
    }

    /// Moves a slider. False for a dial this build doesn't know or a stop it doesn't have.
    @discardableResult
    mutating func set(_ id: String, to stop: Int, now: Date = Date()) -> Bool {
        guard let d = Self.dial(id), d.stops.indices.contains(stop) else { return false }
        stops[id] = stop
        // Fate checks have one control: turning them on or off here is the Rules page's choice too.
        if id == "fate" {
            if stop > 0 { system = System.fateChecks.rawValue } else if choice == .fateChecks { system = System.storyOnly.rawValue }
        }
        updated = now
        return true
    }

    func note(_ page: Page) -> String { notes[page.rawValue] ?? "" }

    /// Sets a page's words. False, changing nothing, when they're too long.
    @discardableResult
    mutating func setNote(_ text: String, for page: Page, now: Date = Date()) -> Bool {
        guard page != .rules else { return false }    // its words are the house rules
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count <= Self.maxNoteLength else { return false }
        notes[page.rawValue] = t.isEmpty ? nil : t
        updated = now
        return true
    }

    /// The rules as the DM reads them, sent with every turn.
    var forDM: String {
        var lines = ["[[table rules]]"]
        let fate = Self.dial("fate").map { d in "\(d.title): \(d.stops[stop(d.id)]). \(d.forDM[stop(d.id)])" } ?? ""
        lines.append(choice.forDM(fate: fate, houseRules: houseRulesText))
        for page in Self.notePages {
            var parts = Self.dials.filter { $0.page == page }.map { d in "\(d.title): \(d.stops[stop(d.id)]). \(d.forDM[stop(d.id)])" }
            if !note(page).isEmpty { parts.append("In the table's words: \(note(page))") }
            if !parts.isEmpty { lines.append("\(page.title). " + parts.joined(separator: " ")) }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: The Rules page in the DM's save_table_rules tool (the rest of the tool is in TableRulesDM.swift)

extension TableRules {
    static let systemKey = "rules"
    static let houseRulesKey = "house_rules"

    /// The tool's fields for the Rules page: the choice by its title, and the house rules in the table's words.
    static var systemToolProperties: [String: JSON] {
        [
            systemKey: ["type": "string", "enum": .array(System.allCases.map { .string($0.title) }),
                        "description": "What decides outcomes (Rules page): the story alone, fate checks the app draws (set how often with fate), or the table's house rules."],
            houseRulesKey: ["type": "string",
                            "description": .string("The table's house rules in their own words, at most \(maxHouseRulesLength) characters. Also choose House rules under rules. An empty string clears them.")],
        ]
    }

    /// Applies one of the Rules page's fields from the tool: what was saved, or what was wrong. Nil for any other field.
    mutating func applySystemInput(_ key: String, _ value: JSON, now: Date = Date()) -> (done: String?, wrong: String?)? {
        switch key {
        case Self.systemKey:
            let said = value.stringValue?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
            guard let s = System.allCases.first(where: { $0.title.lowercased() == said }) else {
                return (nil, "rules is one of " + System.allCases.map(\.title).joined(separator: ", "))
            }
            choose(s, now: now)
            return ("Rules \(s.title)", nil)
        case Self.houseRulesKey:
            let text = value.stringValue ?? ""
            guard setHouseRules(text, now: now) else {
                return (nil, "house_rules are at most \(Self.maxHouseRulesLength) characters (these were \(text.trimmingCharacters(in: .whitespacesAndNewlines).count)); shorten them with the players")
            }
            return (houseRulesText.isEmpty ? "house rules cleared" : "house rules", nil)
        default:
            return nil
        }
    }
}

// MARK: What the Table rules page shows (the same on every phone; the host changes a page in the wizard)

extension TableRules {
    /// One value on the Table rules page: a rule's name and its current stop or choice.
    struct Shown: Hashable {
        var title: String
        var value: String
    }

    /// A wizard page's values as the Table rules page lists them: the Rules page's choice (with how often fate is
    /// drawn), or the page's sliders.
    func shown(_ page: Page) -> [Shown] {
        if page == .rules {
            var rows = [Shown(title: "Rules", value: choice.title)]
            if choice == .fateChecks, let d = Self.dial("fate") { rows.append(Shown(title: "How often", value: d.stops[stop(d.id)])) }
            return rows
        }
        return Self.dials.filter { $0.page == page }.map { Shown(title: $0.title, value: $0.stops[stop($0.id)]) }
    }

    /// The table's own words on a page: the house rules on the Rules page (only while they're the choice), the
    /// page's box anywhere else. Empty when there are none.
    func words(_ page: Page) -> String {
        page == .rules ? (choice == .houseRules ? houseRulesText : "") : note(page)
    }
}
