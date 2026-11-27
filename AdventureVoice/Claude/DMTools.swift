import Foundation

/// Tools the DM can call. The app runs them locally; the player never sees the calls.
enum DMTools {
    static let definitions: JSON = [
        [
            "name": "save_bible",
            "description": "Save the complete, updated story bible. Send every section, including the DM Vault, never a partial bible. Call every 10 to 15 turns, after major events, and at chapter breaks.",
            "eager_input_streaming": true,
            "input_schema": [
                "type": "object",
                "properties": [
                    "bible_markdown": ["type": "string", "description": "The full bible as markdown, all 8 sections."],
                    "chapter_complete": ["type": "boolean", "description": "True only at a chapter break."],
                    "reason": ["type": "string", "description": "A few words on why you are saving."],
                ],
                "required": ["bible_markdown", "chapter_complete"],
                "additionalProperties": false,
            ],
        ],
        [
            "name": "save_visual_guide",
            "description": "Save the complete visual guide used to keep illustrations consistent. It is visible to the player, so include only what the player has already seen: never anything from the DM Vault. Send the whole guide each time (it replaces the old one). Update it when a new recurring character, place, vehicle or object first appears or visibly changes.",
            "eager_input_streaming": true,
            "input_schema": [
                "type": "object",
                "properties": [
                    "style": ["type": "string", "description": "One fixed art direction for the whole story: medium, palette, lighting, mood. 10 to 25 words."],
                    "entries": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "key": ["type": "string", "description": "Short lowercase id like mira or north-gate. Never change a key once used."],
                                "kind": ["type": "string", "enum": ["character", "place", "vehicle", "object"]],
                                "name": ["type": "string"],
                                "look": ["type": "string", "description": "Fixed visual description, 15 to 40 words: build, age, hair, clothing, colors, distinctive marks. Reuse the same wording every time."],
                            ],
                            "required": ["key", "kind", "name", "look"],
                            "additionalProperties": false,
                        ],
                    ],
                ],
                "required": ["style", "entries"],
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
    ]
}
