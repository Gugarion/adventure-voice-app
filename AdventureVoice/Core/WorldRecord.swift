import Foundation

/// The story's world as linked entries: every person, place, group, thing and shared design, with what the
/// players know, what only the DM knows, which characters know what, and named links between entries
/// (a house sworn to a ruler, a guard serving a house, a house flying an emblem). It takes the place of the
/// lore glossary, the visual guide's designs and the prose bible's cast and world sections, which the DM
/// rewrote in full on every save and which quietly lost facts that way. The DM changes it with small patches
/// (WorldRules.apply), and the context builder sends the DM only the part a scene needs.
/// Kept as world.json with each story (Engine/WorldStore.swift, which also moves an older story's lore over);
/// joined phones get only their own part of it (Core/WorldWire.swift).
struct WorldEntry: Codable, Identifiable, Hashable {
    /// A short stable slug ("house-vane"), unique in the story.
    var id: String
    var kind: Kind
    var name: String
    var aliases: [String] = []
    /// What the players have learned, in 1 to 3 sentences, in-world.
    var known: String = ""
    /// What only the DM knows about it (the vault, per entry). Never leaves the host phone.
    var secret: String? = nil
    /// True when everyone in the world would know it (common knowledge, revealed at setup).
    var common: Bool = false
    /// True once the story has shown it on screen to the whole table.
    var revealed: Bool = false
    /// Characters who know it, each with their own version when it differs (it may be wrong or incomplete).
    var knownBy: [Knowing] = []
    var links: [WorldLink] = []
    var status: Status = .active
    var tier: Tier = .canon
    var source: Source = .dm
    /// The painter's words (the visual guide look), and for a design what it is (SharedDesignRules.Form).
    var look: String? = nil
    var form: String? = nil
    /// A painted card or sheet (file in the story's art folder), when one was asked for.
    var picture: String? = nil
    var firstChapter: Int = 1
    var lastChapter: Int = 1
    /// Why it was retired, kept so a lost fact is never silent.
    var retiredBecause: String? = nil
    /// Who an entry shown to the table is for, when it also has a known-by list. Missing (older stories): the
    /// list alone. Read it through `tableKnows`.
    var audience: Audience? = nil
    /// What those who don't know the truth take its status to be (a death only one character saw reads as active).
    var seenStatus: Status? = nil

    enum Audience: String, Codable, CaseIterable {
        /// The whole table; the known-by list only adds a character's own version.
        case all
        /// Only the characters on the known-by list.
        case listed
    }

    enum Kind: String, Codable, CaseIterable {
        case land, realm, ruler, house, faction, settlement, place, person, people, creature, vehicle,
             item, custom, event, thread, design
    }

    enum Status: String, Codable, CaseIterable {
        case active, dead, gone, resolved, retired
    }

    /// Which source wins in a conflict: a host ruling is locked, a player's unchecked statement is a claim
    /// until the story confirms it.
    enum Tier: String, Codable, CaseIterable {
        case locked, canon, claim
    }

    enum Source: String, Codable, CaseIterable {
        case dm, host, player, keeper
    }

    struct Knowing: Codable, Hashable {
        var character: String
        /// This character's own version, when it differs from `known`.
        var version: String? = nil
        /// Names of it only this character knows (a true name behind a mask).
        var names: [String]? = nil
        /// What a character with their own version takes its status to be, when that isn't what everyone else
        /// believes (`seenStatus`). A character without a version knows the true one.
        var status: Status? = nil
    }

    /// The status as one character takes it to be (nil: someone who isn't on the known-by list).
    func status(for knower: Knowing?) -> Status {
        guard let knower else { return seenStatus ?? status }
        return knower.version == nil ? status : knower.status ?? seenStatus ?? status
    }

    /// A name players looked up that the DM hasn't written about: only the askers' answers are private, so it makes
    /// nothing else (a look, a voice, the name) a secret.
    var isLookUp: Bool {
        source == .keeper && known.isEmpty && (secret ?? "").isEmpty && !knownBy.isEmpty
            && knownBy.allSatisfy { ($0.names ?? []).isEmpty }
    }

    /// True when the whole table knows it: shown to everyone, whatever single characters believe on top.
    var tableKnows: Bool { revealed && (knownBy.isEmpty || audience == .all) }

    /// Every name in use for it, those only some characters know included. For the DM's own look-ups only.
    var allNames: [String] {
        (names + knownBy.flatMap { $0.names ?? [] }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 3 })
            .sorted { $0.count > $1.count }
    }

    /// Every name the story uses for it, longest first.
    var names: [String] {
        ([name] + aliases).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 3 }.sorted { $0.count > $1.count }
    }

    var isRetired: Bool { status == .retired }
}

extension WorldEntry.Kind {
    /// Groups and places: what they fly, wear or are built in shows on everyone and everything that's part of them.
    var givesDesigns: Bool {
        switch self {
        case .land, .realm, .house, .faction, .settlement, .place, .people: true
        default: false
        }
    }
}

/// A named link from one entry to another.
struct WorldLink: Codable, Hashable {
    var rel: Relation
    var to: String
    /// Where a design shows on this entry, when that's not its usual place ("on the shield").
    var on: String? = nil
    /// The characters who know of this link. Missing or empty: everyone who sees both ends.
    var knownBy: [String]? = nil

    var isPrivate: Bool { !(knownBy ?? []).isEmpty }

    enum Relation: String, Codable, CaseIterable {
        case swornTo = "sworn to", rules, holds, seatOf = "seat of", locatedIn = "located in", partOf = "part of",
             memberOf = "member of", serves, allyOf = "ally of", enemyOf = "enemy of",
             wears, flies, builtInStyle = "built in style"

        /// Links to a design: what the entry itself wears, flies or is built in.
        var isDesign: Bool { self == .wears || self == .flies || self == .builtInStyle }
        /// Links whose target's designs the entry takes on (a guard serving a house wears its uniform, a house's
        /// seat flies its banner).
        var passesDesigns: Bool { self == .serves || self == .memberOf || self == .partOf || self == .seatOf || self == .rules }
    }
}

/// The whole record, with lookups.
struct World: Codable, Hashable {
    var entries: [WorldEntry] = []

    func entry(_ id: String) -> WorldEntry? { entries.first { $0.id == id } }

    /// The entry a name or alias refers to (case and accents ignored).
    func find(_ name: String) -> WorldEntry? {
        let n = WorldRules.fold(name)
        return entries.first { e in e.names.contains { WorldRules.fold($0) == n } }
    }
}
