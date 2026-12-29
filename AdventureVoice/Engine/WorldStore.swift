import Foundation

/// A story's world record (Core/WorldRecord.swift), kept as world.json in the story's own folder like its other
/// files, so it goes when the story is deleted, travels in its backup and syncs with it. It replaced lore.json:
/// an older story is moved over the first time it's opened (migrateLore), and lore.json goes only once world.json
/// is written and reads back with everything in it.
extension StoryStore {
    func worldURL(for s: StoryMeta) -> URL { dir(s).appendingPathComponent("world.json") }
    func loreURL(for s: StoryMeta) -> URL { dir(s).appendingPathComponent("lore.json") }
    func worldSpoilersURL(for s: StoryMeta) -> URL { dir(s).appendingPathComponent("world-spoilers.json") }

    /// The story's world, moving an older story's lore glossary over first. Empty for a story that has neither.
    func world(for s: StoryMeta) -> World {
        migrateLore(for: s)
        return load(World.self, worldURL(for: s)) ?? World()
    }

    /// The world of a story that isn't being opened, as it's kept: nothing is moved over or written. Nil while an older
    /// build's lore still waits to be moved, since which names it hides isn't known yet.
    func keptWorld(for s: StoryMeta) -> World? {
        guard !FileManager.default.fileExists(atPath: loreURL(for: s).path) else { return nil }
        return load(World.self, worldURL(for: s)) ?? World()
    }

    func saveWorld(_ w: World, for s: StoryMeta) {
        store(w, worldURL(for: s))
    }

    /// Turns lore.json (and the visual guide's entries) into world entries with WorldRules.migrate. When the story
    /// already has a world (a backup or a synced copy from an older build brought lore.json back), only names the
    /// world doesn't have yet are added. lore.json is deleted only after world.json reads back equal to what was
    /// written; if anything goes wrong it stays, and the move is tried again next time. Returns true when it moved.
    @discardableResult
    func migrateLore(for s: StoryMeta) -> Bool {
        let url = loreURL(for: s)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        // Older looks can't be read yet, and the world's people are told from them.
        guard !looksState(of: s).isBlocked else { return false }
        // A lore file that can't be read at all has been set aside (name.bad-<time>) by loadList: nothing to move.
        guard let lore = loadList(LoreEntry.self, url) else { return false }
        let fresh = WorldRules.migrate(lore: lore, guide: visualGuide(for: s).entries)
        var world: World
        if FileManager.default.fileExists(atPath: worldURL(for: s).path) {
            guard let existing = load(World.self, worldURL(for: s)) else { return false }    // set aside: try again later
            world = existing
            for e in fresh.entries where world.entry(e.id) == nil && world.find(e.name) == nil { world.entries.append(e) }
        } else {
            world = fresh
        }
        saveWorld(world, for: s)
        guard let back = load(World.self, worldURL(for: s)), back == world else {
            report("The story's lore couldn't be moved to its new world record yet. It's kept and tried again next time.")
            return false
        }
        do { try FileManager.default.removeItem(at: url) } catch { return false }
        return true
    }

    /// Entries the host unlocked for themself with Spoilers. Kept on the host's phone only, never sent to a table.
    func worldSpoilers(for s: StoryMeta) -> Set<String> {
        Set(load([String].self, worldSpoilersURL(for: s)) ?? [])
    }

    func saveWorldSpoilers(_ ids: Set<String>, for s: StoryMeta) {
        store(ids.sorted(), worldSpoilersURL(for: s))
    }
}

/// One entry of the lore glossary that stories kept before the world record: read only to move an older story,
/// an older restore point or an older backup over to the world (WorldRules.migrate).
struct LoreEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var term: String
    var aliases: [String]? = nil          // other ways the story refers to it ("the Reach")
    var description: String
    var key: String? = nil                // its visual guide entry, when it has one
    var picture: String? = nil            // a picture painted for it (file in the story's art folder)
    var updated = Date()
}

extension LoreEntry {
    enum CodingKeys: String, CodingKey { case id, term, aliases, description, key, picture, updated }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        term = try c.decode(String.self, forKey: .term)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        key = try c.decodeIfPresent(String.self, forKey: .key)
        picture = try c.decodeIfPresent(String.self, forKey: .picture)
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? Date()
    }
}
