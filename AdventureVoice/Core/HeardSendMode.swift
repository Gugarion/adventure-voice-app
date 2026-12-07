import Foundation

/// What the app does with a spoken reply once the mic stops.
enum HeardSendMode: String, CaseIterable, Identifiable {
    case now, hold, review
    var id: String { rawValue }
    var label: String {
        switch self {
        case .now: "Send right away"
        case .hold: "Wait a moment so I can cancel"
        case .review: "Put it in the text box to check"
        }
    }
}
