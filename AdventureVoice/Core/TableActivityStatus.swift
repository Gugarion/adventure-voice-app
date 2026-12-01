import Foundation

/// What the Lock Screen and Dynamic Island show while a table is open: whose move it is.
/// Shared with the widget extension, so no app types in here.
struct TableActivityStatus: Codable, Hashable {
    enum Phase: String, Codable { case yourTurn, waiting, dmTelling, vote }
    var phase: Phase
    var waitingOn: [String] = []     // phase .waiting: who the table is waiting for
    var othersWaiting = 0            // phase .yourTurn: how many others are waiting on this phone
    var ends: Date? = nil            // a planning round or vote: when it closes

    /// The main line: "Your turn · 2 waiting", "Waiting for Sam and Ana".
    var headline: String {
        switch phase {
        case .yourTurn: return othersWaiting > 0 ? "Your turn · \(othersWaiting) waiting" : "Your turn"
        case .waiting: return waitingOn.isEmpty ? "Waiting for the others" : "Waiting for \(Self.names(waitingOn))"
        case .dmTelling: return "The DM is telling the story"
        case .vote: return "A vote is open"
        }
    }

    /// The shortest form, for the Dynamic Island.
    var short: String {
        switch phase {
        case .yourTurn: return "Your turn"
        case .waiting: return waitingOn.count == 1 ? waitingOn[0] : "Waiting"
        case .dmTelling: return "DM"
        case .vote: return "Vote"
        }
    }

    /// "Sam", "Sam and Ana", "Sam, Ana and 2 more".
    static func names(_ list: [String]) -> String {
        switch list.count {
        case 0: return ""
        case 1: return list[0]
        case 2: return "\(list[0]) and \(list[1])"
        default: return "\(list[0]), \(list[1]) and \(list.count - 2) more"
        }
    }
}
