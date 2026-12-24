import Foundation

/// The end-of-chapter Crawl: a few light awards from the table's event log ("Lone wolf: Sam voted against the
/// party 4 times"). Plain rules over the log, so they're under test. Nothing here changes the story.
enum Crawl {
    /// Whether the log still has all of a chapter. A full log from an older build may begin partway through one
    /// (TableLog now drops whole chapters).
    static func holds(_ log: [TableEvent], chapter: Int) -> Bool {
        guard log.count >= TableLog.kept, let oldest = log.first else { return true }
        return chapter > oldest.chapter
    }

    /// The awards for one chapter, most fun first. Empty when too little happened to say anything.
    static func awards(_ log: [TableEvent], chapter: Int, name: (UUID) -> String?) -> [String] {
        let events = log.filter { $0.chapter == chapter }
        var out: [String] = []
        func top(_ counts: [UUID: Int], atLeast: Int = 1) -> (UUID, Int)? {
            counts.filter { $0.value >= atLeast }.max { ($0.value, $1.key.uuidString) < ($1.value, $0.key.uuidString) }
                .map { ($0.key, $0.value) }
        }
        func count(_ kind: TableEvent.Kind, where ok: (TableEvent) -> Bool = { _ in true }) -> [UUID: Int] {
            var c: [UUID: Int] = [:]
            for e in events where e.kind == kind && ok(e) { if let p = e.player { c[p, default: 0] += 1 } }
            return c
        }
        func times(_ n: Int) -> String { n == 1 ? "once" : "\(n) times" }

        // Ideas players added that the party went with.
        let won = events.filter { $0.kind == .decided && $0.player != nil }
        if let last = won.last, let p = last.player, let n = name(p) {
            out.append("Wildest idea that won: \(n)'s \u{201C}\(last.text)\u{201D}")
        }

        // Lone wolf: each round's final vote that went another way than the result.
        var against: [UUID: Int] = [:]
        for decided in events where decided.kind == .decided {
            var final: [UUID: String] = [:]
            for v in events where v.kind == .vote && v.text == "choice" && v.turn == decided.turn && v.at <= decided.at {
                if let p = v.player, let d = v.detail { final[p] = d }
            }
            for (p, pick) in final where pick != decided.detail && pick != "DM picks" { against[p, default: 0] += 1 }
        }
        if let (p, n) = top(against, atLeast: 2), let who = name(p) {
            out.append("Lone wolf: \(who) voted against the party \(times(n))")
        }

        // Laughs: who laughed most, and at what.
        let laughs = events.filter { $0.kind == .emoji && $0.text == "😂" }
        var laughCount: [UUID: Int] = [:]
        for e in laughs { if let p = e.player { laughCount[p, default: 0] += 1 } }
        if let (p, n) = top(laughCount, atLeast: 2), let who = name(p) {
            var line = "Laughed hardest: \(who) (\(n) 😂)"
            if let at = funniest(events, laughs: laughs) { line += ", most of all at \u{201C}\(at)\u{201D}" }
            out.append(line)
        }

        if let (p, n) = top(count(.assist) { $0.detail == "help" }), let who = name(p) {
            out.append("Best helper: \(who) lent a hand \(times(n))")
        }
        if let (p, n) = top(count(.assist) { $0.detail == "hinder" }), let who = name(p) {
            out.append("Agent of chaos: \(who) got in the way \(times(n))")
        }
        if let (p, n) = top(count(.claim) { $0.text == "my call" }), let who = name(p) {
            out.append("Took the spotlight: \(who) claimed the call \(times(n))")
        }
        if let (p, n) = top(count(.move), atLeast: 3), let who = name(p) {
            out.append("Most moves: \(who), with \(n)")
        }
        return out
    }

    /// The option text that got the most laughs, from that turn's options.
    static func funniest(_ events: [TableEvent], laughs: [TableEvent]) -> String? {
        var counts: [String: Int] = [:]
        for e in laughs {
            guard let letter = e.detail, letter != "turn",
                  let opts = events.last(where: { $0.kind == .options && $0.turn <= e.turn && $0.at <= e.at }) else { continue }
            let line = opts.text.split(separator: "\n").first { $0.hasPrefix(letter + ")") }
            if let line { counts[String(line.dropFirst(letter.count + 1)).trimmingCharacters(in: .whitespaces), default: 0] += 1 }
        }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }.flatMap { $0.value >= 2 ? $0.key : nil }
    }

    /// The table-mood line for the DM: this turn's emoji on the story, at most a few per player so spamming
    /// does nothing. Tone and running gags only.
    static let moodPerPlayer = 3
    static func moodLine(_ mood: [String: [String]]) -> String? {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for list in mood.values {
            for e in list.prefix(moodPerPlayer) {
                if counts[e] == nil { order.append(e) }
                counts[e, default: 0] += 1
            }
        }
        guard !counts.isEmpty else { return nil }
        let parts = order.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }.map { "\($0)×\(counts[$0] ?? 0)" }
        return "Table mood on your last turn (for tone and running gags only, never outcomes or choices): " + parts.joined(separator: " ") + "."
    }
}
