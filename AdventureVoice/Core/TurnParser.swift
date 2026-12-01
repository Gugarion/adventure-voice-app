import Foundation

struct SceneLine: Hashable {
    var scene: String
    var cast: [String]
    var place: String?
}

struct ParsedTurn: Hashable {
    var body: String                         // narration to show (options and scene line removed)
    var options: [TurnOption]                // the shared A) B) C)
    var scene: SceneLine?
    var playerOptions: [PlayerOptions] = []  // encounter and planning rounds: each player's own options

    /// The options for a player, found by any of their keys (character key, character or player name),
    /// or the shared ones when this turn has none for them.
    func options(for keys: [String]) -> [TurnOption] {
        let wanted = Set(keys.map { $0.lowercased() })
        return playerOptions.first { wanted.contains($0.key) }?.options ?? options
    }
}

/// One player's options in an encounter or planning round: `[[options: key]]` followed by A) B) and maybe C).
struct PlayerOptions: Hashable {
    var key: String                          // lowercased, as the DM wrote it
    var options: [TurnOption]
}

struct TurnOption: Hashable {
    var letter: String
    var text: String
}

enum TurnParser {
    static func parse(_ text: String) -> ParsedTurn {
        var bodyLines: [String] = []
        var options: [(String, String)] = []
        var scene: SceneLine?
        var blocks: [(key: String, options: [(String, String)])] = []

        for tagged in text.components(separatedBy: "\n") {
            let raw = StoryText.stripTags(tagged)           // {speaker|mood} tags are for the voices only
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let key = optionsMarker(line) { blocks.append((key, [])); continue }
            if let s = parseScene(line) { scene = s; continue }
            if let m = line.firstMatch(of: #/^\**\(?([ABC])[\)\.:]\**\s*(.+)$/#) {
                let option = (String(m.1), String(m.2).replacingOccurrences(of: "**", with: ""))
                if blocks.isEmpty { options.append(option) } else { blocks[blocks.count - 1].options.append(option) }
                continue
            }
            bodyLines.append(raw)
        }
        // Only treat them as buttons when there's a clean A, B, C set (A and B is enough for one player's own).
        if options.map(\.0) != ["A", "B", "C"] {
            bodyLines += options.map { "\($0.0)) \($0.1)" }
            options = []
        }
        var players: [PlayerOptions] = []
        for b in blocks {
            let letters = b.options.map(\.0)
            if letters == ["A", "B"] || letters == ["A", "B", "C"], !players.contains(where: { $0.key == b.key }) {
                players.append(PlayerOptions(key: b.key, options: b.options.map { TurnOption(letter: $0.0, text: $0.1) }))
            } else {
                bodyLines += b.options.map { "\($0.0)) \($0.1)" }
            }
        }
        let body = bodyLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedTurn(body: body, options: options.map { TurnOption(letter: $0.0, text: $0.1) }, scene: scene,
                          playerOptions: players)
    }

    /// `[[options: mira]]` starts one player's options; returns the key, lowercased.
    static func optionsMarker(_ line: String) -> String? {
        guard let m = line.firstMatch(of: #/^\[\[\s*options\s*:\s*([^\]]+?)\s*\]\]$/#.ignoresCase()) else { return nil }
        let key = String(m.1).lowercased()
        return key.isEmpty ? nil : key
    }

    /// [[scene: ... | cast: a, b | place: c]]
    static func parseScene(_ line: String) -> SceneLine? {
        guard line.hasPrefix("[["), let end = line.range(of: "]]") else { return nil }
        let inner = line[line.index(line.startIndex, offsetBy: 2)..<end.lowerBound]
        var scene = "", cast: [String] = [], place: String?
        for part in inner.split(separator: "|") {
            let kv = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { continue }
            switch kv[0].lowercased() {
            case "scene": scene = kv[1]
            case "cast": cast = kv[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            case "place": place = kv[1].isEmpty ? nil : kv[1].lowercased()
            default: break
            }
        }
        return scene.isEmpty ? nil : SceneLine(scene: scene, cast: cast, place: place)
    }
}
