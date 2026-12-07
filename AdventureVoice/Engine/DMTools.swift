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
                    "title": ["type": "string", "description": "The story's title, once it has one (set it at the end of session zero)."],
                    "universe_summary": ["type": "string", "description": "Only for stories in a universe: 3 to 6 sentences on what has happened in this story so far, who the player character is, and what other stories in the universe should know. Never include DM Vault secrets."],
                ],
                "required": ["bible_markdown", "chapter_complete"],
                "additionalProperties": false,
            ],
        ],
        [
            "name": "save_visual_guide",
            "description": "Save the complete visual guide used to keep illustrations consistent. It is visible to the player, so include only what the player has already seen: never anything from the DM Vault. Send the whole guide each time (it replaces the old one). Update it when a new recurring character, place, vehicle or object first appears or visibly changes. When a look changes in the story itself (years pass, an injury such as a lost arm, a new uniform, a ship refitted), write the new look and say what changed in `changed`; the app keeps the old look for pictures of earlier chapters. Leave `changed` out when you only add detail or fix wording. Every made-up people, species or creature type gets its own `species` entry (what all its members share), with a key no character uses, and each character of that kind names it in `species`. A species look is locked once saved: only the player can change it. Anything several entries share that must look the same every time (a house sigil or emblem, a uniform or livery, a pattern, a city's or people's building style) gets its own `design` entry describing the design itself, and every character, species, place or vehicle that wears or uses it lists it in `shares`, with where it shows. A design's look is locked against rewording; change it only when the story changes it, with `changed`.",
            "eager_input_streaming": true,
            "input_schema": [
                "type": "object",
                "properties": [
                    "style": ["type": "string", "description": "One fixed art direction for the whole story: medium, palette, lighting, mood. 10 to 25 words. Only how pictures are painted, never things to show (houses, banners, symbols), which would appear in every picture."],
                    "entries": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "key": ["type": "string", "description": "Short lowercase id like mira or north-gate. Never change a key once used."],
                                "kind": ["type": "string", "enum": ["character", "species", "design", "place", "vehicle", "object"], "description": "species: a made-up people, race, species or creature type, for what all its members look like. design: a shared design several entries wear or use (a sigil, emblem, uniform, pattern or building style)."],
                                "form": ["type": "string", "enum": ["emblem", "clothing", "building", "pattern"], "description": "Designs only, what the design is: emblem (a sigil or symbol, painted as a flat picture on clothing, shields, banners or sails), clothing (a uniform or livery that characters and peoples wear), building (a building style that places are built in), pattern (stripes, checks or a set of colours)."],
                                "shares": [
                                    "type": "array",
                                    "description": "The design entries this entry wears or uses. Members of a species inherit the species' designs. Leave out to keep the saved ones; send an empty list to remove them all. Each design shows in its usual place (an emblem on a character's chest, on one banner over a place's entrance, on a ship's main sail), so give `on` only when it shows somewhere else on this entry.",
                                    "items": [
                                        "type": "object",
                                        "properties": [
                                            "key": ["type": "string", "description": "The design entry's key, such as varn-sigil."],
                                            "on": ["type": "string", "description": "Only when it's not the usual place: one place on this entry, in a few words, such as 'shield' or 'banners over the gate'. Never a list of places for different entries."],
                                        ],
                                        "required": ["key"],
                                        "additionalProperties": false,
                                    ],
                                ],
                                "species": ["type": "string", "description": "Characters (and creatures) of a made-up kind: the key of its species entry, such as ashkin-people. Leave out for ordinary humans."],
                                "name": ["type": "string"],
                                "look": ["type": "string", "description": "Fixed visual description, 15 to 40 words: build, age, hair, clothing, footwear (or bare feet, paws, hooves), colors, distinctive marks, all things that show (no personality, history or comparisons). Ornaments by shape and material, never named for a body part they resemble. Places and vehicles without people in them. Reuse the same wording every time. For a species entry: what every member shares and what makes them not human (skin or surface, face, eyes, build, height, anything mechanical, animal or strange). For a member of a species: only what is individual, never contradicting the species. For a design: the design itself, by shape, colour and material, never the thing it's on and never letters or words (a large silver crescent above three wavy black lines on deep blue; whitewashed walls, turquoise-tiled domes, horseshoe arches). For an entry that shares designs: leave them out of its own look."],
                                "changed": ["type": "string", "description": "Only when this look changed in the story from now on: a few words on what changed, such as 'lost his left arm' or 'five years older'."],
                                "voice": ["type": "string", "description": "Characters who speak, except the player character: how they sound in 5 to 15 words, such as 'female, 40s, low and gravelly, Scottish' or 'young man, quick, nervous, high'. Keep it the same once set."],
                                "face": [
                                    "type": "object",
                                    "description": "Player characters only, and only in stories with two or more players: how the app draws this character's small emoji-style reaction faces. Pick the closest of each from the character's look. Keep it the same once set, unless the look changes.",
                                    "properties": [
                                        "skin": ["type": "string", "description": "Skin, fur or scale colour as #RRGGBB."],
                                        "hair": ["type": "string", "enum": JSON.array(FaceParts.hair.map { JSON.string($0) })],
                                        "hair_color": ["type": "string", "description": "#RRGGBB."],
                                        "ears": ["type": "string", "enum": JSON.array(FaceParts.ears.map { JSON.string($0) }), "description": "long: wide gnome or goblin ears. animal: upright fox, cat or wolf ears."],
                                        "beard": ["type": "string", "enum": JSON.array(FaceParts.beard.map { JSON.string($0) })],
                                        "beard_color": ["type": "string", "description": "#RRGGBB, when it differs from the hair."],
                                        "muzzle": ["type": "boolean", "description": "True for an animal face with a pale muzzle and a nose."],
                                        "horns": ["type": "string", "enum": JSON.array(FaceParts.horns.map { JSON.string($0) })],
                                        "item": ["type": "string", "enum": JSON.array(FaceParts.item.map { JSON.string($0) }), "description": "The one thing they're known for wearing on their head or face, if any."],
                                        "item_color": ["type": "string", "description": "#RRGGBB."],
                                        "mark": ["type": "string", "enum": JSON.array(FaceParts.mark.map { JSON.string($0) }), "description": "stripes: face paint or tattoos."],
                                    ],
                                    "required": ["skin", "hair", "hair_color", "ears"],
                                    "additionalProperties": false,
                                ],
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
            "name": "save_universe_bible",
            "description": "Save the complete, updated universe bible (all sections, including the Universe Vault). Only for stories that belong to a universe. Call it when the universe is first built in session zero, and whenever this story changes the shared world.",
            "eager_input_streaming": true,
            "input_schema": [
                "type": "object",
                "properties": [
                    "universe_markdown": ["type": "string", "description": "The full universe bible as markdown."],
                    "reason": ["type": "string"],
                ],
                "required": ["universe_markdown"],
                "additionalProperties": false,
            ],
        ],
        [
            "name": "save_lore",
            "description": "Add or update entries in the lore glossary, which the player can read: names and terms from the world (places, factions, people, creatures, ships, artifacts, customs, slang). Each entry says only what the player has learned so far, never anything from the DM Vault. Entries with the same term are replaced; others are kept.",
            "input_schema": [
                "type": "object",
                "properties": [
                    "entries": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "term": ["type": "string", "description": "The name exactly as the story writes it, like Harrowgate Keep."],
                                "description": ["type": "string", "description": "What the player knows about it, 1 to 3 plain sentences, in-world."],
                                "aliases": ["type": "array", "items": ["type": "string"], "description": "Other names the story uses for it, if any."],
                                "key": ["type": "string", "description": "Its visual guide key, if it has one."],
                            ],
                            "required": ["term", "description"],
                            "additionalProperties": false,
                        ],
                    ],
                ],
                "required": ["entries"],
                "additionalProperties": false,
            ],
        ],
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
                                "term": ["type": "string", "description": "Exactly as written in the story, case included. For a word with two pronunciations use a short phrase only the one meaning fits, like 'the Combine' or 'lead pipe'."],
                                "sounds_like": ["type": "string", "description": "A simple English respelling, syllables split by hyphens, the stressed syllable in capitals: KOM-byne, toh-LAND, SHEE-vahn."],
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
