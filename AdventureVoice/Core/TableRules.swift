import Foundation

/// The rules a table plays by that shape the storytelling. One record, filled in three ways that all write the
/// same thing: the DM's opening interview, a short wizard (a slider per rule plus a box for anything in words),
/// or the same pages opened again later. The DM is given the current rules with every turn, so a change takes
/// effect on the next one. Content limits stay with the content dials (ContentDial), shown on the Content page.
struct TableRules: Codable, Hashable {
    enum Page: String, Codable, CaseIterable, Identifiable {
        case story, challenge, content, table, narration
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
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
    static let maxNoteLength = 600

    static let dials: [Dial] = [
        Dial(id: "pace", page: .story, title: "Pace", stops: ["Unhurried", "Steady", "Brisk"], standard: 1,
             forDM: ["Take time over scenes and conversations.", "Keep a steady pace.", "Keep scenes short and move things along."]),
        Dial(id: "tone", page: .story, title: "Tone", stops: ["Light", "Warm", "Balanced", "Serious", "Grim"], standard: 2,
             forDM: ["Keep it light and playful.", "Keep it warm, with room for humour.", "Balance light and dark.",
                     "Play it seriously.", "Play it grim; hope is hard won."]),
        Dial(id: "freedom", page: .story, title: "Who steers", stops: ["Follow the story", "Shared", "Follow the players"], standard: 1,
             forDM: ["Hold to the planned story and steer back to it.", "Follow the plan but bend it to what the players do.",
                     "Let the players set the direction and build the story around them."]),
        Dial(id: "difficulty", page: .challenge, title: "Difficulty", stops: ["Gentle", "Fair", "Hard", "Brutal"], standard: 1,
             forDM: ["Things mostly go the players' way.", "Success takes sensible choices.",
                     "Mistakes cost; success takes planning.", "The world is unforgiving."]),
        Dial(id: "fate", page: .challenge, title: "Fate checks", stops: ["Off", "Big moments", "Often"], standard: 1,
             forDM: ["No fate checks.",
                     "The app draws a fate check only when a lot is at stake: end a turn with the line [[at stake: high]] when the players' next move risks a life, the goal or something that can't be undone.",
                     "The app draws a fate check whenever the outcome is in doubt: end a turn with the line [[at stake]] when the outcome of the players' next move is in doubt, or [[at stake: high]] when a lot hangs on it."]),
        Dial(id: "consequences", page: .challenge, title: "Consequences", stops: ["Soft", "Lasting", "Permanent"], standard: 1,
             forDM: ["Setbacks pass by the next scene.", "Setbacks leave marks that last.",
                     "Losses are permanent, including a character's death if the story calls for it."]),
        Dial(id: "secrets", page: .table, title: "Secrets between players", stops: ["None", "Some", "Plenty"], standard: 1,
             forDM: ["Keep everything in the open; no private beats.", "Use a private beat when it matters.",
                     "Give players private beats and hidden aims freely."]),
        Dial(id: "length", page: .narration, title: "Length", stops: ["Brief", "Medium", "Rich"], standard: 1,
             // Medium is the app's usual voice length, so a table on the standard stops plays as before.
             forDM: ["Write turns of about 50 to 80 words.", "Write turns of about 80 to 150 words.",
                     "Write turns of up to about 250 words."]),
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
    var updated = Date()

    var isOpenWorld: Bool { openWorld == true }

    static func dial(_ id: String) -> Dial? { dials.first { $0.id == id } }

    func stop(_ id: String) -> Int {
        guard let d = Self.dial(id) else { return 0 }
        return min(max(stops[id] ?? d.standard, 0), d.stops.count - 1)
    }

    /// Moves a slider. False for a dial this build doesn't know or a stop it doesn't have.
    @discardableResult
    mutating func set(_ id: String, to stop: Int, now: Date = Date()) -> Bool {
        guard let d = Self.dial(id), d.stops.indices.contains(stop) else { return false }
        stops[id] = stop
        updated = now
        return true
    }

    func note(_ page: Page) -> String { notes[page.rawValue] ?? "" }

    mutating func setNote(_ text: String, for page: Page, now: Date = Date()) {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNoteLength))
        notes[page.rawValue] = t.isEmpty ? nil : t
        updated = now
    }

    /// The rules as the DM reads them, sent with every turn.
    var forDM: String {
        var lines = ["[[table rules]]"]
        for page in Page.allCases {
            var parts = Self.dials.filter { $0.page == page }.map { d in "\(d.title): \(d.stops[stop(d.id)]). \(d.forDM[stop(d.id)])" }
            if !note(page).isEmpty { parts.append("In the table's words: \(note(page))") }
            if !parts.isEmpty { lines.append("\(page.title). " + parts.joined(separator: " ")) }
        }
        return lines.joined(separator: "\n")
    }
}
