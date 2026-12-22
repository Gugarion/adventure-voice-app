import Foundation

/// Tools the DM can call. The app runs them locally; the player never sees the calls.
enum DMTools {
    /// The list both bible saves take (NotesSections.save reads it).
    private static func sections(vault: String) -> JSON {
        [
            "type": "array",
            "description": "The sections that changed. Empty when nothing in the bible changed.",
            "items": [
                "type": "object",
                "properties": [
                    "name": .object(["type": "string", "description": .string("The section's heading in the bible, without # or number, like Current state or \(vault).")]),
                    "text": .object(["type": "string", "description": .string("The whole section in markdown, without its own heading. Keep every fact that still holds. Use ### for headings inside it and - for lists. Secrets go only in the \(vault).")]),
                    "new": ["type": "boolean", "description": "True only to add a section the bible doesn't have yet."],
                    "shorter": ["type": "boolean", "description": "True only when you mean to drop most of what the section held."],
                ],
                "required": ["name", "text"],
                "additionalProperties": false,
            ],
        ]
    }

    static let definitions: JSON = [
        [
            "name": "save_bible",
            "description": "Save the story bible one section at a time. Send only the sections that changed, each one whole: its text replaces that section, and every section you don't send stays exactly as saved. A new story has no sections yet, so its first save holds all of them, including the DM Vault. Call every 10 to 15 turns, after major events, and at chapter breaks.",
            "eager_input_streaming": true,
            "input_schema": [
                "type": "object",
                "properties": [
                    "sections": sections(vault: "DM Vault"),
                    "chapter_complete": ["type": "boolean", "description": "True only at a chapter break."],
                    "title": ["type": "string", "description": "The story's title, once it has one (set it at the end of session zero)."],
                    "universe_summary": ["type": "string", "description": "Only for stories in a universe: 3 to 6 sentences on what has happened in this story so far, who the player character is, and what other stories in the universe should know. Never include DM Vault secrets."],
                ],
                "required": ["sections", "chapter_complete"],
                "additionalProperties": false,
            ],
        ],
        LookTools.saveLooksTool,
        LookTools.changeLookTool,
        LookTools.setClockTool,
        [
            "name": "save_universe_bible",
            "description": "Save the universe bible one section at a time, the same way as save_bible: only the sections that changed, each one whole. Its secrets go only in the Universe Vault. Only for stories that belong to a universe. Call it when the universe is first built in session zero, with every section, and whenever this story changes the shared world.",
            "eager_input_streaming": true,
            "input_schema": [
                "type": "object",
                "properties": [
                    "sections": sections(vault: "Universe Vault"),
                ],
                "required": ["sections"],
                "additionalProperties": false,
            ],
        ],
        WorldTool.tool,
        [
            "name": "save_pronunciations",
            "description": "Add or update entries in the story's pronunciation guide, which tells the app's voices how to say words they would misread: invented names, unusual spellings, and words with two pronunciations. The text on screen doesn't change. Entries with the same term are replaced.",
            "input_schema": [
                "type": "object",
                "properties": [
                    "entries": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "term": ["type": "string", "description": "Exactly as written in the story, case included. For a word with two pronunciations use a short phrase only the one meaning fits, like 'the Record' or 'lead pipe'."],
                                "sounds_like": ["type": "string", "description": "A simple English respelling, syllables split by hyphens, the stressed syllable in capitals: REK-ord, vell-MOOR, KAH-tah."],
                                "ipa": ["type": "string", "description": "Optional IPA, like ˈkɒmbaɪn."],
                                "scope": ["type": "string", "enum": ["story", "universe", "everywhere"],
                                          "description": "Where it applies. Default: the universe for stories in one, else this story. Use everywhere for ordinary English words, like the noun combine."],
                            ],
                            "required": ["term", "sounds_like"],
                            "additionalProperties": false,
                        ],
                    ],
                ],
                "required": ["entries"],
                "additionalProperties": false,
            ],
        ],
        [
            "name": "save_framework_note",
            "description": "Record a framework change the player asked for with 'framework note:'. Write it as one clear rule.",
            "input_schema": [
                "type": "object",
                "properties": ["note": ["type": "string"]],
                "required": ["note"],
                "additionalProperties": false,
            ],
        ],
        TableRules.tool,
        TableTheme.tool,
    ]

    /// Extra tools for stories with more than one player.
    static let party: JSON = [
        [
            "name": "update_party",
            "description": "Multiplayer only. Change how the table is running: the mode, the spotlight, a planning round, what each character is busy with in story time, a reaction beat, decisions held for absent players, personality profiles and who plays which character. Send only the fields that change.",
            "input_schema": [
                "type": "object",
                "properties": [
                    "mode": ["type": "string", "enum": ["narrative", "spotlight", "encounter", "plan", "montage"],
                             "description": "plan: a planning round. Every present player says what they'll do over the next stretch of story time, then the app sends all the plans to you at once."],
                    "table_style": ["type": "string", "enum": ["party", "storybook"],
                                    "description": "The table style the players chose in the setup. Set it once there; later changes are the table's own vote."],
                    "plan_span": ["type": "string", "description": "Plan or montage mode: the stretch of story time the round covers, like 'the next ten minutes', 'until the bell at midnight' or 'the three-day ride to Kell'."],
                    "activities": [
                        "type": "array",
                        "description": "What a character is busy with in story time and until when, like 'picking the cabinet lock, about 10 minutes, done around 9:40'. Send an empty activity when they're free again.",
                        "items": ["type": "object", "properties": ["player": ["type": "string"], "activity": ["type": "string"]],
                                  "required": ["player", "activity"], "additionalProperties": false],
                    ],
                    "spotlight": ["type": "string", "description": "Spotlight mode: the player whose moment it is."],
                    "reaction_beat": [
                        "type": "object",
                        "description": "One player's plan affects others: ask the named players to go along, object, or do something else.",
                        "properties": [
                            "proposal": ["type": "string", "description": "The plan in a few words, like 'Sell the map to the harbormaster'."],
                            "players": ["type": "array", "items": ["type": "string"], "description": "Names of the players who should react."],
                        ],
                        "required": ["proposal", "players"],
                        "additionalProperties": false,
                    ],
                    "held_decisions": [
                        "type": "array",
                        "description": "Big personal choices for an absent player's character that wait until they're back.",
                        "items": ["type": "object", "properties": ["player": ["type": "string"], "decision": ["type": "string"]],
                                  "required": ["player", "decision"], "additionalProperties": false],
                    ],
                    "resolved_decisions": [
                        "type": "array",
                        "description": "Held decisions the player has now made.",
                        "items": ["type": "object", "properties": ["player": ["type": "string"], "decision": ["type": "string"]],
                                  "required": ["player", "decision"], "additionalProperties": false],
                    ],
                    "profiles": [
                        "type": "array",
                        "description": "A player's personality profile: how they like to play and how their character tends to act, used for autopilot. 20 to 60 words.",
                        "items": ["type": "object", "properties": ["player": ["type": "string"], "profile": ["type": "string"]],
                                  "required": ["player", "profile"], "additionalProperties": false],
                    ],
                    "characters": [
                        "type": "array",
                        "description": "Who plays which character, once a player's character is settled.",
                        "items": ["type": "object", "properties": ["player": ["type": "string"], "character": ["type": "string"],
                                                                   "key": ["type": "string", "description": "The character's visual guide key."]],
                                  "required": ["player", "character"], "additionalProperties": false],
                    ],
                ],
                "additionalProperties": false,
            ],
        ],
        [
            "name": "private_beat",
            "description": "Multiplayer only. Show something to one player alone: what only their character sees, hears or knows, or the result of their secret action. The app asks the table to pass them the phone. Never put it in the narration as well.",
            "input_schema": [
                "type": "object",
                "properties": [
                    "player": ["type": "string"],
                    "text": ["type": "string", "description": "What they alone learn, 20 to 120 words, plain text."],
                    "options": ["type": "array", "items": ["type": "string"], "description": "Up to three short private choices, if they have one to make."],
                ],
                "required": ["player", "text"],
                "additionalProperties": false,
            ],
        ],
    ]

    /// The tools for a turn. The definitions above are still written in Anthropic's tool shape, so the Claude
    /// adapter reads them into neutral specs.
    static func tools(multiplayer: Bool) -> [DMToolSpec] {
        let list = (definitions.arrayValue ?? []) + (multiplayer ? party.arrayValue ?? [] : [])
        return list.compactMap(ClaudeWire.spec)
    }
}
