import Foundation

extension StoryStore {
    /// The player character's name from the bible's "Player character" section (never the DM Vault).
    static func mainCharacter(in bible: String) -> String? {
        let lines = NotesSections.lines(playerView(of: bible)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let start = lines.firstIndex(where: { l in
            let low = l.lowercased()
            return (l.hasPrefix("#") || l.first?.isNumber == true || l.hasPrefix("**")) && low.contains("player character")
        }) else { return nil }
        var section: [String] = []
        // A "2. Player character: Name, ..." line can hold the name itself.
        if let colon = lines[start].firstIndex(of: ":") { section.append(String(lines[start][lines[start].index(after: colon)...])) }
        for l in lines[(start + 1)...] {
            if l.hasPrefix("#") { break }
            section.append(l)
            if section.count > 12 { break }
        }
        let text = section.joined(separator: "\n")
        func clean(_ s: Substring) -> String? {
            let t = s.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "_", with: "")
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-:")))
            let name = t.split(whereSeparator: { ",.;(\n".contains($0) }).first.map(String.init)?
                .components(separatedBy: " - ")[0].components(separatedBy: " \u{2014} ")[0]
                .trimmingCharacters(in: .whitespaces)
            guard let name, !name.isEmpty, name.count <= 40, name.split(separator: " ").count <= 5 else { return nil }
            return name
        }
        if let m = text.firstMatch(of: #/(?i)\bname\**\s*[:\-]\s*([^\n]+)/#), let n = clean(m.1) { return n }
        if let first = section.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return clean(Substring(first.drop { $0 == "-" || $0 == " " }))
        }
        return nil
    }

    func party(for s: StoryMeta) -> Party {
        load(Party.self, dir(s).appendingPathComponent("party.json")) ?? Party()
    }

    func saveParty(_ p: Party, for s: StoryMeta) {
        store(p, dir(s).appendingPathComponent("party.json"))
    }
}
