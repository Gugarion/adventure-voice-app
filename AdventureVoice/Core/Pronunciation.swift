#if canImport(AVFoundation)
import AVFoundation
#endif
import Foundation

/// How to say a word or name from the story: "Vellmoor" as "vell-moor", or the noun "the Record" as
/// "REK-ord". It changes only what the voices say; the text on screen stays as written.
struct Pronunciation: Codable, Hashable, Identifiable {
    var id = UUID()
    var term: String                 // as written in the story (a word or a short phrase)
    var sounds: String               // a simple respelling, syllables split by hyphens, stress in capitals
    var ipa: String? = nil           // optional IPA, used by Apple voices (which read it exactly)
    var matchCase = true             // "Record" the noun, not "record" the verb
    var scope: Scope? = nil          // where it applies (nil: this story)

    enum Scope: String, Codable, CaseIterable {
        case story, universe, everywhere
        var label: String {
            switch self {
            case .story: "This story"
            case .universe: "This universe"
            case .everywhere: "Every story"
            }
        }
    }

    var where_: Scope { scope ?? .story }

    private var key: String { term.lowercased().trimmingCharacters(in: .whitespaces) }

    /// The same entry as a new one.
    var copy: Pronunciation { var p = self; p.id = UUID(); return p }

    func isSameTerm(as p: Pronunciation) -> Bool { key == p.key }

    func saysTheSame(as p: Pronunciation) -> Bool {
        term == p.term && sounds == p.sounds && ipa == p.ipa && matchCase == p.matchCase
    }

    /// Those of `ours`, which came with the universe, that no entry of the story or its universe replaces.
    static func uncovered(_ ours: [Pronunciation], by list: [Pronunciation]) -> [Pronunciation] {
        let own = Set(list.filter { $0.where_ != .everywhere }.map(\.key))
        return ours.filter { !own.contains($0.key) }
    }

    /// The list after a step back: the story's own entries as they were, the ones it shares as they are now.
    static func steppedBack(to then: [Pronunciation], from now: [Pronunciation]) -> [Pronunciation] {
        let shared = now.filter { $0.where_ != .story }
        let kept = Set(shared.map(\.id)), ownNow = Set(now.filter { $0.where_ == .story }.map(\.id))
        return then.filter { !kept.contains($0.id) && ($0.where_ == .story || ownNow.contains($0.id)) } + shared
    }

    /// One entry per term: a story's own beats its universe's, which beats one for every story. `ours` came with the
    /// universe: any entry of the story or the universe beats those.
    static func effective(_ list: [Pronunciation], ours: [Pronunciation] = []) -> [Pronunciation] {
        let list = list + uncovered(ours, by: list)
        let rank: [Scope: Int] = [.story: 0, .universe: 1, .everywhere: 2]
        var seen: Set<String> = []
        return list.sorted { rank[$0.where_]! < rank[$1.where_]! }.filter { p in
            let key = (p.matchCase ? p.term : p.term.lowercased()).trimmingCharacters(in: .whitespaces)
            return seen.insert(key).inserted
        }
    }

    /// Every term found as a whole word (or phrase), longest first so phrases win over single words.
    private static func matches(in text: String, _ list: [Pronunciation]) -> [(NSRange, Pronunciation)] {
        let ns = text as NSString
        var taken: [NSRange] = []
        var out: [(NSRange, Pronunciation)] = []
        for p in list.sorted(by: { $0.term.count > $1.term.count }) {
            let term = p.term.trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty, !p.sounds.trimmingCharacters(in: .whitespaces).isEmpty || !(p.ipa ?? "").isEmpty else { continue }
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: term) + "(?![\\p{L}\\p{N}])"
            guard let re = try? NSRegularExpression(pattern: pattern, options: p.matchCase ? [] : [.caseInsensitive]) else { continue }
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length))
            where !taken.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) {
                taken.append(m.range)
                out.append((m.range, p))
            }
        }
        return out.sorted { $0.0.location < $1.0.location }
    }

    /// The respelling, as the voices read it best: lower case, so capitals aren't spelled out as letters.
    var spokenRespelling: String { sounds.trimmingCharacters(in: .whitespaces).lowercased() }

    /// The line with each term respelled (for the neural voices).
    static func respell(_ text: String, _ list: [Pronunciation]) -> String {
        guard !list.isEmpty else { return text }
        let ns = text as NSString
        var out = "", at = 0
        for (r, p) in matches(in: text, list) {
            out += ns.substring(with: NSRange(location: at, length: r.location - at))
            out += p.sounds.isEmpty ? ns.substring(with: r) : p.spokenRespelling
            at = r.location + r.length
        }
        return out + ns.substring(from: at)
    }

    #if canImport(AVFoundation)
    /// The line for an Apple voice: terms with IPA keep their spelling and are read from the IPA;
    /// the others are respelled.
    static func forApple(_ text: String, _ list: [Pronunciation]) -> NSAttributedString {
        let out = NSMutableAttributedString()
        guard !list.isEmpty else { return NSAttributedString(string: text) }
        let ns = text as NSString
        var at = 0
        for (r, p) in matches(in: text, list) {
            out.append(NSAttributedString(string: ns.substring(with: NSRange(location: at, length: r.location - at))))
            if let ipa = p.ipa?.trimmingCharacters(in: .whitespaces), !ipa.isEmpty {
                out.append(NSAttributedString(string: ns.substring(with: r),
                                              attributes: [NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute): ipa]))
            } else {
                out.append(NSAttributedString(string: p.spokenRespelling))
            }
            at = r.location + r.length
        }
        out.append(NSAttributedString(string: ns.substring(from: at)))
        return out
    }
    #endif
}
