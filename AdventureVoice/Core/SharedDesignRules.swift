import Foundation

/// Where an entry shows a shared design: its key, and the part it's on ("chest of the surcoat", "banners over
/// the gate", "sails"), or nil when it's simply worn or built that way (a uniform, a building style).
struct SharedUse: Codable, Hashable {
    var key: String
    var on: String? = nil
}

/// Shared designs keep anything several characters, peoples, places or vehicles have in common looking the
/// same in every picture: a house sigil, a uniform, a pattern, a city's or people's building style. Each is one
/// entry in the visual guide that describes the design itself (shapes, colours, materials); every entry that
/// wears or uses it links to it, and the design goes into every picture of them, after their own look.
/// Without this, each member's look carried its own copy, worded a little differently each time, and the
/// pictures drifted apart. Tested in ComfyUI with Qwen Image Edit: a sigil written as "Chest of the surcoat:
/// <design>" lands on two different characters' sheets and on a gate's banners as the same emblem, and two
/// places with "Buildings: <style>" come out in one recognisable style. Plain rules, so they're under test.
enum SharedDesignRules {
    /// The visual guide entry kind for a shared design.
    static let kind = "design"

    /// One line for a design in a picture's prompt: "Chest of the surcoat: <design>." or "<design>.".
    /// A leading article goes from the part ("the banners" would otherwise be made blank as a sign).
    static func line(look: String, on: String?) -> String {
        let design = sentence(look)
        guard var part = on?.trimmingCharacters(in: .whitespacesAndNewlines), !part.isEmpty else { return design }
        for article in ["the ", "a ", "an ", "its ", "their ", "his ", "her "] where part.lowercased().hasPrefix(article) {
            part = String(part.dropFirst(article.count))
            break
        }
        while part.hasSuffix(":") || part.hasSuffix(".") { part.removeLast() }
        return part.prefix(1).uppercased() + String(part.dropFirst()) + ": " + design
    }

    /// A look with its shared designs after it, each once.
    static func look(_ own: String, designs: [(look: String, on: String?)]) -> String {
        let lines = designs.filter { !$0.look.trimmingCharacters(in: .whitespaces).isEmpty }.map { line(look: $0.look, on: $0.on) }
        guard !lines.isEmpty else { return own }
        let base = own.trimmingCharacters(in: .whitespacesAndNewlines)
        return ([base.isEmpty ? nil : sentence(base)].compactMap { $0 } + lines).joined(separator: " ")
    }

    /// The links in the order given, each design once (an entry's own placement wins over its kind's).
    static func merged(kind: [SharedUse], own: [SharedUse]) -> [SharedUse] {
        var out: [SharedUse] = []
        for use in kind + own where !out.contains(where: { $0.key == use.key }) {
            out.append(own.first { $0.key == use.key } ?? use)
        }
        return out
    }

    /// The designs an entry shows, as (look, where) in order, from its kind's links and its own. `look` gives
    /// a design's look by key, or nil when there's no such design (a link to nothing adds nothing).
    static func designs(own: [SharedUse], kind: [SharedUse], entry key: String, look: (String) -> String?) -> [(look: String, on: String?)] {
        merged(kind: kind, own: own).compactMap { use in
            guard use.key != key, let l = look(use.key) else { return nil }
            return (l, use.on)
        }
    }

    /// The links in effect in a chapter: an earlier look keeps the designs it had.
    static func shares(at chapter: Int, current: [SharedUse]?, since: Int?, earlier: [LookEra]) -> [SharedUse] {
        guard let i = LookRules.era(at: chapter, since: since, earlier: earlier) else { return current ?? [] }
        return earlier[i].shares ?? []
    }

    /// The links the DM sent: `[{"key": "varn-sigil", "on": "chest of the surcoat"}]`, or plain keys.
    static func uses(_ json: JSON?) -> [SharedUse]? {
        guard let list = json?.arrayValue else { return nil }
        var out: [SharedUse] = []
        for item in list {
            let key = (item.stringValue ?? item["key"]?.stringValue)?.trimmingCharacters(in: .whitespaces).lowercased()
            guard let key, !key.isEmpty, !out.contains(where: { $0.key == key }) else { continue }
            let on = item["on"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(SharedUse(key: key, on: on?.isEmpty == false ? on : nil))
        }
        return out
    }

    /// A key for a design the player names: lowercase words joined by dashes, plus "-design" so nothing else has it.
    static func key(for name: String) -> String {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return (words.isEmpty ? "shared" : words.joined(separator: "-")) + "-design"
    }

    /// What the DM is told when it tried to reword a design that's already written.
    static func lockedNote(_ names: [String]) -> String {
        "The look of \(names.joined(separator: ", ")) is locked and wasn't changed, so everything that shows it keeps matching. If the story truly changes it from now on, save it again with the new look and `changed` set; otherwise only the player changes it, in Looks."
    }

    private static func sentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t.hasSuffix(".") ? t : t + "."
    }
}
