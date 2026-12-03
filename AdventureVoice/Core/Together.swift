import Foundation

/// Together moments: hidden-until-reveal moves, the rare reconciliation, and a story-time clock for split scenes.
enum TogetherRules {
    /// `[[reconcile: mara, theo]] Both lunge for the idol.` -> (["mara", "theo"], "Both lunge for the idol.")
    static func reconcileMarker(_ line: String) -> (keys: [String], text: String)? {
        guard let m = line.firstMatch(of: #/^\[\[\s*reconcile\s*:\s*([^\]]+?)\s*\]\]\s*(.*)$/#.ignoresCase()) else { return nil }
        let keys = String(m.1).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        return keys.isEmpty ? nil : (keys, String(m.2).trimmingCharacters(in: .whitespaces))
    }

    /// `[[clock: the guards return in 3 minutes]]`: story time left in a split scene. Never a real clock.
    static func clockMarker(_ line: String) -> String? {
        guard let m = line.firstMatch(of: #/^\[\[\s*clock\s*:\s*([^\]]+?)\s*\]\]$/#.ignoresCase()) else { return nil }
        let t = String(m.1).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }

    /// The players' answers to a reconciliation, together, for the DM.
    static func reconcileMessage(_ moves: [(label: String, move: String)], clash: String) -> String {
        "Reconciliation" + (clash.isEmpty ? "" : " (\(clash))") + ":\n" + moves.map { "\($0.label): \($0.move)" }.joined(separator: "\n")
            + "\n[Settle the clash with these answers in one short beat, then go on with the scene.]"
    }

    /// Who has given a move and who is still deciding, without the moves themselves (they show at the reveal).
    static func readiness(_ party: Party, declared: Set<UUID>) -> (ready: [String], deciding: [String]) {
        let here = party.present
        return (here.filter { declared.contains($0.id) }.map(\.name), here.filter { !declared.contains($0.id) }.map(\.name))
    }
}

/// A reconciliation the story is waiting on: only the players in the clash answer.
struct Reconciliation: Hashable {
    var keys: [String]
    var text: String
}
