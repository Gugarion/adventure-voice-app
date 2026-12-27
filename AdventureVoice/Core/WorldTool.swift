import Foundation

/// The DM's update_world tool: one entry of its `entries` is one WorldRules.Patch, field for field, so what the
/// DM can do to the world is exactly what WorldRules.apply allows. Looks and design forms stay with
/// save_looks and change_look, which keep the looks and pictures, so they aren't offered here; links to a design
/// (wears, flies, built in style) are, once save_looks has saved it.
enum WorldTool {
    static let name = "update_world"

    static var tool: JSON {
        let kinds = WorldEntry.Kind.allCases.filter { $0 != .design }.map { JSON.string($0.rawValue) }
        let relations = WorldLink.Relation.allCases.map { JSON.string($0.rawValue) }
        let statuses = WorldEntry.Status.allCases.filter { $0 != .retired }.map { JSON.string($0.rawValue) }
        let link: JSON = [
            "type": "object",
            "properties": [
                "rel": ["type": "string", "enum": .array(relations), "description": "wears, flies and built in style point at a design saved with save_looks (a house flies its sigil, a guard wears the livery, a castle is built in the house style). Who is linked to the owner by serves, member of, part of, seat of or rules shows its designs too."],
                "to": ["type": "string", "description": "The id of the entry it links to."],
                "knownBy": ["type": "array", "items": ["type": "string"], "description": "Only when the link itself is a secret (a hidden parent, a spy's real master): the visual guide keys of the characters who know of it. Nobody else sees the link. When it comes out, add the same link again with an empty list."],
            ],
            "required": ["rel", "to"],
            "additionalProperties": false,
        ]
        let entry: JSON = [
            "type": "object",
            "properties": [
                "id": ["type": "string", "description": "Short lowercase slug, unique in the story (house-vane). Use the visual guide key when the entry has one. Never change an id once used."],
                "kind": ["type": "string", "enum": .array(kinds), "description": "Needed for a new entry. On a saved one it only corrects people (a kind of persons) to creature (a kind of animals or monsters), or back."],
                "name": ["type": "string", "description": "Needed for a new entry: the name exactly as the story writes it."],
                "aliases": ["type": "array", "items": ["type": "string"], "description": "Other names the story uses for it. Added to the saved ones."],
                "known": ["type": "string", "description": "What the players have learned about it, 1 to 3 plain sentences, in-world."],
                "secret": ["type": "string", "description": "What only you know about it. Never shown to anyone at the table."],
                "common": ["type": "boolean", "description": "True when everyone in the world would know it."],
                "revealed": ["type": "boolean", "description": "True once the story has shown it to the whole table. Everyone then reads known; characters in knownBy with a version of their own read that instead. Leave it out when only the characters in knownBy know it."],
                "knownBy": [
                    "type": "array",
                    "description": "Characters who know it, by their visual guide key, each with their own version when it differs from known (it may be wrong or incomplete). Merged with the saved list per character.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "character": ["type": "string"],
                            "version": ["type": "string", "description": "Only when this character believes something other than known."],
                            "names": ["type": "array", "items": ["type": "string"], "description": "Names of it that only this character knows (the true name behind a mask). Never put such a name in aliases, which everyone who knows the entry can read."],
                            "status": ["type": "string", "enum": .array(statuses), "description": "Only for a character with a version of their own, when they take its status to be something other than seenStatus (the one who saw the death: dead)."],
                        ],
                        "required": ["character"],
                        "additionalProperties": false,
                    ],
                ],
                "addLinks": ["type": "array", "items": link],
                "removeLinks": ["type": "array", "items": link],
                "status": ["type": "string", "enum": .array(statuses)],
                "seenStatus": ["type": "string", "enum": .array(statuses), "description": "Only when the true status is a secret (a death one character saw): what everyone outside knownBy, and everyone there with a version of their own and no status, still believes. Set it to the true status when the truth comes out."],
                "retire": ["type": "string", "description": "Takes the entry out of play, with the reason (it is kept, never deleted)."],
                "confirm": ["type": "boolean", "description": "Confirms a player's claim, which makes it canon."],
            ],
            "required": ["id"],
            "additionalProperties": false,
        ]
        return [
            "name": .string(name),
            "description": "Add or change entries of the story's world: people, places, groups, things and events, with what the players know, what only you know, which characters know it (each with their own version), and how entries are linked. Send only the fields that change; everything else stays as saved. A field can't be emptied: retire the entry with a reason instead. Entries fixed by the host can't be changed. Looks stay in the visual guide.",
            "input_schema": [
                "type": "object",
                "properties": ["entries": ["type": "array", "items": entry]],
                "required": ["entries"],
                "additionalProperties": false,
            ],
        ]
    }
}

extension DMToolRules {
    /// The patches of an update_world call, each read on its own so one bad entry loses only itself, plus a line for
    /// each entry that couldn't be read. Nil when `entries` is missing. Looks and forms are dropped (save_looks
    /// keeps them).
    static func worldPatches(_ input: JSON) -> (patches: [WorldRules.Patch], problems: [String])? {
        guard let raw = input["entries"]?.arrayValue else { return nil }
        var patches: [WorldRules.Patch] = []
        var problems: [String] = []
        for (i, e) in raw.enumerated() {
            guard let data = try? JSONEncoder().encode(e), var p = try? JSONDecoder().decode(WorldRules.Patch.self, from: data) else {
                let id = e["id"]?.stringValue ?? "entry \(i + 1)"
                problems.append("\(id) couldn't be read (check kind, status and link names). Nothing of it was saved.")
                continue
            }
            p.id = p.id.trimmingCharacters(in: .whitespaces).lowercased()
            p.look = nil
            p.form = nil
            patches.append(p)
        }
        return (patches, problems)
    }

    /// Known-by names as the DM wrote them, matched to the id each player character goes by (WorldWire.characterID),
    /// so "Mira" and "mira" both reach Mira's player. `characters` maps folded names and keys to that id.
    static func canonicalKnowers(_ patches: [WorldRules.Patch], characters: [String: String]) -> [WorldRules.Patch] {
        patches.map { p in
            var p = p
            p.knownBy = p.knownBy?.map { k in
                var k = k
                let c = k.character.trimmingCharacters(in: .whitespaces)
                k.character = characters[WorldRules.fold(c)] ?? WorldRules.slug(c)
                return k
            }
            p.addLinks = p.addLinks?.map { l in
                var l = l
                l.knownBy = l.knownBy?.map { characters[WorldRules.fold($0.trimmingCharacters(in: .whitespaces))] ?? WorldRules.slug($0) }
                return l
            }
            return p
        }
    }
}
