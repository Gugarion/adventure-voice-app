import Foundation

struct SceneLine: Hashable {
    var scene: String
    var cast: [String]
    var place: String?
}

struct ParsedTurn: Hashable {
    var body: String                         // narration to show (options and scene line removed)
    var options: [TurnOption]
    var scene: SceneLine?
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

        for tagged in text.components(separatedBy: "\n") {
            let raw = StoryText.stripTags(tagged)           // {speaker|mood} tags are for the voices only
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let s = parseScene(line) { scene = s; continue }
            if let m = line.firstMatch(of: #/^\**\(?([ABC])[\)\.:]\**\s*(.+)$/#) {
                options.append((String(m.1), String(m.2).replacingOccurrences(of: "**", with: "")))
                continue
            }
            bodyLines.append(raw)
        }
        // Only treat them as buttons when there's a clean A, B, C set.
        if options.map(\.0) != ["A", "B", "C"] {
            bodyLines += options.map { "\($0.0)) \($0.1)" }
            options = []
        }
        let body = bodyLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedTurn(body: body, options: options.map { TurnOption(letter: $0.0, text: $0.1) }, scene: scene)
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
