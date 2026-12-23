import Foundation

// MARK: The table rules and the DM: the note sent with every turn, and the tool that records them

extension TableRules {
    /// How the rules note starts, so the app can keep it out of the story text.
    static let noteTag = "[[table rules]]"

    /// The hidden note that goes with every turn to the DM, so it always plays by the current rules: the turn's
    /// standing block (GameSession.standingBlock), never kept in the chapter. Older builds kept it in every
    /// message; ContextBuilder.history leaves those copies out. Nothing when the story has no rules yet (the DM
    /// then asks about them in session zero).
    static func turnNote(_ rules: TableRules?) -> [DMPart] {
        guard let rules = chosen(rules) else { return [] }
        return [.text(rules.forDM)]
    }

    /// Whether a text block of a message is the rules note.
    static func isNote(_ text: String) -> Bool { text.hasPrefix(noteTag) }

    static let toolName = "save_table_rules"

    /// The DM's tool, built from the dials so the two never drift apart: one field per dial, its named stops as
    /// the only choices, and one free-text field per page.
    static var tool: JSON {
        var properties: [String: JSON] = [:]
        for d in dials {
            properties[d.id] = ["type": "string", "enum": .array(d.stops.map { .string($0) }),
                                "description": .string("\(d.title) (\(d.page.title) page).")]
        }
        properties.merge(systemToolProperties) { dial, _ in dial }
        var notes: [String: JSON] = [:]
        for p in notePages { notes[p.rawValue] = ["type": "string"] }
        properties["notes"] = [
            "type": "object",
            "description": .string("Anything else the players said about a page, in their own words, one short paragraph each (at most \(maxNoteLength) characters). Content: hard lines and wishes about what the story shows. An empty string clears that page's words."),
            "properties": .object(notes),
            "additionalProperties": false,
        ]
        return [
            "name": .string(toolName),
            "description": "Record the table rules: what decides outcomes (story only, fate checks or house rules), how the story is told (pace, tone, who steers, difficulty, fate checks, consequences, secrets between players, turn length, description), plus anything the players said about them in their own words. Call it at the end of session zero with what was agreed, and later only when the host (or the player, in a one-player story) asks for a change. Send only the rules that were discussed; the rest keep their current setting. The players can also change these in the app, and you get the current rules with every message.",
            "input_schema": [
                "type": "object",
                "properties": .object(properties),
                "additionalProperties": false,
            ],
        ]
    }
}

extension DMToolRules {
    struct TableRulesUpdate {
        var rules: TableRules?         // nil: nothing usable was sent, so nothing is saved
        var summary: String            // what the DM is told
    }

    /// The DM's save_table_rules call applied to the story's rules (or to a new set, when there are none yet).
    /// A stop is matched by name, ignoring case; a dial or stop this build doesn't have is reported back.
    static func applyTableRules(_ input: JSON, to current: TableRules?, now: Date = Date()) -> TableRulesUpdate {
        var rules = current ?? TableRules()
        var done: [String] = [], wrong: [String] = []
        for (key, value) in (input.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) where key != "notes" {
            if let r = rules.applySystemInput(key, value, now: now) { done += [r.done].compactMap { $0 }; wrong += [r.wrong].compactMap { $0 }; continue }
            guard let d = TableRules.dial(key) else { wrong.append("there is no rule called \(key)"); continue }
            let said = value.stringValue?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
            guard let i = d.stops.firstIndex(where: { $0.lowercased() == said }) else {
                wrong.append("\(key) is one of " + d.stops.joined(separator: ", "))
                continue
            }
            rules.set(d.id, to: i, now: now)
            done.append("\(d.title) \(d.stops[i])")
        }
        for (key, value) in (input["notes"]?.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let page = TableRules.Page(rawValue: key), page != .rules, let text = value.stringValue else {
                wrong.append("notes are for the pages " + TableRules.notePages.map(\.rawValue).joined(separator: ", "))
                continue
            }
            guard rules.setNote(text, for: page, now: now) else {
                wrong.append("the words for \(key) are at most \(TableRules.maxNoteLength) characters; shorten them with the players")
                continue
            }
            done.append(rules.note(page).isEmpty ? "\(page.title) words cleared" : "\(page.title) words")
        }
        let problems = wrong.isEmpty ? "" : " Not saved: " + wrong.joined(separator: "; ") + "."
        guard !done.isEmpty else { return TableRulesUpdate(rules: nil, summary: "Nothing was saved." + problems) }
        return TableRulesUpdate(rules: rules, summary: "Saved: " + done.joined(separator: ", ") + "." + problems)
    }
}
