import Foundation

/// "Let the DM describe it": when a look in the visual guide (a character, a made-up people or creature, a shared
/// design, a place...) is empty or thin, one tap has the DM write it to fit the story, and the player can edit it
/// or ask again. "Describe the empty looks" writes every empty or thin look in one request, so many cost one call.
/// The writer reads only what the whole table can see (the art style, the story notes without the DM Vault, the
/// other looks and the world as the table knows it), never a secret: what it writes is shown to the players.
/// A world entry with nothing known about it yet goes to the real DM instead, with the next turn (or Apply now),
/// since what the players learn is story and only the DM knows the secrets it must stay consistent with.
/// Plain rules, so they're under test.
enum DMDescribe {
    /// Looks with fewer words than this count as thin: the DM is offered first, and "Describe the empty looks"
    /// includes them. A real look is 15 to 50 words (DescriptionCheck).
    static let thinWords = 6

    /// The most looks written in one request: past this, the reply gets long and slow.
    static let batchLimit = 12

    static func isThin(_ text: String) -> Bool {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count < thinWords
    }

    /// The writer's standing rules (sent with the context, reused for a few minutes so asking again costs little).
    static let writerRules = """
    You are the DM of an illustrated story in the Adventure Together app, writing looks for its visual guide. An AI painter draws every picture from these looks and takes every word literally, and the players see both the words and the pictures.
    - Fit the story: its world, tone and art style, the story notes and the lore listed below. Invent freely where the story is silent, and never contradict it.
    - You only know what the players can see. Write only what anyone looking at it would see, never a secret, a hidden motive or something the story hasn't shown.
    - Plain, concrete things that show: shape, size, colour, material, clothing, marks. No personality, history or comparisons ("wise", "hair of flame"); say what shows instead.
    - Name an ornament by its shape and material, never by a body part it resembles ("a crown of branching gold spikes", not "an antlered crown").
    - One being per look: no companions, mounts or pets in it. A place or vehicle is described empty, with no people in it.
    - A made-up people or creature: how they stand (upright or on four legs), their size next to a human, and what sets them apart from humans; only what every one of them shares, nothing individual.
    - A shared design (sigil, uniform, pattern, building style): only the design itself by shape, colour and material, a few bold shapes; no letters, words, mottos or numbers, counts from one to three, and don't name what it's shown on.
    - No writing anywhere, no names of other characters, about 15 to 50 words.
    """

    /// What one look is, for the writer.
    static func what(kind: String, form: String?, name: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == SharedDesignRules.kind {
            return DescriptionCheck.what(.design, name: n) + " It is " + SharedDesignRules.Form(form).label.lowercased() + "."
        }
        return DescriptionCheck.what(.look(kind: kind), name: n)
    }

    /// The request for one look. `current`: what's written now (kept and built on when it's a start); `tried`:
    /// suggestions already turned down, so asking again gives something different.
    static func request(name: String, kind: String, form: String?, current: String, tried: [String] = []) -> String {
        var parts = ["Write this look: " + what(kind: kind, form: form, name: name)]
        let now = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !now.isEmpty { parts.append("What's written now, to keep and build on:\n<<<\n\(now)\n>>>") }
        let others = tried.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.suffix(3)
        if !others.isEmpty {
            parts.append("Already suggested and not wanted; write a clearly different take:\n" + others.map { "- " + $0 }.joined(separator: "\n"))
        }
        parts.append("Reply with only the look, one line of plain description, and nothing else.")
        return parts.joined(separator: "\n\n")
    }

    /// One look in a batch.
    struct Item: Hashable {
        var key: String
        var name: String
        var kind: String
        var form: String?
        var current: String
    }

    /// The request for several looks at once. The reply has one line per look: "<key>: <look>".
    static func batchRequest(_ items: [Item]) -> String {
        let list = items.prefix(batchLimit).map { i -> String in
            let now = i.current.trimmingCharacters(in: .whitespacesAndNewlines)
            return "- key \(i.key): " + what(kind: i.kind, form: i.form, name: i.name) + (now.isEmpty ? "" : " Written now, to build on: \(now)")
        }
        return "Write each of these looks:\n" + list.joined(separator: "\n")
            + "\n\nReply with only one line per look, in this form and nothing else:\n<key>: <the look>"
    }

    /// The looks in a batch reply, by key. Unknown keys and empty looks are dropped; a key may come wrapped in
    /// backticks or with a leading dash or "key". `cutOff`: the reply ran out of room, so its last line is a look
    /// cut off mid-phrase and is dropped (the player asks again for it).
    static func parseBatch(_ reply: String, keys: [String], cutOff: Bool = false) -> [String: String] {
        let wanted = Set(keys)
        var out: [String: String] = [:]
        let lines = reply.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        // A reply cut right after a line break ends on a whole look.
        let endsClean = reply.trimmingCharacters(in: .whitespaces).last?.isNewline ?? false
        for raw in cutOff && !endsClean ? lines.dropLast() : lines[...] {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while let f = line.first, f == "-" || f == "*" || f == "•" { line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if line.lowercased().hasPrefix("key ") { line = String(line.dropFirst(4)) }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "`*\" ").union(.whitespaces))
            let look = clean(String(line[line.index(after: colon)...]))
            if wanted.contains(key), !look.isEmpty, out[key] == nil { out[key] = look }
        }
        return out
    }

    /// One look from a reply: one line, no label or quotes, at most 500 characters.
    static func clean(_ reply: String) -> String { CharacterPhotoRules.cleanLook(reply) }

    /// What goes to the DM, with the next turn, for a world entry nothing is known about yet.
    static func worldNote(name: String, id: String) -> String {
        "Please describe \(name) (world entry \(id)): with update_world, write in its `known` what the players would know of it by now, in 1 to 3 in-world sentences that fit the story and its secrets, without revealing them. If it is a people, creature or design with no look in the visual guide yet, write its look too with save_looks."
    }
}
