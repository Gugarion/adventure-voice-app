import Foundation

/// A table style: how often the DM uses each kind of moment at a multiplayer table. Picked in the setup and
/// changed later by a table vote. Solo play has no style.
enum TableStyle: String, Codable, CaseIterable, Identifiable {
    case party, storybook
    var id: String { rawValue }

    var label: String {
        switch self {
        case .party: return "Party"
        case .storybook: return "Storybook"
        }
    }

    var explanation: String {
        switch self {
        case .party: return "Friends steering a story together: mostly votes, a spotlight for personal moments, everyone at once for fights. Meanwhile moves always on."
        case .storybook: return "Watching the story unfold: longer scenes, mostly votes, rare all-at-once rounds, planning rounds for long stretches. Meanwhile moves folded in lightly, and no check-ins."
        }
    }

    /// The style as the DM reads it in the [[party]] note.
    var forDM: String {
        switch self {
        case .party:
            return "Table style: Party. Mostly Party choice; spotlight for personal beats; encounter for fights and chases; weave every Meanwhile move in with real consequences."
        case .storybook:
            return "Table style: Storybook. Longer scenes (up to about 250 words); mostly Party choice; encounter only when it really matters; plan or montage for long stretches; fold Meanwhile moves in lightly; no Your call check-ins (players can still retouch)."
        }
    }

    /// Check-ins happen in this style (when Your call is on).
    var checksIn: Bool { self != .storybook }

    static func named(_ s: String) -> TableStyle? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased()
        return allCases.first { $0.rawValue == t || $0.label.lowercased() == t }
    }
}
