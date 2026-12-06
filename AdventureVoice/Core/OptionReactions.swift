import Foundation

/// Emoji that players leave on a turn's options when there's no table vote on them: one player here alone, the
/// others away or on their own time. They're kept with the turn, so a friend sees them when they next open the
/// story, even once it has moved on. (During a vote, reactions live in the vote itself: Core/PartyChoice.swift.)
struct OptionReactions: Codable, Hashable {
    struct Turn: Codable, Hashable {
        var stamp: String                       // which options these are for (see `stamp`)
        var byLetter: [String: [String]] = [:]  // option letter -> one "<player id>|<emoji>" per tap
    }

    var turns: [String: Turn] = [:]             // turn id -> its reactions

    /// The most one player can leave on one option.
    static let perPlayer = 10

    var isEmpty: Bool { turns.isEmpty }

    /// A short fingerprint of a turn's options. A turn's number can be used again (after a take-back, or in the
    /// next chapter), and reactions must never land on different options than they were left on.
    static func stamp(_ options: [(letter: String, text: String)]) -> String {
        var h: UInt32 = 2_166_136_261
        for o in options {
            for b in (o.letter + "\u{1F}" + o.text + "\u{1E}").utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        }
        return String(h, radix: 16)
    }

    /// A player's emoji on an option. False when nothing changed.
    mutating func react(turn: Int, stamp: String, letter: String, emoji: String, by player: UUID) -> Bool {
        let e = emoji.trimmingCharacters(in: .whitespaces)
        guard !e.isEmpty, e.count <= 2, !letter.isEmpty else { return false }
        var t = turns[String(turn)].flatMap { $0.stamp == stamp ? $0 : nil } ?? Turn(stamp: stamp)
        var list = t.byLetter[letter] ?? []
        let key = player.uuidString
        guard list.filter({ $0.hasPrefix(key + "|") }).count < Self.perPlayer else { return false }
        list.append(key + "|" + e)
        t.byLetter[letter] = list
        turns[String(turn)] = t
        return true
    }

    /// Only the turns still in the story with the same options stay. True when any went.
    mutating func keep(_ stamps: [Int: String]) -> Bool {
        let before = turns.count
        turns = turns.filter { Int($0.key).flatMap { stamps[$0] } == $0.value.stamp }
        return turns.count != before
    }

    /// A vote opens on this turn: its reactions move into the vote. Option letter -> taps.
    mutating func take(turn: Int, stamp: String) -> [String: [String]] {
        guard let t = turns.removeValue(forKey: String(turn)), t.stamp == stamp else { return [:] }
        return t.byLetter
    }

    /// For the other phones: "<turn>:<letter>" -> taps.
    var flat: [String: [String]] {
        var out: [String: [String]] = [:]
        for (turn, t) in turns {
            for (letter, list) in t.byLetter where !list.isEmpty { out[turn + ":" + letter] = list }
        }
        return out
    }

    /// Who left what on an option, each player's emoji once, in the order they came.
    static func by(_ flat: [String: [String]], turn: Int, letter: String) -> [(player: String, emoji: String)] {
        var seen: Set<String> = []
        var out: [(player: String, emoji: String)] = []
        for r in flat["\(turn):\(letter)"] ?? [] where seen.insert(r).inserted {
            let parts = r.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2 { out.append((player: parts[0], emoji: parts[1])) }
        }
        return out
    }

    /// The letters of a turn's options that got reactions, in order.
    static func letters(_ flat: [String: [String]], turn: Int) -> [String] {
        let prefix = "\(turn):"
        return flat.keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }.sorted()
    }

    /// One more tap laid over a table's copy: shown on the phone it was made on until the host has it.
    static func adding(_ flat: [String: [String]], turn: Int, letter: String, emoji: String, by player: UUID) -> [String: [String]] {
        var out = flat
        out["\(turn):\(letter)", default: []].append(player.uuidString + "|" + emoji)
        return out
    }
}
